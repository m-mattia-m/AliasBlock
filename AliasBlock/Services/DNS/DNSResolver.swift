import Foundation
import dnssd

enum DNSRecordType: Hashable, Sendable { case mx, txt, cname }

enum DNSError: LocalizedError, Equatable {
    case lookupFailed

    var errorDescription: String? {
        String(localized: "The DNS lookup failed. Check your internet connection and try again.")
    }
}

/// Reads public DNS records.
protocol DNSResolver: Sendable {
    /// Returns the values in lowercase, server names without the final dot. Empty when there is no such record.
    func records(of name: String, _ type: DNSRecordType) async throws -> [String]
}

/// Uses the DNS servers of the iPhone, through Apple's DNS service.
struct SystemDNSResolver: DNSResolver {
    func records(of name: String, _ type: DNSRecordType) async throws -> [String] {
        try await withCheckedThrowingContinuation { DNSQuery(type: type, continuation: $0).start(name) }
    }
}

/// One running lookup. Everything happens on `queue`, so it needs no further protection.
private final class DNSQuery: @unchecked Sendable {
    private let type: DNSRecordType
    private var continuation: CheckedContinuation<[String], any Error>?
    private let queue = DispatchQueue(label: "dns-query")
    private var service: DNSServiceRef?
    private var values: [String] = []

    init(type: DNSRecordType, continuation: CheckedContinuation<[String], any Error>) {
        self.type = type
        self.continuation = continuation
    }

    func start(_ name: String) {
        queue.async { [self] in
            // The service keeps this object alive until `finish` releases it.
            let context = Unmanaged.passRetained(self).toOpaque()
            let error = DNSServiceQueryRecord(
                &service, DNSServiceFlags(kDNSServiceFlagsReturnIntermediates), 0, name,
                UInt16(type.number), UInt16(kDNSServiceClass_IN),
                { _, flags, _, error, _, type, _, length, data, _, context in
                    guard let context else { return }
                    let query = Unmanaged<DNSQuery>.fromOpaque(context).takeUnretainedValue()
                    let bytes = data.map { [UInt8](UnsafeRawBufferPointer(start: $0, count: Int(length))) } ?? []
                    query.receive(bytes, type: Int(type), error: Int(error), isLast: flags & DNSServiceFlags(kDNSServiceFlagsMoreComing) == 0)
                },
                context
            )
            guard error == kDNSServiceErr_NoError, let service else { return finish(.failure(DNSError.lookupFailed)) }
            DNSServiceSetDispatchQueue(service, queue)
            queue.asyncAfter(deadline: .now() + 10) { self.finish(.failure(DNSError.lookupFailed)) }
        }
    }

    private func receive(_ bytes: [UInt8], type receivedType: Int, error: Int, isLast: Bool) {
        switch error {
        case kDNSServiceErr_NoError:
            // Other types appear on the way, for example when a name points to another name.
            guard receivedType == type.number else { return }
            if let value = type.text(from: bytes) { values.append(value.lowercased()) }
            // More records of the same answer may follow right after this one.
            if isLast { queue.asyncAfter(deadline: .now() + 0.3) { self.finish(.success(self.values)) } }
        case kDNSServiceErr_NoSuchRecord, kDNSServiceErr_NoSuchName:
            finish(.success([]))
        default:
            finish(.failure(DNSError.lookupFailed))
        }
    }

    private func finish(_ result: Result<[String], any Error>) {
        guard let continuation else { return }
        self.continuation = nil
        if let service { DNSServiceRefDeallocate(service) }
        service = nil
        continuation.resume(with: result)
        Unmanaged.passUnretained(self).release()
    }
}

extension DNSRecordType {
    fileprivate var number: Int {
        switch self {
        case .mx: kDNSServiceType_MX
        case .txt: kDNSServiceType_TXT
        case .cname: kDNSServiceType_CNAME
        }
    }

    /// Reads the binary form of a record. Returns `nil` when it is damaged.
    func text(from bytes: [UInt8]) -> String? {
        switch self {
        case .mx: Self.parts(of: bytes.dropFirst(2))?.joined(separator: ".")
        case .cname: Self.parts(of: bytes[...])?.joined(separator: ".")
        case .txt: Self.parts(of: bytes[...])?.joined()
        }
    }

    /// Names and texts are both stored as pieces with their length in front.
    private static func parts(of bytes: ArraySlice<UInt8>) -> [String]? {
        var rest = bytes
        var parts: [String] = []
        while let length = rest.popFirst(), length > 0 {
            guard rest.count >= length else { return nil }
            parts.append(String(decoding: rest.prefix(Int(length)), as: UTF8.self))
            rest = rest.dropFirst(Int(length))
        }
        return parts
    }
}

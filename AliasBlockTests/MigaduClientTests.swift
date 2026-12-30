import Foundation
import Synchronization
import Testing
@testable import AliasBlock

/// Checks the requests and responses without contacting Migadu.
@Suite(.serialized)
struct MigaduClientTests {
    private let mailbox = EmailAddress("catchall@example.com")!

    private func makeClient(status: Int = 200, _ json: String) -> MigaduClient {
        StubServer.reply.withLock { $0 = (status, Data(json.utf8)) }
        StubServer.requests.withLock { $0 = [] }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubServer.self]
        return MigaduClient(
            account: MigaduAccount(email: "me@example.com", apiKey: Secret("key")),
            session: URLSession(configuration: configuration)
        )
    }

    @Test func signsInWithEmailAndKey() async throws {
        _ = try await makeClient(#"{"domains":[]}"#).domains()
        let request = try #require(StubServer.requests.withLock { $0.first })
        #expect(request.url?.absoluteString == "https://api.migadu.com/v1/domains")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Basic " + Data("me@example.com:key".utf8).base64EncodedString())
    }

    @Test(arguments: [#"[{"name":"example.com"}]"#, #"{"domains":[{"name":"example.com"}]}"#])
    func readsPlainAndWrappedLists(json: String) async throws {
        #expect(try await makeClient(json).domains().map(\.name) == ["example.com"])
    }

    @Test(arguments: [#"["a@example.com","b@example.com"]"#, #""a@example.com, b@example.com""#])
    func readsDenylistAsArrayOrText(list: String) async throws {
        let client = makeClient(#"{"address":"catchall@example.com","recipient_denylist":\#(list)}"#)
        #expect(try await client.mailbox(mailbox).recipientDenylist == ["a@example.com", "b@example.com"])
    }

    /// Reading a missing list as "empty" would wipe all blocks with the next change.
    @Test(arguments: [#"{"address":"catchall@example.com"}"#, #"{"address":"catchall@example.com","recipient_denylist":null}"#, "<html>"])
    func missingDenylistIsAnError(json: String) async throws {
        await #expect(throws: MigaduError.unexpectedResponse) { try await makeClient(json).mailbox(mailbox) }
    }

    @Test func sendsOnlyTheDenylist() async throws {
        try await makeClient("{}").updateRecipientDenylist(["a@example.com"], of: mailbox)
        let request = try #require(StubServer.requests.withLock { $0.first })
        #expect(request.httpMethod == "PUT")
        #expect(request.url?.path() == "/v1/domains/example.com/mailboxes/catchall")
        let body = try JSONDecoder().decode([String: [String]].self, from: #require(StubServer.body(of: request)))
        #expect(body == ["recipient_denylist": ["a@example.com"]])
    }

    @Test func readsAndSendsTheDomainsDenylist() async throws {
        let json = #"{"name":"example.com","catchall_destinations":[],"recipient_denylist":["a@example.com"]}"#
        #expect(try await makeClient(json).domain(named: "example.com").recipientDenylist == ["a@example.com"])
        #expect(try await makeClient(#"{"name":"example.com"}"#).domain(named: "example.com").recipientDenylist == nil)

        try await makeClient("{}").updateRecipientDenylist(["a@s.example.com"], ofDomain: "example.com")
        let request = try #require(StubServer.requests.withLock { $0.first })
        #expect(request.httpMethod == "PATCH")
        #expect(request.url?.path() == "/v1/domains/example.com")
        let body = try JSONDecoder().decode([String: [String]].self, from: #require(StubServer.body(of: request)))
        #expect(body == ["recipient_denylist": ["a@s.example.com"]])
    }

    @Test func readsAndSendsTheSenderDenylist() async throws {
        let json = #"{"address":"catchall@example.com","recipient_denylist":[],"sender_denylist":["a@b.example"]}"#
        #expect(try await makeClient(json).mailbox(mailbox).senderDenylist == ["a@b.example"])

        try await makeClient("{}").updateSenderDenylist(["a@b.example"], of: mailbox)
        let request = try #require(StubServer.requests.withLock { $0.first })
        let body = try JSONDecoder().decode([String: [String]].self, from: #require(StubServer.body(of: request)))
        #expect(body == ["sender_denylist": ["a@b.example"]])
    }

    @Test func readsAndDeletesAliases() async throws {
        let shop = EmailAddress("shop@example.com")!
        let json = #"{"address_aliases":[{"address":"shop@example.com","destinations":["catchall@example.com"],"is_internal":true},{"address":"info@example.com","destinations":"catchall@example.com"}]}"#
        #expect(try await makeClient(json).aliases(in: "example.com").map { $0.isBlock(for: mailbox) } == [true, false])

        try await makeClient("").deleteAlias(shop)
        let delete = try #require(StubServer.requests.withLock { $0.first })
        #expect(delete.httpMethod == "DELETE")
        #expect(delete.url?.path() == "/v1/domains/example.com/aliases/shop")
    }

    @Test func escapesUnusualAddresses() async throws {
        let odd = EmailAddress(localPart: "a/../b?c", domain: "example.com")
        _ = try? await makeClient("{}").mailbox(odd)
        let url = try #require(StubServer.requests.withLock { $0.first?.url })
        #expect(url.absoluteString.hasSuffix("/mailboxes/a%2F..%2Fb%3Fc"))
    }

    @Test(arguments: [(401, MigaduError.wrongCredentials), (404, .notFound), (429, .tooManyRequests), (400, .rejected(status: 400)), (302, .rejected(status: 302))])
    func explainsErrors(status: Int, expected: MigaduError) async throws {
        await #expect(throws: expected) { try await makeClient(status: status, "{}").domains() }
    }

    @Test func readsMigadusRealDiagnostics() throws {
        func report(_ json: String) throws -> DiagnosticsReport { try DiagnosticsReport(data: Data(json.utf8)) }
        #expect(try report(#"{"status":"ok","checks":{"verify":"ok","nameservers":"ok","spf":"ok","mx":"ok","dkim":"ok"}}"#).passed == true)
        #expect(try report(#"{"status":"ok","checks":{}}"#).passed == nil)
        #expect(try report(#"{"status":"failed","checks":{"mx":"ok"}}"#).passed == false)

        let failed = try report(#"{"status":"unusual","checks":{"mx":"missing","spf":"ok"}}"#)
        #expect(failed.passed == false)
        #expect(failed.failedChecks == ["mx"])

        let unclear = try report(#"{"status":"ok","checks":{"mx":"pending","spf":"ok"}}"#)
        #expect(unclear.passed == nil)
        #expect(unclear.unreadable == ["mx: pending"])
    }

    @Test func neverClaimsThatUnknownDiagnosticsPassed() throws {
        func passed(_ json: String) throws -> Bool? { try DiagnosticsReport(data: Data(json.utf8)).passed }
        #expect(try passed(#"{"mx":true,"spf":"ok","dkim":{"status":"valid"}}"#) == true)
        #expect(try passed(#"{"mx":true,"spf":false}"#) == false)
        #expect(try passed(#"{"mx":true,"spf":"something new"}"#) == nil)
        #expect(try passed("{}") == nil)
        #expect(try passed("[]") == nil)
    }
}

/// Answers every request with a prepared reply.
final class StubServer: URLProtocol, @unchecked Sendable {
    static let reply = Mutex<(status: Int, data: Data)>((200, Data()))
    static let requests = Mutex<[URLRequest]>([])

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        Self.requests.withLock { $0.append(request) }
        let reply = Self.reply.withLock { $0 }
        let response = HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: reply.data)
        client?.urlProtocolDidFinishLoading(self)
    }

    /// URLSession turns the body into a stream before it reaches a URLProtocol.
    static func body(of request: URLRequest) -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { data.append(buffer, count: count) }
        return data
    }
}

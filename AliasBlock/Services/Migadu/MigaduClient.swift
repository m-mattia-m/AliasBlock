import Foundation

/// Talks to the real Migadu API over HTTPS.
struct MigaduClient: MigaduAPI {
    private let account: MigaduAccount
    private let session: URLSession
    private let baseURL = URL(string: "https://api.migadu.com/v1")!

    init(account: MigaduAccount, session: URLSession = MigaduClient.privateSession) {
        self.account = account
        self.session = session
    }

    /// Keeps no cookies, credentials or responses on disk, and refuses redirects.
    static let privateSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 20
        return URLSession(configuration: configuration, delegate: RedirectBlocker(), delegateQueue: nil)
    }()

    // MARK: - Requests

    func domains() async throws -> [MigaduDomain] {
        try await get(WrappedList<MigaduDomain>.self, "domains").elements
    }

    func domain(named name: String) async throws -> MigaduDomain {
        try await get(MigaduDomain.self, "domains", name)
    }

    func diagnostics(for domain: String) async throws -> DiagnosticsReport {
        let data = try await send("GET", ["domains", domain, "diagnostics"])
        do { return try DiagnosticsReport(data: data) } catch { throw MigaduError.unexpectedResponse }
    }

    func mailboxes(in domain: String) async throws -> [MigaduMailboxSummary] {
        try await get(WrappedList<MigaduMailboxSummary>.self, "domains", domain, "mailboxes").elements
    }

    func mailbox(_ address: EmailAddress) async throws -> MigaduMailbox {
        try await get(MigaduMailbox.self, "domains", address.domain, "mailboxes", address.localPart)
    }

    func aliases(in domain: String) async throws -> [MigaduAlias] {
        try await get(WrappedList<MigaduAlias>.self, "domains", domain, "aliases").elements
    }

    func createInternalAlias(_ address: EmailAddress, destination: EmailAddress) async throws {
        // Migadu's documentation writes "true" as text here.
        let alias = ["local_part": address.localPart, "destinations": destination.description, "is_internal": "true"]
        _ = try await send("POST", ["domains", address.domain, "aliases"], body: try JSONEncoder().encode(alias))
    }

    func deleteAlias(_ address: EmailAddress) async throws {
        _ = try await send("DELETE", ["domains", address.domain, "aliases", address.localPart])
    }

    func updateRecipientDenylist(_ entries: [String], of mailbox: EmailAddress) async throws {
        try await update("recipient_denylist", to: entries, of: mailbox)
    }

    func updateSenderDenylist(_ entries: [String], of mailbox: EmailAddress) async throws {
        try await update("sender_denylist", to: entries, of: mailbox)
    }

    private func update(_ field: String, to entries: [String], of mailbox: EmailAddress) async throws {
        let body = try JSONEncoder().encode([field: entries])
        _ = try await send("PUT", ["domains", mailbox.domain, "mailboxes", mailbox.localPart], body: body)
    }

    // MARK: - HTTP

    private func get<Response: Decodable>(_ type: Response.Type, _ path: String...) async throws -> Response {
        let data = try await send("GET", path)
        do { return try JSONDecoder().decode(type, from: data) } catch { throw MigaduError.unexpectedResponse }
    }

    private func send(_ method: String, _ path: [String], body: Data? = nil) async throws -> Data {
        var request = URLRequest(url: url(for: path))
        request.httpMethod = method
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let login = Data("\(account.email):\(account.apiKey.reveal())".utf8).base64EncodedString()
        request.setValue("Basic \(login)", forHTTPHeaderField: "Authorization")

        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch is URLError {
            throw MigaduError.offline
        }

        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200..<300: return data
        case 401, 403: throw MigaduError.wrongCredentials
        case 404: throw MigaduError.notFound
        case 429: throw MigaduError.tooManyRequests
        case let status: throw MigaduError.rejected(status: status)
        }
    }

    /// Escapes every part, so that an address containing "/" can't change the path.
    private func url(for path: [String]) -> URL {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let escaped = path.map { $0.addingPercentEncoding(withAllowedCharacters: allowed) ?? "" }
        return URL(string: baseURL.absoluteString + "/" + escaped.joined(separator: "/"))!
    }
}

/// The API has no redirects. Following one could send the API key to another server.
private final class RedirectBlocker: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest
    ) async -> URLRequest? { nil }
}

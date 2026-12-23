import Foundation

enum MigaduError: LocalizedError, Equatable {
    case offline
    case wrongCredentials
    case notFound
    case tooManyRequests
    case rejected(status: Int)
    case unexpectedResponse

    var errorDescription: String? {
        switch self {
        case .offline: String(localized: "Migadu can't be reached. Check your internet connection and try again.")
        case .wrongCredentials: String(localized: "Migadu did not accept the account email and API key.")
        case .notFound: String(localized: "Migadu could not find this domain or mailbox.")
        case .tooManyRequests: String(localized: "Migadu received too many requests. Wait a moment and try again.")
        case .rejected(let status): String(localized: "Migadu refused the request (code \(status)).")
        case .unexpectedResponse: String(localized: "Migadu sent an answer the app does not understand.")
        }
    }
}

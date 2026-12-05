import Foundation

public enum FileSystemError: LocalizedError, Sendable, Equatable {
    case notConnected
    case authenticationFailed(String)
    case hostVerificationRejected
    case permissionDenied(String)
    case fileNotFound(String)
    case alreadyExists(String)
    case operationUnsupported(String)
    case cancelled
    case networkError(String)
    case unknown(String)

    public var errorDescription: String? {
        switch self {
        case .notConnected:
            return "Not connected to the server."
        case .authenticationFailed(let message):
            return "Authentication failed: \(message)"
        case .hostVerificationRejected:
            return "Host verification was rejected by the user."
        case .permissionDenied(let path):
            return "Permission denied: \(path)"
        case .fileNotFound(let path):
            return "File or directory not found: \(path)"
        case .alreadyExists(let path):
            return "Item already exists: \(path)"
        case .operationUnsupported(let message):
            return "Operation unsupported: \(message)"
        case .cancelled:
            return "Operation was cancelled."
        case .networkError(let message):
            return "Network error: \(message)"
        case .unknown(let message):
            return message
        }
    }
}

import Foundation

public enum ProtocolType: String, Codable, CaseIterable, Sendable {
    case sftp
    case ftp
    case ftpsExplicit
    case ftpsImplicit

    public var defaultPort: Int {
        switch self {
        case .sftp:
            return 22
        case .ftp, .ftpsExplicit:
            return 21
        case .ftpsImplicit:
            return 990
        }
    }

    public var displayName: String {
        switch self {
        case .sftp:
            return "SFTP"
        case .ftp:
            return "FTP"
        case .ftpsExplicit:
            return "FTP with TLS/SSL (Explicit)"
        case .ftpsImplicit:
            return "FTP with Implicit SSL"
        }
    }
}

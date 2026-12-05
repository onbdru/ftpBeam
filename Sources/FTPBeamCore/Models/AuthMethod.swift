import Foundation

public enum AuthMethod: String, Codable, CaseIterable, Sendable {
    case password
    case sshKey
}

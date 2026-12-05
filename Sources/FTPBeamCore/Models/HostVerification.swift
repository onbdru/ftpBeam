import Foundation

public struct HostVerificationChallenge: Sendable, Equatable {
    public enum Kind: String, Codable, Sendable {
        case sshHostKey
        case tlsCertificate
    }

    public let kind: Kind
    public let host: String
    public let port: Int
    public let fingerprint: String
    public let algorithm: String?
    public let subjectSummary: String?
    public let isMismatch: Bool
    public let previousFingerprint: String?

    public init(
        kind: Kind,
        host: String,
        port: Int,
        fingerprint: String,
        algorithm: String? = nil,
        subjectSummary: String? = nil,
        isMismatch: Bool = false,
        previousFingerprint: String? = nil
    ) {
        self.kind = kind
        self.host = host
        self.port = port
        self.fingerprint = fingerprint
        self.algorithm = algorithm
        self.subjectSummary = subjectSummary
        self.isMismatch = isMismatch
        self.previousFingerprint = previousFingerprint
    }
}

public enum HostVerificationDecision: Sendable, Equatable {
    case trustAndSave
    case trustOnce
    case reject
}

public typealias HostVerificationHandler = @Sendable (HostVerificationChallenge) async -> HostVerificationDecision

public enum HostTrustStatus: Sendable, Equatable {
    case trusted
    case unknown
    case mismatch(previous: String)
}

public actor HostTrustStore {
    private struct Entry: Codable, Equatable {
        let host: String
        let port: Int
        let kind: HostVerificationChallenge.Kind
        let fingerprint: String
        let updatedAt: Date
    }

    public static let defaultStorageURL: URL = {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("FTPBeam", isDirectory: true)
            .appendingPathComponent("known_hosts.json")
    }()

    private let storageURL: URL
    private var entries: [String: Entry]

    public init(storageURL: URL = HostTrustStore.defaultStorageURL) {
        self.storageURL = storageURL
        self.entries = Self.loadEntries(from: storageURL)
    }

    public func status(
        forHost host: String,
        port: Int,
        kind: HostVerificationChallenge.Kind,
        fingerprint: String
    ) -> HostTrustStatus {
        let key = Self.makeKey(host: host, port: port, kind: kind)
        guard let existing = entries[key] else {
            return .unknown
        }
        if existing.fingerprint == fingerprint {
            return .trusted
        }
        return .mismatch(previous: existing.fingerprint)
    }

    public func trust(
        host: String,
        port: Int,
        kind: HostVerificationChallenge.Kind,
        fingerprint: String
    ) throws {
        let key = Self.makeKey(host: host, port: port, kind: kind)
        entries[key] = Entry(
            host: host.lowercased(),
            port: port,
            kind: kind,
            fingerprint: fingerprint,
            updatedAt: Date()
        )
        try saveEntries()
    }

    public func removeTrust(
        host: String,
        port: Int,
        kind: HostVerificationChallenge.Kind
    ) throws {
        let key = Self.makeKey(host: host, port: port, kind: kind)
        entries.removeValue(forKey: key)
        try saveEntries()
    }

    private static func makeKey(host: String, port: Int, kind: HostVerificationChallenge.Kind) -> String {
        "\(kind.rawValue):\(host.lowercased()):\(port)"
    }

    private static func loadEntries(from url: URL) -> [String: Entry] {
        guard let data = try? Data(contentsOf: url) else {
            return [:]
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let decoded = try? decoder.decode([String: Entry].self, from: data) else {
            return [:]
        }
        return decoded
    }

    private func saveEntries() throws {
        let directory = storageURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(entries)
        try data.write(to: storageURL, options: .atomic)
    }
}

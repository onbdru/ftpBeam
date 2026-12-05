import Foundation

public enum TransferDirection: String, Sendable {
    case upload
    case download
    case copy
}

public enum TransferStatus: Sendable, Equatable {
    case queued
    case inProgress
    case completed
    case failed(String)
    case cancelled
    case skipped

    public var isTerminal: Bool {
        switch self {
        case .completed, .failed, .cancelled, .skipped:
            return true
        case .queued, .inProgress:
            return false
        }
    }
}

public struct TransferItem: Identifiable, Sendable, Equatable {
    public let id: UUID
    public var fileName: String
    public var sourcePath: String
    public var destinationPath: String
    public var direction: TransferDirection
    public var isDirectory: Bool
    public var totalBytes: Int64
    public var transferredBytes: Int64
    public var status: TransferStatus
    public var bytesPerSecond: Double
    public var etaSeconds: TimeInterval?

    public init(
        id: UUID = UUID(),
        fileName: String,
        sourcePath: String,
        destinationPath: String,
        direction: TransferDirection,
        isDirectory: Bool = false,
        totalBytes: Int64 = 0,
        transferredBytes: Int64 = 0,
        status: TransferStatus = .queued,
        bytesPerSecond: Double = 0,
        etaSeconds: TimeInterval? = nil
    ) {
        self.id = id
        self.fileName = fileName
        self.sourcePath = sourcePath
        self.destinationPath = destinationPath
        self.direction = direction
        self.isDirectory = isDirectory
        self.totalBytes = totalBytes
        self.transferredBytes = transferredBytes
        self.status = status
        self.bytesPerSecond = bytesPerSecond
        self.etaSeconds = etaSeconds
    }

    public var progress: Double {
        if case .completed = status {
            return 1.0
        }
        guard totalBytes > 0 else { return 0.0 }
        return min(1.0, max(0.0, Double(transferredBytes) / Double(totalBytes)))
    }
}

public enum ConflictAction: Sendable, Equatable {
    case overwrite
    case skip
    case rename(String)
}

public struct TransferConflict: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let fileName: String
    public let destinationPath: String
    public let existingSize: Int64?
    public let incomingSize: Int64?

    public init(
        id: UUID = UUID(),
        fileName: String,
        destinationPath: String,
        existingSize: Int64?,
        incomingSize: Int64?
    ) {
        self.id = id
        self.fileName = fileName
        self.destinationPath = destinationPath
        self.existingSize = existingSize
        self.incomingSize = incomingSize
    }
}

public struct ConflictResolution: Sendable, Equatable {
    public let action: ConflictAction
    public let applyToAll: Bool

    public init(action: ConflictAction, applyToAll: Bool = false) {
        self.action = action
        self.applyToAll = applyToAll
    }
}

public typealias ConflictResolver = @Sendable (TransferConflict) async -> ConflictResolution

public enum FileConflictPolicy: String, Codable, CaseIterable, Sendable {
    case ask
    case overwrite
    case keepBoth
    case skip
}

public enum FolderConflictPolicy: String, Codable, CaseIterable, Sendable {
    case ask
    case merge
    case replace
    case keepBoth
    case skip
}

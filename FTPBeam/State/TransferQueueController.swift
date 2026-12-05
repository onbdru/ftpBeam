import Foundation
import FTPBeamCore
import Observation

@MainActor
@Observable
final class TransferQueueController {
    struct PendingConflict: Identifiable {
        let id = UUID()
        let conflict: TransferConflict
        let continuation: CheckedContinuation<ConflictResolution, Never>
    }

    var items: [TransferItem] = []
    var pendingConflict: PendingConflict?
    private(set) var activeBatchCount: Int = 0
    private(set) var totalCompletedCount: Int = 0

    private let engine = TransferEngine()
    private let settings: AppSettings
    private var batchTasks: [UUID: Task<Void, Never>] = [:]
    private var lastProgressUpdateAt: [UUID: Date] = [:]
    private let maxHistoryItems = 80

    init(settings: AppSettings) {
        self.settings = settings
    }

    var activeItems: [TransferItem] {
        items.filter { !$0.status.isTerminal }
    }

    var completedItems: [TransferItem] {
        items.filter { $0.status.isTerminal }
    }

    var hasActiveTransfers: Bool {
        activeBatchCount > 0 || !activeItems.isEmpty
    }

    var activeCount: Int {
        activeItems.count
    }

    var currentSpeedBytesPerSecond: Double {
        items
            .filter { $0.status == .inProgress }
            .reduce(0) { $0 + $1.bytesPerSecond }
    }

    var overallProgress: Double {
        let relevant = activeItems
        guard !relevant.isEmpty else { return 0 }
        let total = relevant.reduce(Int64(0)) { $0 + max(0, $1.totalBytes) }
        if total > 0 {
            let transferred = relevant.reduce(Int64(0)) { $0 + max(0, $1.transferredBytes) }
            return min(1.0, max(0.0, Double(transferred) / Double(total)))
        }
        let sum = relevant.reduce(0.0) { $0 + $1.progress }
        return sum / Double(relevant.count)
    }

    var estimatedTimeRemaining: TimeInterval? {
        let speed = currentSpeedBytesPerSecond
        guard speed > 1 else { return nil }
        let remainingBytes = activeItems.reduce(Int64(0)) { partial, item in
            partial + max(0, item.totalBytes - item.transferredBytes)
        }
        guard remainingBytes > 0 else { return nil }
        return Double(remainingBytes) / speed
    }

    func enqueue(
        items sourceItems: [FileItem],
        from sourcePane: PaneViewModel,
        to destinationPane: PaneViewModel,
        onComplete: @escaping @Sendable () async -> Void
    ) {
        guard let sourceProvider = sourcePane.activeProvider,
              let destinationProvider = destinationPane.activeProvider else {
            return
        }
        let destinationDir = destinationPane.mode.currentPath
        guard !destinationDir.isEmpty else { return }

        let direction: TransferDirection
        if sourcePane.mode.isLocal && destinationPane.mode.isRemote {
            direction = .upload
        } else if sourcePane.mode.isRemote && destinationPane.mode.isLocal {
            direction = .download
        } else {
            direction = .copy
        }

        if items.isEmpty && activeBatchCount == 0 {
            totalCompletedCount = 0
        }

        let requests = sourceItems.map { TransferRequest(item: $0, destinationDirectory: destinationDir) }
        let filePolicy = settings.fileConflictPolicy
        let folderPolicy = settings.folderConflictPolicy
        let batchID = UUID()
        activeBatchCount += 1

        let task = Task { [weak self] in
            defer {
                self?.finishBatch(id: batchID)
            }
            guard let self else { return }
            await self.engine.enqueueBatch(
                requests: requests,
                source: sourceProvider,
                destination: destinationProvider,
                direction: direction,
                fileConflictPolicy: filePolicy,
                folderConflictPolicy: folderPolicy,
                conflictResolver: { [weak self] conflict in
                    guard let self else { return ConflictResolution(action: .skip) }
                    return await self.requestConflictResolution(conflict)
                },
                onUpdate: { [weak self] updatedItem in
                    Task { @MainActor [weak self] in
                        self?.upsert(updatedItem)
                    }
                }
            )
            if !Task.isCancelled {
                self.handleBatchFinished()
            }
            await onComplete()
        }
        batchTasks[batchID] = task
    }

    func enqueueFinderURLs(
        _ urls: [URL],
        to destinationPane: PaneViewModel,
        onComplete: @escaping @Sendable () async -> Void
    ) {
        guard let destinationProvider = destinationPane.activeProvider else { return }
        let destinationDir = destinationPane.mode.currentPath
        guard !destinationDir.isEmpty else { return }

        if items.isEmpty && activeBatchCount == 0 {
            totalCompletedCount = 0
        }

        let localProvider = LocalFileSystemProvider()
        let direction: TransferDirection = destinationPane.mode.isRemote ? .upload : .copy
        let batchID = UUID()
        activeBatchCount += 1

        let task = Task { [weak self] in
            defer {
                self?.finishBatch(id: batchID)
            }
            guard let self else { return }
            var requests: [TransferRequest] = []
            for url in urls {
                if Task.isCancelled { break }
                if let item = try? await localProvider.stat(path: url.path) {
                    requests.append(TransferRequest(item: item, destinationDirectory: destinationDir))
                }
            }
            guard !requests.isEmpty, !Task.isCancelled else { return }

            let filePolicy = settings.fileConflictPolicy
            let folderPolicy = settings.folderConflictPolicy
            await self.engine.enqueueBatch(
                requests: requests,
                source: localProvider,
                destination: destinationProvider,
                direction: direction,
                fileConflictPolicy: filePolicy,
                folderConflictPolicy: folderPolicy,
                conflictResolver: { [weak self] conflict in
                    guard let self else { return ConflictResolution(action: .skip) }
                    return await self.requestConflictResolution(conflict)
                },
                onUpdate: { [weak self] updatedItem in
                    Task { @MainActor [weak self] in
                        self?.upsert(updatedItem)
                    }
                }
            )
            if !Task.isCancelled {
                self.handleBatchFinished()
            }
            await onComplete()
        }
        batchTasks[batchID] = task
    }

    private func finishBatch(id: UUID) {
        if batchTasks.removeValue(forKey: id) != nil {
            activeBatchCount = max(0, activeBatchCount - 1)
        }
    }

    private func handleBatchFinished() {
        if settings.playCompletionSound, items.contains(where: { $0.status == .completed }) {
            settings.playSound(named: settings.completionSoundName)
        }
        if settings.autoClearCompletedTransfers {
            clearFinished()
        }
    }

    func cancelItem(id: UUID) {
        lastProgressUpdateAt.removeValue(forKey: id)
        Task {
            await engine.cancel(id: id)
        }
        if let idx = items.firstIndex(where: { $0.id == id }), !items[idx].status.isTerminal {
            items[idx].status = .cancelled
            items[idx].bytesPerSecond = 0
            items[idx].etaSeconds = nil
        }
    }

    func stopAll() {
        for task in batchTasks.values {
            task.cancel()
        }
        batchTasks.removeAll()
        activeBatchCount = 0
        lastProgressUpdateAt.removeAll()

        if pendingConflict != nil {
            resolveConflict(with: ConflictResolution(action: .skip, applyToAll: true))
        }

        Task {
            await engine.stopAll()
        }

        for idx in items.indices where !items[idx].status.isTerminal {
            items[idx].status = .cancelled
            items[idx].bytesPerSecond = 0
            items[idx].etaSeconds = nil
        }
    }

    func clearFinished() {
        items.removeAll { $0.status.isTerminal }
        totalCompletedCount = 0
    }

    func resolveConflict(with resolution: ConflictResolution) {
        guard let pending = pendingConflict else { return }
        pendingConflict = nil
        pending.continuation.resume(returning: resolution)
    }

    private func requestConflictResolution(_ conflict: TransferConflict) async -> ConflictResolution {
        await withCheckedContinuation { continuation in
            pendingConflict = PendingConflict(conflict: conflict, continuation: continuation)
        }
    }

    private func upsert(_ item: TransferItem) {
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            if item.status == .inProgress {
                let now = Date()
                if let last = lastProgressUpdateAt[item.id], now.timeIntervalSince(last) < 0.1 {
                    return
                }
                lastProgressUpdateAt[item.id] = now
            } else if item.status.isTerminal {
                lastProgressUpdateAt.removeValue(forKey: item.id)
                if items[index].status != .completed && item.status == .completed {
                    totalCompletedCount += 1
                }
            }
            items[index] = item
        } else {
            if item.status == .inProgress {
                lastProgressUpdateAt[item.id] = Date()
            } else if item.status == .completed {
                totalCompletedCount += 1
            }
            items.insert(item, at: 0)
        }

        if item.status.isTerminal {
            trimTerminalHistoryIfNeeded()
        }
    }

    private func trimTerminalHistoryIfNeeded() {
        var terminalSeen = 0
        items.removeAll { entry in
            guard entry.status.isTerminal else { return false }
            terminalSeen += 1
            return terminalSeen > maxHistoryItems
        }
    }
}

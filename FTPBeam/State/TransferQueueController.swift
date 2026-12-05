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

    private let engine = TransferEngine()
    private let settings: AppSettings

    init(settings: AppSettings) {
        self.settings = settings
    }

    var activeItems: [TransferItem] {
        items.filter { !$0.status.isTerminal }
    }

    var hasActiveTransfers: Bool {
        !activeItems.isEmpty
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

        let requests = sourceItems.map { TransferRequest(item: $0, destinationDirectory: destinationDir) }
        let filePolicy = settings.fileConflictPolicy
        let folderPolicy = settings.folderConflictPolicy
        Task { [weak self] in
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
            self.handleBatchFinished()
            await onComplete()
        }
    }

    func enqueueFinderURLs(
        _ urls: [URL],
        to destinationPane: PaneViewModel,
        onComplete: @escaping @Sendable () async -> Void
    ) {
        guard let destinationProvider = destinationPane.activeProvider else { return }
        let destinationDir = destinationPane.mode.currentPath
        guard !destinationDir.isEmpty else { return }

        let localProvider = LocalFileSystemProvider()
        let direction: TransferDirection = destinationPane.mode.isRemote ? .upload : .copy

        Task { [weak self] in
            guard let self else { return }
            var requests: [TransferRequest] = []
            for url in urls {
                if let item = try? await localProvider.stat(path: url.path) {
                    requests.append(TransferRequest(item: item, destinationDirectory: destinationDir))
                }
            }
            guard !requests.isEmpty else { return }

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
            self.handleBatchFinished()
            await onComplete()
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
            items[index] = item
        } else {
            items.insert(item, at: 0)
        }
    }
}

import Foundation

public struct TransferRequest: Sendable {
    public let item: FileItem
    public let destinationDirectory: String

    public init(item: FileItem, destinationDirectory: String) {
        self.item = item
        self.destinationDirectory = destinationDirectory
    }
}

public actor TransferEngine {
    private var activeTasks: [UUID: Task<Void, Never>] = [:]
    private var cancelledIDs: Set<UUID> = []
    private var stopGeneration: UInt64 = 0

    public init() {}

    public func enqueueBatch(
        requests: [TransferRequest],
        source: any FileSystemProvider,
        destination: any FileSystemProvider,
        direction: TransferDirection,
        fileConflictPolicy: FileConflictPolicy = .ask,
        folderConflictPolicy: FolderConflictPolicy = .merge,
        conflictResolver: @escaping ConflictResolver,
        onUpdate: @escaping @Sendable (TransferItem) -> Void
    ) async {
        let batchGeneration = stopGeneration
        var batchApplyAllAction: ConflictAction?

        // Flatten directory entries into concrete transfer units while creating target folders
        for request in requests {
            if Task.isCancelled || stopGeneration != batchGeneration { break }
            await transferEntry(
                item: request.item,
                destinationDirectory: request.destinationDirectory,
                source: source,
                destination: destination,
                direction: direction,
                fileConflictPolicy: fileConflictPolicy,
                folderConflictPolicy: folderConflictPolicy,
                batchGeneration: batchGeneration,
                batchApplyAllAction: &batchApplyAllAction,
                conflictResolver: conflictResolver,
                onUpdate: onUpdate
            )
        }
    }

    public func cancel(id: UUID) {
        cancelledIDs.insert(id)
        activeTasks[id]?.cancel()
        activeTasks.removeValue(forKey: id)
    }

    public func stopAll() {
        stopGeneration &+= 1
        for (id, task) in activeTasks {
            cancelledIDs.insert(id)
            task.cancel()
        }
        activeTasks.removeAll()
    }

    private func transferEntry(
        item: FileItem,
        destinationDirectory: String,
        source: any FileSystemProvider,
        destination: any FileSystemProvider,
        direction: TransferDirection,
        fileConflictPolicy: FileConflictPolicy,
        folderConflictPolicy: FolderConflictPolicy,
        batchGeneration: UInt64,
        batchApplyAllAction: inout ConflictAction?,
        conflictResolver: @escaping ConflictResolver,
        onUpdate: @escaping @Sendable (TransferItem) -> Void
    ) async {
        if Task.isCancelled || stopGeneration != batchGeneration { return }
        var targetPath = RemotePathUtilities.joining(destinationDirectory, item.name)

        if item.isDirectory {
            if (try? await destination.stat(path: targetPath)) != nil {
                switch folderConflictPolicy {
                case .merge:
                    break
                case .replace:
                    do {
                        try await destination.delete(path: targetPath, isDirectory: true)
                        try await destination.createDirectory(at: targetPath)
                    } catch {
                        let failed = TransferItem(
                            fileName: item.name,
                            sourcePath: item.path,
                            destinationPath: targetPath,
                            direction: direction,
                            isDirectory: true,
                            status: .failed(error.localizedDescription)
                        )
                        onUpdate(failed)
                        return
                    }
                case .keepBoth:
                    let uniqueName = await makeUniqueFileName(
                        baseName: item.name,
                        in: destinationDirectory,
                        destination: destination
                    )
                    targetPath = RemotePathUtilities.joining(destinationDirectory, uniqueName)
                    do {
                        try await destination.createDirectory(at: targetPath)
                    } catch {
                        let failed = TransferItem(
                            fileName: item.name,
                            sourcePath: item.path,
                            destinationPath: targetPath,
                            direction: direction,
                            isDirectory: true,
                            status: .failed(error.localizedDescription)
                        )
                        onUpdate(failed)
                        return
                    }
                case .skip:
                    let skipped = TransferItem(
                        fileName: item.name,
                        sourcePath: item.path,
                        destinationPath: targetPath,
                        direction: direction,
                        isDirectory: true,
                        status: .skipped
                    )
                    onUpdate(skipped)
                    return
                case .ask:
                    let resolution: ConflictResolution
                    if let saved = batchApplyAllAction {
                        resolution = ConflictResolution(action: saved, applyToAll: true)
                    } else {
                        let conflict = TransferConflict(
                            fileName: item.name,
                            destinationPath: targetPath,
                            existingSize: nil,
                            incomingSize: nil
                        )
                        resolution = await conflictResolver(conflict)
                        if resolution.applyToAll {
                            batchApplyAllAction = resolution.action
                        }
                    }
                    switch resolution.action {
                    case .overwrite:
                        break
                    case .skip:
                        let skipped = TransferItem(
                            fileName: item.name,
                            sourcePath: item.path,
                            destinationPath: targetPath,
                            direction: direction,
                            isDirectory: true,
                            status: .skipped
                        )
                        onUpdate(skipped)
                        return
                    case .rename(let suggested):
                        let unique = suggested.trimmingCharacters(in: .whitespacesAndNewlines)
                        let candidate = unique.isEmpty ? await makeUniqueFileName(baseName: item.name, in: destinationDirectory, destination: destination) : unique
                        targetPath = RemotePathUtilities.joining(destinationDirectory, candidate)
                        try? await destination.createDirectory(at: targetPath)
                    }
                }
            } else {
                do {
                    try await destination.createDirectory(at: targetPath)
                } catch let error as FileSystemError {
                    if case .alreadyExists = error {
                        // Directory already exists; merge contents into it
                    } else {
                        let failed = TransferItem(
                            fileName: item.name,
                            sourcePath: item.path,
                            destinationPath: targetPath,
                            direction: direction,
                            isDirectory: true,
                            status: .failed(error.localizedDescription)
                        )
                        onUpdate(failed)
                        return
                    }
                } catch {
                    let failed = TransferItem(
                        fileName: item.name,
                        sourcePath: item.path,
                        destinationPath: targetPath,
                        direction: direction,
                        isDirectory: true,
                        status: .failed(error.localizedDescription)
                    )
                    onUpdate(failed)
                    return
                }
            }

            let children: [FileItem]
            do {
                children = try await source.listDirectory(at: item.path)
            } catch {
                let failed = TransferItem(
                    fileName: item.name,
                    sourcePath: item.path,
                    destinationPath: targetPath,
                    direction: direction,
                    isDirectory: true,
                    status: .failed(error.localizedDescription)
                )
                onUpdate(failed)
                return
            }

            for child in children {
                if Task.isCancelled || stopGeneration != batchGeneration { break }
                await transferEntry(
                    item: child,
                    destinationDirectory: targetPath,
                    source: source,
                    destination: destination,
                    direction: direction,
                    fileConflictPolicy: fileConflictPolicy,
                    folderConflictPolicy: folderConflictPolicy,
                    batchGeneration: batchGeneration,
                    batchApplyAllAction: &batchApplyAllAction,
                    conflictResolver: conflictResolver,
                    onUpdate: onUpdate
                )
            }
            return
        }

        // Resolve file naming conflicts
        var finalPath = targetPath
        var finalName = item.name
        if let existing = try? await destination.stat(path: finalPath) {
            let resolution: ConflictResolution
            switch fileConflictPolicy {
            case .overwrite:
                resolution = ConflictResolution(action: .overwrite, applyToAll: true)
            case .skip:
                resolution = ConflictResolution(action: .skip, applyToAll: true)
            case .keepBoth:
                resolution = ConflictResolution(action: .rename(item.name), applyToAll: true)
            case .ask:
                if let savedAction = batchApplyAllAction {
                    resolution = ConflictResolution(action: savedAction, applyToAll: true)
                } else {
                    let conflict = TransferConflict(
                        fileName: item.name,
                        destinationPath: finalPath,
                        existingSize: existing.isDirectory ? nil : existing.size,
                        incomingSize: item.size
                    )
                    resolution = await conflictResolver(conflict)
                    if resolution.applyToAll {
                        batchApplyAllAction = resolution.action
                    }
                }
            }

            switch resolution.action {
            case .overwrite:
                break
            case .skip:
                let skipped = TransferItem(
                    fileName: item.name,
                    sourcePath: item.path,
                    destinationPath: finalPath,
                    direction: direction,
                    isDirectory: false,
                    totalBytes: item.size,
                    transferredBytes: 0,
                    status: .skipped
                )
                onUpdate(skipped)
                return
            case .rename(let suggestedName):
                let candidateName: String
                if resolution.applyToAll {
                    candidateName = await makeUniqueFileName(
                        baseName: item.name,
                        in: destinationDirectory,
                        destination: destination
                    )
                } else {
                    let trimmed = suggestedName.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed.isEmpty || trimmed == item.name {
                        candidateName = await makeUniqueFileName(
                            baseName: item.name,
                            in: destinationDirectory,
                            destination: destination
                        )
                    } else {
                        let candidatePath = RemotePathUtilities.joining(destinationDirectory, trimmed)
                        if (try? await destination.stat(path: candidatePath)) != nil {
                            candidateName = await makeUniqueFileName(
                                baseName: trimmed,
                                in: destinationDirectory,
                                destination: destination
                            )
                        } else {
                            candidateName = trimmed
                        }
                    }
                }
                finalName = candidateName
                finalPath = RemotePathUtilities.joining(destinationDirectory, candidateName)
            }
        }

        if Task.isCancelled || stopGeneration != batchGeneration { return }

        let transferID = UUID()
        var currentItem = TransferItem(
            id: transferID,
            fileName: finalName,
            sourcePath: item.path,
            destinationPath: finalPath,
            direction: direction,
            isDirectory: false,
            totalBytes: item.size,
            transferredBytes: 0,
            status: .inProgress
        )
        onUpdate(currentItem)

        let startTime = Date()
        let task = Task {
            do {
                let progressBox = ProgressTracker(
                    item: currentItem,
                    startTime: startTime,
                    onUpdate: onUpdate
                )

                try await performSingleFileTransfer(
                    sourcePath: item.path,
                    destinationPath: finalPath,
                    source: source,
                    destination: destination
                ) { transferred, total in
                    progressBox.update(transferred: transferred, total: total)
                }

                currentItem.status = .completed
                currentItem.transferredBytes = max(currentItem.totalBytes, progressBox.latestTransferred)
                currentItem.totalBytes = max(currentItem.totalBytes, currentItem.transferredBytes)
                currentItem.etaSeconds = 0
                onUpdate(currentItem)
            } catch let error as FileSystemError where error == .cancelled {
                currentItem.status = .cancelled
                currentItem.bytesPerSecond = 0
                currentItem.etaSeconds = nil
                onUpdate(currentItem)
            } catch is CancellationError {
                currentItem.status = .cancelled
                currentItem.bytesPerSecond = 0
                currentItem.etaSeconds = nil
                onUpdate(currentItem)
            } catch {
                currentItem.status = .failed(error.localizedDescription)
                currentItem.bytesPerSecond = 0
                currentItem.etaSeconds = nil
                onUpdate(currentItem)
            }
        }

        activeTasks[transferID] = task
        await task.value
        activeTasks.removeValue(forKey: transferID)
        cancelledIDs.remove(transferID)
    }

    private func performSingleFileTransfer(
        sourcePath: String,
        destinationPath: String,
        source: any FileSystemProvider,
        destination: any FileSystemProvider,
        progress: @escaping TransferProgressHandler
    ) async throws {
        let sourceIsLocal = source is LocalFileSystemProvider
        let destIsLocal = destination is LocalFileSystemProvider

        if sourceIsLocal && destIsLocal {
            try await destination.upload(
                localURL: URL(fileURLWithPath: sourcePath),
                to: destinationPath,
                progress: progress
            )
        } else if sourceIsLocal {
            try await destination.upload(
                localURL: URL(fileURLWithPath: sourcePath),
                to: destinationPath,
                progress: progress
            )
        } else if destIsLocal {
            try await source.download(
                remotePath: sourcePath,
                to: URL(fileURLWithPath: destinationPath),
                progress: progress
            )
        } else {
            // Remote -> Remote via temporary relay file
            let tempURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("ftpbeam-relay-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: tempURL) }

            try await source.download(remotePath: sourcePath, to: tempURL) { bytes, total in
                let scaledTotal = total.map { $0 * 2 }
                progress(bytes, scaledTotal)
            }
            let downloadedSize = (try? FileManager.default.attributesOfItem(atPath: tempURL.path)[.size] as? NSNumber)?.int64Value ?? 0
            try await destination.upload(localURL: tempURL, to: destinationPath) { bytes, total in
                let baseTotal = total ?? downloadedSize
                progress(downloadedSize + bytes, baseTotal * 2)
            }
        }
    }

    private func makeUniqueFileName(
        baseName: String,
        in directory: String,
        destination: any FileSystemProvider
    ) async -> String {
        let nsName = baseName as NSString
        let ext = nsName.pathExtension
        let stem = nsName.deletingPathExtension

        for index in 1...999 {
            let candidate = ext.isEmpty
                ? "\(stem) (\(index))"
                : "\(stem) (\(index)).\(ext)"
            let path = RemotePathUtilities.joining(directory, candidate)
            if (try? await destination.stat(path: path)) == nil {
                return candidate
            }
        }
        return "\(stem)-\(UUID().uuidString.prefix(6))" + (ext.isEmpty ? "" : ".\(ext)")
    }
}

private final class ProgressTracker: @unchecked Sendable {
    private let lock = NSLock()
    private var item: TransferItem
    private let startTime: Date
    private var lastReportTime: Date = .distantPast
    private let onUpdate: @Sendable (TransferItem) -> Void
    private(set) var latestTransferred: Int64 = 0

    init(item: TransferItem, startTime: Date, onUpdate: @escaping @Sendable (TransferItem) -> Void) {
        self.item = item
        self.startTime = startTime
        self.onUpdate = onUpdate
    }

    func update(transferred: Int64, total: Int64?) {
        lock.lock()
        latestTransferred = transferred
        let now = Date()
        let elapsed = max(0.05, now.timeIntervalSince(startTime))
        let shouldEmit = now.timeIntervalSince(lastReportTime) >= 0.08 || (total != nil && transferred >= total!)
        if !shouldEmit {
            lock.unlock()
            return
        }
        lastReportTime = now

        item.transferredBytes = transferred
        if let total, total > 0 {
            item.totalBytes = total
        }
        let speed = Double(transferred) / elapsed
        item.bytesPerSecond = speed
        if item.totalBytes > transferred && speed > 1 {
            item.etaSeconds = Double(item.totalBytes - transferred) / speed
        } else {
            item.etaSeconds = nil
        }
        let snapshot = item
        lock.unlock()

        onUpdate(snapshot)
    }
}

@testable import FTPBeamCore
import os
import XCTest

final class TransferEngineTests: XCTestCase {
    private var tempRoot: URL!
    private var sourceDir: URL!
    private var destDir: URL!
    private var provider: LocalFileSystemProvider!
    private var engine: TransferEngine!

    override func setUp() async throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("FTPBeamTransferTests-\(UUID().uuidString)", isDirectory: true)
        sourceDir = tempRoot.appendingPathComponent("src", isDirectory: true)
        destDir = tempRoot.appendingPathComponent("dst", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)
        provider = LocalFileSystemProvider()
        engine = TransferEngine()
    }

    override func tearDown() async throws {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
    }

    func testLocalToLocalFileTransferAndProgress() async throws {
        let srcFile = sourceDir.appendingPathComponent("hello.txt")
        let data = Data(repeating: 0x41, count: 64 * 1024)
        try data.write(to: srcFile)
        let item = try await provider.stat(path: srcFile.path)

        let updates = OSAllocatedUnfairLock<[TransferItem]>(initialState: [])
        await engine.enqueueBatch(
            requests: [TransferRequest(item: item, destinationDirectory: destDir.path)],
            source: provider,
            destination: provider,
            direction: .copy,
            conflictResolver: { _ in ConflictResolution(action: .overwrite) },
            onUpdate: { updated in
                updates.withLock { $0.append(updated) }
            }
        )

        let dstFile = destDir.appendingPathComponent("hello.txt")
        XCTAssertEqual(try Data(contentsOf: dstFile), data)

        let recorded = updates.withLock { $0 }
        XCTAssertEqual(recorded.last?.status, .completed)
        XCTAssertEqual(recorded.last?.progress, 1.0)
    }

    func testConflictResolutionsOverwriteSkipRenameAndApplyToAll() async throws {
        let aSrc = sourceDir.appendingPathComponent("a.txt")
        let bSrc = sourceDir.appendingPathComponent("b.txt")
        try Data("new-a".utf8).write(to: aSrc)
        try Data("new-b".utf8).write(to: bSrc)

        let aDst = destDir.appendingPathComponent("a.txt")
        let bDst = destDir.appendingPathComponent("b.txt")
        try Data("old-a".utf8).write(to: aDst)
        try Data("old-b".utf8).write(to: bDst)

        let aItem = try await provider.stat(path: aSrc.path)
        let bItem = try await provider.stat(path: bSrc.path)

        // Test Skip with applyToAll = true
        let promptCount = OSAllocatedUnfairLock<Int>(initialState: 0)
        await engine.enqueueBatch(
            requests: [
                TransferRequest(item: aItem, destinationDirectory: destDir.path),
                TransferRequest(item: bItem, destinationDirectory: destDir.path)
            ],
            source: provider,
            destination: provider,
            direction: .copy,
            conflictResolver: { _ in
                promptCount.withLock { $0 += 1 }
                return ConflictResolution(action: .skip, applyToAll: true)
            },
            onUpdate: { _ in }
        )

        XCTAssertEqual(promptCount.withLock { $0 }, 1)
        XCTAssertEqual(try String(contentsOf: aDst, encoding: .utf8), "old-a")
        XCTAssertEqual(try String(contentsOf: bDst, encoding: .utf8), "old-b")

        // Test Rename
        await engine.enqueueBatch(
            requests: [TransferRequest(item: aItem, destinationDirectory: destDir.path)],
            source: provider,
            destination: provider,
            direction: .copy,
            conflictResolver: { _ in
                ConflictResolution(action: .rename("a-copy.txt"), applyToAll: false)
            },
            onUpdate: { _ in }
        )
        let renamedDst = destDir.appendingPathComponent("a-copy.txt")
        XCTAssertEqual(try String(contentsOf: renamedDst, encoding: .utf8), "new-a")

        // Test Overwrite
        await engine.enqueueBatch(
            requests: [TransferRequest(item: aItem, destinationDirectory: destDir.path)],
            source: provider,
            destination: provider,
            direction: .copy,
            conflictResolver: { _ in
                ConflictResolution(action: .overwrite, applyToAll: false)
            },
            onUpdate: { _ in }
        )
        XCTAssertEqual(try String(contentsOf: aDst, encoding: .utf8), "new-a")
    }

    func testRecursiveDirectoryTransfer() async throws {
        let nestedDir = sourceDir.appendingPathComponent("folder/sub", isDirectory: true)
        try FileManager.default.createDirectory(at: nestedDir, withIntermediateDirectories: true)
        let nestedFile = nestedDir.appendingPathComponent("note.txt")
        try Data("nested".utf8).write(to: nestedFile)

        let rootFolder = try await provider.stat(path: sourceDir.appendingPathComponent("folder").path)
        await engine.enqueueBatch(
            requests: [TransferRequest(item: rootFolder, destinationDirectory: destDir.path)],
            source: provider,
            destination: provider,
            direction: .upload,
            conflictResolver: { _ in ConflictResolution(action: .overwrite) },
            onUpdate: { _ in }
        )

        let copiedFile = destDir.appendingPathComponent("folder/sub/note.txt")
        XCTAssertEqual(try String(contentsOf: copiedFile, encoding: .utf8), "nested")
    }

    func testStopAllAbortsRemainingFilesInBatch() async throws {
        var requests: [TransferRequest] = []
        let payload = Data(repeating: 0x5A, count: 16 * 1024)
        for index in 0..<25 {
            let srcFile = sourceDir.appendingPathComponent("item-\(index).bin")
            try payload.write(to: srcFile)
            let item = try await provider.stat(path: srcFile.path)
            requests.append(TransferRequest(item: item, destinationDirectory: destDir.path))
        }

        let stopTriggered = OSAllocatedUnfairLock<Bool>(initialState: false)
        let batchTask = Task {
            await engine.enqueueBatch(
                requests: requests,
                source: provider,
                destination: provider,
                direction: .copy,
                conflictResolver: { _ in ConflictResolution(action: .overwrite) },
                onUpdate: { item in
                    if item.status == .completed {
                        let shouldTrigger = stopTriggered.withLock { already in
                            if already { return false }
                            already = true
                            return true
                        }
                        if shouldTrigger {
                            Task { await self.engine.stopAll() }
                        }
                    }
                }
            )
        }

        await batchTask.value

        let copiedContents = try FileManager.default.contentsOfDirectory(atPath: destDir.path)
        XCTAssertTrue(stopTriggered.withLock { $0 })
        XCTAssertLessThan(copiedContents.count, requests.count)
    }
}

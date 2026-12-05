@testable import FTPBeamCore
import os
import XCTest

final class LocalFileSystemProviderTests: XCTestCase {
    private var tempRoot: URL!
    private var provider: LocalFileSystemProvider!

    override func setUp() async throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("FTPBeamTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        provider = LocalFileSystemProvider()
    }

    override func tearDown() async throws {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
    }

    func testDirectoryFileLifecycleAndPermissions() async throws {
        let dirPath = tempRoot.appendingPathComponent("folder").path
        try await provider.createDirectory(at: dirPath)

        // Upload a local source file into the directory
        let sourceURL = tempRoot.appendingPathComponent("source.txt")
        let payload = Data("Hello FTP Beam!".utf8)
        try payload.write(to: sourceURL)

        let uploadedPath = RemotePathUtilities.joining(dirPath, "uploaded.txt")
        let progressBox = OSAllocatedUnfairLock<[Int64]>(initialState: [])
        try await provider.upload(localURL: sourceURL, to: uploadedPath) { bytes, _ in
            progressBox.withLock { $0.append(bytes) }
        }
        let reportedProgress = progressBox.withLock { $0 }
        XCTAssertFalse(reportedProgress.isEmpty)
        XCTAssertEqual(reportedProgress.last, Int64(payload.count))

        // Hidden file check
        let hiddenURL = tempRoot.appendingPathComponent("folder/.hidden")
        try Data("secret".utf8).write(to: hiddenURL)

        let listed = try await provider.listDirectory(at: dirPath)
        XCTAssertEqual(Set(listed.map(\.name)), ["uploaded.txt", ".hidden"])
        XCTAssertTrue(listed.first(where: { $0.name == ".hidden" })?.isHidden == true)

        // Stat & single chmod
        try await provider.setPermissions(0o755, at: uploadedPath, recursive: false)
        let statItem = try await provider.stat(path: uploadedPath)
        XCTAssertEqual(statItem.permissions, 0o755)
        XCTAssertEqual(statItem.permissionsSymbolicString, "rwxr-xr-x")

        // Recursive chmod on folder
        try await provider.setPermissions(0o700, at: dirPath, recursive: true)
        let hiddenStat = try await provider.stat(path: hiddenURL.path)
        XCTAssertEqual(hiddenStat.permissions, 0o700)

        // Rename & download
        let renamedPath = RemotePathUtilities.joining(dirPath, "renamed.txt")
        try await provider.rename(from: uploadedPath, to: renamedPath)

        let downloadedURL = tempRoot.appendingPathComponent("downloaded.txt")
        try await provider.download(remotePath: renamedPath, to: downloadedURL, progress: nil)
        let downloadedData = try Data(contentsOf: downloadedURL)
        XCTAssertEqual(downloadedData, payload)

        // Delete directory recursively
        try await provider.delete(path: dirPath, isDirectory: true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dirPath))
    }
}

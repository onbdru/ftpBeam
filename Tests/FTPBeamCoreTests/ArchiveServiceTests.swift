@testable import FTPBeamCore
import XCTest

final class ArchiveServiceTests: XCTestCase {
    func testCompressAndExtractLocalZip() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("FTPBeamArchiveTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let fileURL = tempRoot.appendingPathComponent("sample.txt")
        try Data("Archive Payload".utf8).write(to: fileURL)

        let provider = LocalFileSystemProvider()
        let item = try await provider.stat(path: fileURL.path)

        let archivePath = try await ArchiveService.compressLocal(
            items: [item],
            in: tempRoot.path,
            archiveName: "bundle.zip"
        )
        XCTAssertTrue(FileManager.default.fileExists(atPath: archivePath))
        XCTAssertTrue(ArchiveService.isSupportedArchive("bundle.zip"))
        XCTAssertTrue(ArchiveService.isSupportedArchive("backup.tar.gz"))
        XCTAssertFalse(ArchiveService.isSupportedArchive("readme.txt"))

        // Remove original file and extract back from ZIP
        try FileManager.default.removeItem(at: fileURL)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))

        let archiveItem = try await provider.stat(path: archivePath)
        try await ArchiveService.extractLocal(archive: archiveItem, in: tempRoot.path)

        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path))
        XCTAssertEqual(try String(contentsOf: fileURL, encoding: .utf8), "Archive Payload")
    }
}

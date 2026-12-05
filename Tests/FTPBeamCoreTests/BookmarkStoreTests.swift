@testable import FTPBeamCore
import XCTest

final class BookmarkStoreTests: XCTestCase {
    func testSaveLoadAndExportImportBookmarks() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FTPBeamBookmarkStoreTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let storeURL = tempDir.appendingPathComponent("bookmarks.json")
        let exportURL = tempDir.appendingPathComponent("export.json")
        let store = BookmarkStore(storageURL: storeURL)

        let initial = await store.load()
        XCTAssertTrue(initial.isEmpty)

        let first = Bookmark(
            name: "Web Server",
            protocolType: .sftp,
            host: "web.example.com",
            username: "deploy",
            authMethod: .sshKey,
            sshKeyPath: "~/.ssh/id_ed25519",
            remotePath: "/var/www",
            localPath: "/tmp"
        )
        let second = Bookmark(
            name: "Legacy FTP",
            protocolType: .ftpsExplicit,
            host: "ftp.example.com",
            username: "ftpuser"
        )

        try await store.save([first, second])
        let loaded = await store.load()
        XCTAssertEqual(loaded, [first, second])

        try await store.exportJSON([first, second], to: exportURL)
        let exportedData = try Data(contentsOf: exportURL)
        let rawObjects = try XCTUnwrap(JSONSerialization.jsonObject(with: exportedData) as? [[String: Any]])
        XCTAssertEqual(rawObjects.count, 2)
        for object in rawObjects {
            XCTAssertNil(object["password"])
            XCTAssertNil(object["passphrase"])
        }

        let imported = try await store.importJSON(from: exportURL)
        XCTAssertEqual(imported, [first, second])
    }

    func testInMemoryKeychainStoreCredentialsLifecycle() throws {
        let keychain = InMemoryKeychainStore()
        let bookmarkID = UUID()

        let empty = keychain.credentials(for: bookmarkID)
        XCTAssertNil(empty.password)
        XCTAssertNil(empty.passphrase)

        try keychain.saveCredentials(
            ConnectionCredentials(password: "s3cr3t", passphrase: "key-phrase"),
            for: bookmarkID
        )

        let saved = keychain.credentials(for: bookmarkID)
        XCTAssertEqual(saved.password, "s3cr3t")
        XCTAssertEqual(saved.passphrase, "key-phrase")

        // Clearing password while keeping passphrase
        try keychain.saveCredentials(
            ConnectionCredentials(password: nil, passphrase: "updated"),
            for: bookmarkID
        )
        let partial = keychain.credentials(for: bookmarkID)
        XCTAssertNil(partial.password)
        XCTAssertEqual(partial.passphrase, "updated")

        try keychain.deleteCredentials(for: bookmarkID)
        let deleted = keychain.credentials(for: bookmarkID)
        XCTAssertNil(deleted.password)
        XCTAssertNil(deleted.passphrase)
    }
}

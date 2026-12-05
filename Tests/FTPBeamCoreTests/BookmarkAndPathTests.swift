@testable import FTPBeamCore
import XCTest

final class BookmarkAndPathTests: XCTestCase {
    func testBookmarkDefaultPortsAndCodableExcludesSecrets() throws {
        XCTAssertEqual(ProtocolType.sftp.defaultPort, 22)
        XCTAssertEqual(ProtocolType.ftp.defaultPort, 21)
        XCTAssertEqual(ProtocolType.ftpsExplicit.defaultPort, 21)
        XCTAssertEqual(ProtocolType.ftpsImplicit.defaultPort, 990)

        let bookmark = Bookmark(
            name: "Production",
            protocolType: .sftp,
            host: "prod.example.com",
            username: "deploy",
            authMethod: .sshKey,
            sshKeyPath: "~/.ssh/id_ed25519",
            remotePath: "/var/www",
            localPath: "/Users/test/Sites"
        )
        XCTAssertEqual(bookmark.port, 22)

        let data = try JSONEncoder().encode(bookmark)
        let jsonString = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertFalse(jsonString.contains("password"))
        XCTAssertFalse(jsonString.contains("passphrase"))

        let decoded = try JSONDecoder().decode(Bookmark.self, from: data)
        XCTAssertEqual(decoded, bookmark)
    }

    func testRemotePathUtilities() {
        XCTAssertEqual(RemotePathUtilities.normalize(""), "/")
        XCTAssertEqual(RemotePathUtilities.normalize("/var/www/../html/./"), "/var/html")
        XCTAssertEqual(RemotePathUtilities.joining("/", "etc"), "/etc")
        XCTAssertEqual(RemotePathUtilities.joining("/var/www", "index.html"), "/var/www/index.html")
        XCTAssertEqual(RemotePathUtilities.parent(of: "/var/www/index.html"), "/var/www")
        XCTAssertEqual(RemotePathUtilities.parent(of: "/var"), "/")
        XCTAssertEqual(RemotePathUtilities.parent(of: "/"), "/")
        XCTAssertEqual(RemotePathUtilities.lastComponent(of: "/var/www/index.html"), "index.html")
    }
}

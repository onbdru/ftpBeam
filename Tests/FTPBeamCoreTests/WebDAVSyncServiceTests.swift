@testable import FTPBeamCore
import XCTest

final class WebDAVSyncServiceTests: XCTestCase {
    func testURLConstruction() throws {
        let config1 = WebDAVConfig(
            baseURL: "https://webdav.yandex.ru",
            username: "user",
            password: "secret",
            folderName: "FTPBeam"
        )
        XCTAssertEqual(try WebDAVSyncService.folderURL(for: config1).absoluteString, "https://webdav.yandex.ru/FTPBeam/")
        XCTAssertEqual(try WebDAVSyncService.bookmarksFileURL(for: config1).absoluteString, "https://webdav.yandex.ru/FTPBeam/bookmarks.json")

        let config2 = WebDAVConfig(
            baseURL: "https://cloud.example.com/remote.php/dav/files/user/",
            username: "user",
            password: "secret",
            folderName: "/Apps/FTPBeam/"
        )
        XCTAssertEqual(
            try WebDAVSyncService.bookmarksFileURL(for: config2).absoluteString,
            "https://cloud.example.com/remote.php/dav/files/user/Apps/FTPBeam/bookmarks.json"
        )
    }

    func testInvalidURLThrows() {
        let invalid = WebDAVConfig(baseURL: "not-a-url", username: "", password: "", folderName: "FTPBeam")
        XCTAssertThrowsError(try WebDAVSyncService.folderURL(for: invalid)) { error in
            XCTAssertEqual(error as? WebDAVError, .invalidURL)
        }
    }
}

@testable import FTPBeamCore
import XCTest

final class FTPListingParserTests: XCTestCase {
    func testParseMLSD() {
        let raw = """
        type=cdir;modify=20260110120000;unix.mode=0755; .
        type=pdir;modify=20260110120000;unix.mode=0755; ..
        type=dir;modify=20260115103045;unix.mode=0755;unix.owner=alice;unix.group=staff; My Folder
        type=file;size=2048;modify=20260116081500.500;unix.mode=0644; .env
        type=OS.unix=symlink;size=14;modify=20260116090000;unix.mode=0777; current
        """

        let items = FTPListingParser.parseMLSD(raw, directoryPath: "/var/www")
        XCTAssertEqual(items.count, 3)

        let folder = items[0]
        XCTAssertEqual(folder.name, "My Folder")
        XCTAssertEqual(folder.path, "/var/www/My Folder")
        XCTAssertTrue(folder.isDirectory)
        XCTAssertFalse(folder.isSymlink)
        XCTAssertEqual(folder.permissions, 0o755)
        XCTAssertEqual(folder.owner, "alice")
        XCTAssertEqual(folder.group, "staff")
        XCTAssertNotNil(folder.modifiedDate)

        let hidden = items[1]
        XCTAssertEqual(hidden.name, ".env")
        XCTAssertTrue(hidden.isHidden)
        XCTAssertFalse(hidden.isDirectory)
        XCTAssertEqual(hidden.size, 2048)
        XCTAssertEqual(hidden.permissionsOctalString, "644")

        let link = items[2]
        XCTAssertEqual(link.name, "current")
        XCTAssertTrue(link.isSymlink)
        XCTAssertEqual(link.permissions, 0o777)
    }

    func testParseUnixList() {
        let raw = """
        total 24
        drwxr-xr-x   3 root  wheel   96 Jan  5 12:30 .
        drwxr-xr-x  10 root  wheel  320 Jan  5 12:30 ..
        drwxr-x---   5 user  staff  160 Feb 14  2025 Project Files
        -rw-r--r--   1 user  staff 1024 Mar  3 09:45 .htaccess
        lrwxr-xr-x   1 user  staff   12 Apr 20  2024 latest -> releases/v2
        """

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let refDate = calendar.date(from: DateComponents(year: 2026, month: 5, day: 1))!

        let items = FTPListingParser.parseUnixList(raw, directoryPath: "/", referenceDate: refDate)
        XCTAssertEqual(items.count, 3)

        let dir = items[0]
        XCTAssertEqual(dir.name, "Project Files")
        XCTAssertEqual(dir.path, "/Project Files")
        XCTAssertTrue(dir.isDirectory)
        XCTAssertEqual(dir.permissions, 0o750)
        XCTAssertEqual(dir.owner, "user")
        XCTAssertEqual(dir.group, "staff")

        let hidden = items[1]
        XCTAssertEqual(hidden.name, ".htaccess")
        XCTAssertTrue(hidden.isHidden)
        XCTAssertFalse(hidden.isDirectory)
        XCTAssertEqual(hidden.size, 1024)
        XCTAssertEqual(hidden.permissions, 0o644)

        let link = items[2]
        XCTAssertEqual(link.name, "latest")
        XCTAssertTrue(link.isSymlink)
        XCTAssertEqual(link.path, "/latest")
    }
}

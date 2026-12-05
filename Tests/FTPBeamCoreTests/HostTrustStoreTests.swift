@testable import FTPBeamCore
import XCTest

final class HostTrustStoreTests: XCTestCase {
    func testTrustLifecycleAndPersistence() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FTPBeamTrustTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let storeURL = tempDir.appendingPathComponent("known_hosts.json")
        let store = HostTrustStore(storageURL: storeURL)

        let initial = await store.status(
            forHost: "Example.COM",
            port: 22,
            kind: .sshHostKey,
            fingerprint: "SHA256:abc"
        )
        XCTAssertEqual(initial, .unknown)

        try await store.trust(
            host: "example.com",
            port: 22,
            kind: .sshHostKey,
            fingerprint: "SHA256:abc"
        )

        let trusted = await store.status(
            forHost: "example.com",
            port: 22,
            kind: .sshHostKey,
            fingerprint: "SHA256:abc"
        )
        XCTAssertEqual(trusted, .trusted)

        // Reload from disk in a fresh instance
        let reloaded = HostTrustStore(storageURL: storeURL)
        let reloadedStatus = await reloaded.status(
            forHost: "EXAMPLE.com",
            port: 22,
            kind: .sshHostKey,
            fingerprint: "SHA256:abc"
        )
        XCTAssertEqual(reloadedStatus, .trusted)

        let mismatch = await reloaded.status(
            forHost: "example.com",
            port: 22,
            kind: .sshHostKey,
            fingerprint: "SHA256:xyz"
        )
        XCTAssertEqual(mismatch, .mismatch(previous: "SHA256:abc"))

        try await reloaded.removeTrust(host: "example.com", port: 22, kind: .sshHostKey)
        let afterRemove = await reloaded.status(
            forHost: "example.com",
            port: 22,
            kind: .sshHostKey,
            fingerprint: "SHA256:abc"
        )
        XCTAssertEqual(afterRemove, .unknown)
    }
}

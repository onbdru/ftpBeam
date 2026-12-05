import Foundation

public actor BookmarkStore {
    public static let defaultStorageURL: URL = {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("FTPBeam", isDirectory: true)
            .appendingPathComponent("bookmarks.json")
    }()

    private let storageURL: URL

    public init(storageURL: URL = BookmarkStore.defaultStorageURL) {
        self.storageURL = storageURL
    }

    public func load() -> [Bookmark] {
        guard let data = try? Data(contentsOf: storageURL) else {
            return []
        }
        let decoder = JSONDecoder()
        guard let decoded = try? decoder.decode([Bookmark].self, from: data) else {
            return []
        }
        return decoded
    }

    public func save(_ bookmarks: [Bookmark]) throws {
        let directory = storageURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try encodeBookmarks(bookmarks)
        try data.write(to: storageURL, options: .atomic)
    }

    public func exportJSON(_ bookmarks: [Bookmark], to url: URL) throws {
        let data = try encodeBookmarks(bookmarks)
        try data.write(to: url, options: .atomic)
    }

    public func importJSON(from url: URL) throws -> [Bookmark] {
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode([Bookmark].self, from: data)
    }

    private func encodeBookmarks(_ bookmarks: [Bookmark]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(bookmarks)
    }
}

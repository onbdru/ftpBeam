import Foundation

public struct WebDAVConfig: Sendable, Equatable {
    public var baseURL: String
    public var username: String
    public var password: String
    public var folderName: String

    public init(baseURL: String, username: String, password: String, folderName: String) {
        self.baseURL = baseURL
        self.username = username
        self.password = password
        self.folderName = folderName
    }
}

public enum WebDAVError: LocalizedError, Sendable, Equatable {
    case invalidURL
    case authenticationFailed
    case httpError(Int, String)
    case networkError(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid WebDAV server URL."
        case .authenticationFailed:
            return "WebDAV authentication failed. Check username and password."
        case .httpError(let status, let message):
            return message.isEmpty ? "WebDAV error (HTTP \(status))." : "WebDAV HTTP \(status): \(message)"
        case .networkError(let message):
            return message
        }
    }
}

public struct WebDAVSyncService: Sendable {
    private let session: URLSession
    private static let bookmarksFileName = "bookmarks.json"

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public static func folderURL(for config: WebDAVConfig) throws -> URL {
        let trimmedBase = config.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedBase.isEmpty, var url = URL(string: trimmedBase),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            throw WebDAVError.invalidURL
        }

        let cleanFolder = config.folderName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        if !cleanFolder.isEmpty {
            for component in cleanFolder.split(separator: "/") {
                url.appendPathComponent(String(component), isDirectory: true)
            }
        }
        return url
    }

    public static func bookmarksFileURL(for config: WebDAVConfig) throws -> URL {
        try folderURL(for: config).appendingPathComponent(bookmarksFileName, isDirectory: false)
    }

    public func testConnection(config: WebDAVConfig) async throws {
        let base = try Self.folderURL(for: WebDAVConfig(
            baseURL: config.baseURL,
            username: config.username,
            password: config.password,
            folderName: ""
        ))
        var request = makeRequest(url: base, method: "PROPFIND", config: config)
        request.setValue("0", forHTTPHeaderField: "Depth")

        let (_, response) = try await perform(request)
        if response.statusCode == 401 || response.statusCode == 403 {
            throw WebDAVError.authenticationFailed
        }
        guard (200...299).contains(response.statusCode) else {
            throw WebDAVError.httpError(response.statusCode, HTTPURLResponse.localizedString(forStatusCode: response.statusCode))
        }
    }

    public func ensureFolderExists(config: WebDAVConfig) async throws {
        let folderURL = try Self.folderURL(for: config)
        var propfind = makeRequest(url: folderURL, method: "PROPFIND", config: config)
        propfind.setValue("0", forHTTPHeaderField: "Depth")

        let (_, checkResponse) = try await perform(propfind)
        if checkResponse.statusCode == 401 || checkResponse.statusCode == 403 {
            throw WebDAVError.authenticationFailed
        }
        if (200...299).contains(checkResponse.statusCode) {
            return
        }
        if checkResponse.statusCode != 404 {
            throw WebDAVError.httpError(checkResponse.statusCode, HTTPURLResponse.localizedString(forStatusCode: checkResponse.statusCode))
        }

        let mkcol = makeRequest(url: folderURL, method: "MKCOL", config: config)
        let (_, mkcolResponse) = try await perform(mkcol)
        if mkcolResponse.statusCode == 401 || mkcolResponse.statusCode == 403 {
            throw WebDAVError.authenticationFailed
        }
        // 201 Created or 405 Method Not Allowed (already created concurrently)
        guard (200...299).contains(mkcolResponse.statusCode) || mkcolResponse.statusCode == 405 else {
            throw WebDAVError.httpError(mkcolResponse.statusCode, HTTPURLResponse.localizedString(forStatusCode: mkcolResponse.statusCode))
        }
    }

    public func downloadBookmarks(config: WebDAVConfig) async throws -> [Bookmark] {
        try await ensureFolderExists(config: config)
        let fileURL = try Self.bookmarksFileURL(for: config)
        let request = makeRequest(url: fileURL, method: "GET", config: config)

        let (data, response) = try await perform(request)
        if response.statusCode == 401 || response.statusCode == 403 {
            throw WebDAVError.authenticationFailed
        }
        if response.statusCode == 404 {
            return []
        }
        guard (200...299).contains(response.statusCode) else {
            throw WebDAVError.httpError(response.statusCode, HTTPURLResponse.localizedString(forStatusCode: response.statusCode))
        }
        if data.isEmpty {
            return []
        }
        return try JSONDecoder().decode([Bookmark].self, from: data)
    }

    public func uploadBookmarks(_ bookmarks: [Bookmark], config: WebDAVConfig) async throws {
        try await ensureFolderExists(config: config)
        let fileURL = try Self.bookmarksFileURL(for: config)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let payload = try encoder.encode(bookmarks)

        var request = makeRequest(url: fileURL, method: "PUT", config: config)
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = payload

        let (_, response) = try await perform(request)
        if response.statusCode == 401 || response.statusCode == 403 {
            throw WebDAVError.authenticationFailed
        }
        guard (200...299).contains(response.statusCode) else {
            throw WebDAVError.httpError(response.statusCode, HTTPURLResponse.localizedString(forStatusCode: response.statusCode))
        }
    }

    private func makeRequest(url: URL, method: String, config: WebDAVConfig) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = method
        if !config.username.isEmpty || !config.password.isEmpty {
            let token = Data("\(config.username):\(config.password)".utf8).base64EncodedString()
            request.setValue("Basic \(token)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                throw WebDAVError.networkError("Unexpected non-HTTP response.")
            }
            return (data, httpResponse)
        } catch let error as WebDAVError {
            throw error
        } catch {
            throw WebDAVError.networkError(error.localizedDescription)
        }
    }
}

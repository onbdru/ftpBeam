import Foundation

public actor LocalFileSystemProvider: FileSystemProvider {
    private let fileManager: FileManager
    private static let chunkSize = 256 * 1024

    public init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
    }

    public var isConnected: Bool {
        true
    }

    public func connect() async throws {
        // Local file system is always available.
    }

    public func disconnect() async {
        // Nothing to disconnect.
    }

    public func listDirectory(at path: String) async throws -> [FileItem] {
        let directoryURL = URL(fileURLWithPath: RemotePathUtilities.normalize(path), isDirectory: true)
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: directoryURL.path, isDirectory: &isDir) else {
            throw FileSystemError.fileNotFound(directoryURL.path)
        }
        guard isDir.boolValue else {
            throw FileSystemError.operationUnsupported("Path is not a directory: \(directoryURL.path)")
        }

        let keys: [URLResourceKey] = [
            .nameKey,
            .isDirectoryKey,
            .isSymbolicLinkKey,
            .fileSizeKey,
            .contentModificationDateKey
        ]

        let contents: [URL]
        do {
            contents = try fileManager.contentsOfDirectory(
                at: directoryURL,
                includingPropertiesForKeys: keys,
                options: [] // Include hidden files by default
            )
        } catch {
            throw mapLocalError(error, path: directoryURL.path)
        }

        var items: [FileItem] = []
        items.reserveCapacity(contents.count)
        for itemURL in contents {
            if let item = try? buildFileItem(at: itemURL) {
                items.append(item)
            }
        }
        return items
    }

    public func stat(path: String) async throws -> FileItem {
        let url = URL(fileURLWithPath: RemotePathUtilities.normalize(path))
        guard fileManager.fileExists(atPath: url.path) || isSymlink(at: url) else {
            throw FileSystemError.fileNotFound(url.path)
        }
        return try buildFileItem(at: url)
    }

    public func createDirectory(at path: String) async throws {
        let url = URL(fileURLWithPath: RemotePathUtilities.normalize(path), isDirectory: true)
        if fileManager.fileExists(atPath: url.path) {
            throw FileSystemError.alreadyExists(url.path)
        }
        do {
            try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        } catch {
            throw mapLocalError(error, path: url.path)
        }
    }

    public func delete(path: String, isDirectory: Bool) async throws {
        let url = URL(fileURLWithPath: RemotePathUtilities.normalize(path))
        guard fileManager.fileExists(atPath: url.path) || isSymlink(at: url) else {
            throw FileSystemError.fileNotFound(url.path)
        }
        do {
            try fileManager.removeItem(at: url)
        } catch {
            throw mapLocalError(error, path: url.path)
        }
    }

    public func rename(from oldPath: String, to newPath: String) async throws {
        let oldURL = URL(fileURLWithPath: RemotePathUtilities.normalize(oldPath))
        let newURL = URL(fileURLWithPath: RemotePathUtilities.normalize(newPath))
        guard fileManager.fileExists(atPath: oldURL.path) || isSymlink(at: oldURL) else {
            throw FileSystemError.fileNotFound(oldURL.path)
        }
        if fileManager.fileExists(atPath: newURL.path) {
            throw FileSystemError.alreadyExists(newURL.path)
        }
        do {
            try fileManager.moveItem(at: oldURL, to: newURL)
        } catch {
            throw mapLocalError(error, path: oldURL.path)
        }
    }

    public func download(
        remotePath: String,
        to localURL: URL,
        progress: TransferProgressHandler?
    ) async throws {
        let sourceURL = URL(fileURLWithPath: RemotePathUtilities.normalize(remotePath))
        try await copyFile(from: sourceURL, to: localURL, progress: progress)
    }

    public func upload(
        localURL: URL,
        to remotePath: String,
        progress: TransferProgressHandler?
    ) async throws {
        let destinationURL = URL(fileURLWithPath: RemotePathUtilities.normalize(remotePath))
        try await copyFile(from: localURL, to: destinationURL, progress: progress)
    }

    public func setPermissions(_ mode: UInt16, at path: String, recursive: Bool) async throws {
        let url = URL(fileURLWithPath: RemotePathUtilities.normalize(path))
        guard fileManager.fileExists(atPath: url.path) else {
            throw FileSystemError.fileNotFound(url.path)
        }
        let posixNumber = NSNumber(value: mode & 0o7777)
        do {
            try fileManager.setAttributes([.posixPermissions: posixNumber], ofItemAtPath: url.path)
            if recursive {
                var isDir: ObjCBool = false
                if fileManager.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                    if let enumerator = fileManager.enumerator(at: url, includingPropertiesForKeys: nil) {
                        while let childURL = enumerator.nextObject() as? URL {
                            try Task.checkCancellation()
                            try fileManager.setAttributes([.posixPermissions: posixNumber], ofItemAtPath: childURL.path)
                        }
                    }
                }
            }
        } catch is CancellationError {
            throw FileSystemError.cancelled
        } catch {
            throw mapLocalError(error, path: url.path)
        }
    }

    private func copyFile(
        from sourceURL: URL,
        to destinationURL: URL,
        progress: TransferProgressHandler?
    ) async throws {
        guard fileManager.fileExists(atPath: sourceURL.path) else {
            throw FileSystemError.fileNotFound(sourceURL.path)
        }

        let parentDir = destinationURL.deletingLastPathComponent()
        if !fileManager.fileExists(atPath: parentDir.path) {
            try fileManager.createDirectory(at: parentDir, withIntermediateDirectories: true)
        }

        let attributes = try fileManager.attributesOfItem(atPath: sourceURL.path)
        let totalBytes = (attributes[.size] as? NSNumber)?.int64Value

        let inputHandle = try FileHandle(forReadingFrom: sourceURL)
        defer { try? inputHandle.close() }

        if !fileManager.fileExists(atPath: destinationURL.path) {
            fileManager.createFile(atPath: destinationURL.path, contents: nil)
        }
        let outputHandle = try FileHandle(forWritingTo: destinationURL)
        var didComplete = false
        defer {
            try? outputHandle.close()
            if !didComplete {
                try? fileManager.removeItem(at: destinationURL)
            }
        }
        try outputHandle.truncate(atOffset: 0)

        var transferred: Int64 = 0
        progress?(0, totalBytes)

        while true {
            if Task.isCancelled {
                throw FileSystemError.cancelled
            }
            let chunk = try inputHandle.read(upToCount: Self.chunkSize) ?? Data()
            if chunk.isEmpty {
                break
            }
            try outputHandle.write(contentsOf: chunk)
            transferred += Int64(chunk.count)
            progress?(transferred, totalBytes)
        }

        didComplete = true
    }

    private func isSymlink(at url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) ?? false
    }

    private func buildFileItem(at url: URL) throws -> FileItem {
        let attributes: [FileAttributeKey: Any]
        do {
            attributes = try fileManager.attributesOfItem(atPath: url.path)
        } catch {
            throw mapLocalError(error, path: url.path)
        }

        let fileType = attributes[.type] as? FileAttributeType
        let isSymlink = fileType == .typeSymbolicLink
        var isDirectory = fileType == .typeDirectory

        if isSymlink {
            var resolvedIsDir: ObjCBool = false
            if fileManager.fileExists(atPath: url.path, isDirectory: &resolvedIsDir) {
                isDirectory = resolvedIsDir.boolValue
            }
        }

        let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
        let modifiedDate = attributes[.modificationDate] as? Date
        let posix = (attributes[.posixPermissions] as? NSNumber)?.uint16Value
        let owner = attributes[.ownerAccountName] as? String
        let group = attributes[.groupOwnerAccountName] as? String

        return FileItem(
            name: url.lastPathComponent,
            path: url.path,
            isDirectory: isDirectory,
            isSymlink: isSymlink,
            size: isDirectory ? 0 : size,
            modifiedDate: modifiedDate,
            permissions: posix,
            owner: owner,
            group: group
        )
    }

    private func mapLocalError(_ error: Error, path: String) -> FileSystemError {
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain {
            switch nsError.code {
            case NSFileReadNoSuchFileError, NSFileNoSuchFileError:
                return .fileNotFound(path)
            case NSFileReadNoPermissionError, NSFileWriteNoPermissionError:
                return .permissionDenied(path)
            case NSFileWriteFileExistsError:
                return .alreadyExists(path)
            default:
                break
            }
        }
        return .unknown(error.localizedDescription)
    }
}

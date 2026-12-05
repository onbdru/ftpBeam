import Foundation

public typealias TransferProgressHandler = @Sendable (_ transferredBytes: Int64, _ totalBytes: Int64?) -> Void

public protocol FileSystemProvider: Sendable {
    var isConnected: Bool { get async }

    func connect() async throws
    func disconnect() async
    func listDirectory(at path: String) async throws -> [FileItem]
    func stat(path: String) async throws -> FileItem
    func createDirectory(at path: String) async throws
    func delete(path: String, isDirectory: Bool) async throws
    func rename(from oldPath: String, to newPath: String) async throws
    func download(remotePath: String, to localURL: URL, progress: TransferProgressHandler?) async throws
    func upload(localURL: URL, to remotePath: String, progress: TransferProgressHandler?) async throws
    func setPermissions(_ mode: UInt16, at path: String, recursive: Bool) async throws
}

public protocol RemoteCommandExecutable: FileSystemProvider {
    func executeCommand(_ command: String) async throws -> String
}

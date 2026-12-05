import Foundation

public struct Bookmark: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var protocolType: ProtocolType
    public var host: String
    public var port: Int
    public var username: String
    public var authMethod: AuthMethod
    public var sshKeyPath: String?
    public var remotePath: String
    public var localPath: String

    public init(
        id: UUID = UUID(),
        name: String,
        protocolType: ProtocolType,
        host: String,
        port: Int? = nil,
        username: String,
        authMethod: AuthMethod = .password,
        sshKeyPath: String? = nil,
        remotePath: String = "/",
        localPath: String = FileManager.default.homeDirectoryForCurrentUser.path
    ) {
        self.id = id
        self.name = name
        self.protocolType = protocolType
        self.host = host
        self.port = port ?? protocolType.defaultPort
        self.username = username
        self.authMethod = authMethod
        self.sshKeyPath = sshKeyPath
        self.remotePath = remotePath
        self.localPath = localPath
    }
}

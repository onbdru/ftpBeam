import Foundation

public struct FileItem: Identifiable, Hashable, Codable, Sendable {
    public var id: String { path }
    public let name: String
    public let path: String
    public let isDirectory: Bool
    public let isSymlink: Bool
    public let size: Int64
    public let modifiedDate: Date?
    public let permissions: UInt16?
    public let owner: String?
    public let group: String?

    public init(
        name: String,
        path: String,
        isDirectory: Bool,
        isSymlink: Bool = false,
        size: Int64 = 0,
        modifiedDate: Date? = nil,
        permissions: UInt16? = nil,
        owner: String? = nil,
        group: String? = nil
    ) {
        self.name = name
        self.path = path
        self.isDirectory = isDirectory
        self.isSymlink = isSymlink
        self.size = size
        self.modifiedDate = modifiedDate
        self.permissions = permissions
        self.owner = owner
        self.group = group
    }

    public var isHidden: Bool {
        name.hasPrefix(".")
    }

    public var permissionsOctalString: String? {
        guard let permissions else { return nil }
        return String(format: "%03o", permissions & 0o7777)
    }

    public var permissionsSymbolicString: String? {
        guard let permissions else { return nil }
        let perms = permissions & 0o777
        let masks: [(UInt16, Character)] = [
            (0o400, "r"), (0o200, "w"), (0o100, "x"),
            (0o040, "r"), (0o020, "w"), (0o010, "x"),
            (0o004, "r"), (0o002, "w"), (0o001, "x")
        ]
        var chars = masks.map { (perms & $0.0) != 0 ? $0.1 : "-" }
        if (permissions & 0o4000) != 0 {
            chars[2] = chars[2] == "x" ? "s" : "S"
        }
        if (permissions & 0o2000) != 0 {
            chars[5] = chars[5] == "x" ? "s" : "S"
        }
        if (permissions & 0o1000) != 0 {
            chars[8] = chars[8] == "x" ? "t" : "T"
        }
        return String(chars)
    }
}

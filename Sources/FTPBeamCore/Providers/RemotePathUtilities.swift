import Foundation

public enum RemotePathUtilities {
    public static func normalize(_ path: String) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "/" }

        let isAbsolute = trimmed.hasPrefix("/")
        var components: [String] = []
        for part in trimmed.split(separator: "/", omittingEmptySubsequences: true) {
            if part == "." {
                continue
            } else if part == ".." {
                if !components.isEmpty {
                    components.removeLast()
                }
            } else {
                components.append(String(part))
            }
        }

        if isAbsolute {
            return "/" + components.joined(separator: "/")
        } else {
            return components.isEmpty ? "." : components.joined(separator: "/")
        }
    }

    public static func joining(_ base: String, _ name: String) -> String {
        let cleanBase = normalize(base)
        let cleanName = name.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !cleanName.isEmpty else { return cleanBase }
        if cleanBase == "/" {
            return "/" + cleanName
        }
        return cleanBase + "/" + cleanName
    }

    public static func parent(of path: String) -> String {
        let clean = normalize(path)
        if clean == "/" { return "/" }
        guard let lastSlash = clean.lastIndex(of: "/") else {
            return "."
        }
        if lastSlash == clean.startIndex {
            return "/"
        }
        return String(clean[..<lastSlash])
    }

    public static func lastComponent(of path: String) -> String {
        let clean = normalize(path)
        if clean == "/" { return "/" }
        guard let lastSlash = clean.lastIndex(of: "/") else {
            return clean
        }
        return String(clean[clean.index(after: lastSlash)...])
    }
}

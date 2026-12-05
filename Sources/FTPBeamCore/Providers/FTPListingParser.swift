import Foundation

public enum FTPListingParser {
    private static let mlsdFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMddHHmmss"
        return formatter
    }()

    private static let mlsdMillisFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMddHHmmss.SSS"
        return formatter
    }()

    private static let monthNames: [String: Int] = [
        "jan": 1, "feb": 2, "mar": 3, "apr": 4, "may": 5, "jun": 6,
        "jul": 7, "aug": 8, "sep": 9, "oct": 10, "nov": 11, "dec": 12
    ]

    public static func parseMLSD(_ raw: String, directoryPath: String) -> [FileItem] {
        let normalizedDir = RemotePathUtilities.normalize(directoryPath)
        var items: [FileItem] = []

        for rawLine in raw.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            guard !line.isEmpty else { continue }
            guard let spaceIndex = line.firstIndex(of: " ") else { continue }

            let factsPart = String(line[..<spaceIndex])
            let name = String(line[line.index(after: spaceIndex)...])
            guard !name.isEmpty, name != ".", name != ".." else { continue }

            var facts: [String: String] = [:]
            for fact in factsPart.split(separator: ";", omittingEmptySubsequences: true) {
                let kv = fact.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                if kv.count == 2 {
                    facts[kv[0].lowercased()] = String(kv[1])
                }
            }

            let typeFact = facts["type"]?.lowercased() ?? ""
            if typeFact == "cdir" || typeFact == "pdir" {
                continue
            }

            let isSymlink = typeFact.hasPrefix("os.unix=symlink") || typeFact == "symlink"
            let isDirectory = typeFact == "dir" || typeFact == "cdir" || typeFact == "pdir"
            let size = Int64(facts["size"] ?? "") ?? 0
            let modifiedDate = parseMLSDDate(facts["modify"])
            let permissions = parseOctalMode(facts["unix.mode"])
            let owner = facts["unix.ownername"] ?? facts["unix.owner"]
            let group = facts["unix.groupname"] ?? facts["unix.group"]

            let fullPath = RemotePathUtilities.joining(normalizedDir, name)
            items.append(
                FileItem(
                    name: name,
                    path: fullPath,
                    isDirectory: isDirectory,
                    isSymlink: isSymlink,
                    size: isDirectory ? 0 : size,
                    modifiedDate: modifiedDate,
                    permissions: permissions,
                    owner: owner,
                    group: group
                )
            )
        }

        return items
    }

    public static func parseUnixList(
        _ raw: String,
        directoryPath: String,
        referenceDate: Date = Date()
    ) -> [FileItem] {
        let normalizedDir = RemotePathUtilities.normalize(directoryPath)
        var items: [FileItem] = []

        for rawLine in raw.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            if line.isEmpty || line.lowercased().hasPrefix("total ") {
                continue
            }

            guard let item = parseUnixListLine(line, directoryPath: normalizedDir, referenceDate: referenceDate) else {
                continue
            }
            items.append(item)
        }

        return items
    }

    private static func parseUnixListLine(
        _ line: String,
        directoryPath: String,
        referenceDate: Date
    ) -> FileItem? {
        // Typical UNIX LIST format:
        // drwxr-xr-x   2 user   group      4096 Jan  5 12:34 folder name
        // lrwxrwxrwx   1 user   group        11 Jan  5  2024 link -> target
        var index = line.startIndex
        var tokens: [(value: String, start: String.Index, end: String.Index)] = []

        while index < line.endIndex && tokens.count < 8 {
            while index < line.endIndex && line[index].isWhitespace {
                index = line.index(after: index)
            }
            guard index < line.endIndex else { break }
            let tokenStart = index
            while index < line.endIndex && !line[index].isWhitespace {
                index = line.index(after: index)
            }
            tokens.append((String(line[tokenStart..<index]), tokenStart, index))
        }

        guard tokens.count == 8 else { return nil }

        let modeString = tokens[0].value
        guard modeString.count >= 10 else { return nil }

        let typeChar = modeString.first
        let isDirectory = typeChar == "d"
        let isSymlink = typeChar == "l"
        let permissions = parseSymbolicMode(String(modeString.dropFirst().prefix(9)))

        let owner = tokens[2].value
        let group = tokens[3].value
        let size = Int64(tokens[4].value) ?? 0
        let monthStr = tokens[5].value
        let dayStr = tokens[6].value
        let timeOrYearStr = tokens[7].value

        // Everything after token 7 (preserving spaces in filename)
        var nameStart = tokens[7].end
        if nameStart < line.endIndex && line[nameStart].isWhitespace {
            nameStart = line.index(after: nameStart)
        }
        guard nameStart < line.endIndex else { return nil }
        var name = String(line[nameStart...])

        if isSymlink, let arrowRange = name.range(of: " -> ") {
            name = String(name[..<arrowRange.lowerBound])
        }

        guard !name.isEmpty, name != ".", name != ".." else { return nil }

        let modifiedDate = parseUnixDate(
            month: monthStr,
            day: dayStr,
            timeOrYear: timeOrYearStr,
            referenceDate: referenceDate
        )

        let fullPath = RemotePathUtilities.joining(directoryPath, name)
        return FileItem(
            name: name,
            path: fullPath,
            isDirectory: isDirectory,
            isSymlink: isSymlink,
            size: isDirectory ? 0 : size,
            modifiedDate: modifiedDate,
            permissions: permissions,
            owner: owner,
            group: group
        )
    }

    private static func parseMLSDDate(_ value: String?) -> Date? {
        guard let value, !value.isEmpty else { return nil }
        if value.contains(".") {
            return mlsdMillisFormatter.date(from: value)
        }
        return mlsdFormatter.date(from: value)
    }

    private static func parseUnixDate(
        month: String,
        day: String,
        timeOrYear: String,
        referenceDate: Date
    ) -> Date? {
        guard let monthInt = monthNames[month.lowercased()],
              let dayInt = Int(day) else {
            return nil
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let currentYear = calendar.component(.year, from: referenceDate)

        var components = DateComponents()
        components.month = monthInt
        components.day = dayInt

        if timeOrYear.contains(":") {
            let parts = timeOrYear.split(separator: ":")
            guard parts.count == 2,
                  let hour = Int(parts[0]),
                  let minute = Int(parts[1]) else {
                return nil
            }
            components.year = currentYear
            components.hour = hour
            components.minute = minute
            components.second = 0

            if let candidate = calendar.date(from: components),
               candidate.timeIntervalSince(referenceDate) > 86_400 * 180 {
                components.year = currentYear - 1
            }
        } else if let year = Int(timeOrYear) {
            components.year = year
            components.hour = 0
            components.minute = 0
            components.second = 0
        } else {
            return nil
        }

        return calendar.date(from: components)
    }

    private static func parseOctalMode(_ value: String?) -> UInt16? {
        guard let value, !value.isEmpty else { return nil }
        return UInt16(value, radix: 8)
    }

    private static func parseSymbolicMode(_ chars: String) -> UInt16? {
        guard chars.count == 9 else { return nil }
        let array = Array(chars)
        var mode: UInt16 = 0
        if array[0] == "r" { mode |= 0o400 }
        if array[1] == "w" { mode |= 0o200 }
        if array[2] == "x" || array[2] == "s" { mode |= 0o100 }
        if array[2] == "s" || array[2] == "S" { mode |= 0o4000 }
        if array[3] == "r" { mode |= 0o040 }
        if array[4] == "w" { mode |= 0o020 }
        if array[5] == "x" || array[5] == "s" { mode |= 0o010 }
        if array[5] == "s" || array[5] == "S" { mode |= 0o2000 }
        if array[6] == "r" { mode |= 0o004 }
        if array[7] == "w" { mode |= 0o002 }
        if array[8] == "x" || array[8] == "t" { mode |= 0o001 }
        if array[8] == "t" || array[8] == "T" { mode |= 0o1000 }
        return mode
    }
}

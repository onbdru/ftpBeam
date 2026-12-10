import Foundation

public enum ArchiveError: LocalizedError, Sendable {
    case emptySelection
    case unsupportedArchive(String)
    case commandFailed(String)

    public var errorDescription: String? {
        switch self {
        case .emptySelection:
            return "No items selected to compress."
        case .unsupportedArchive(let name):
            return "Unsupported archive format: \(name)"
        case .commandFailed(let output):
            return output.isEmpty ? "Archive operation failed." : output
        }
    }
}

public enum ArchiveService {
    public static func isSupportedArchive(_ fileName: String) -> Bool {
        let lower = fileName.lowercased()
        return lower.hasSuffix(".zip")
            || lower.hasSuffix(".tar.gz")
            || lower.hasSuffix(".tgz")
            || lower.hasSuffix(".tar")
    }

    public static func defaultArchiveName(for items: [FileItem]) -> String {
        if items.count == 1, let first = items.first {
            return "\(first.name).zip"
        }
        return "Archive.zip"
    }

    public static func compressLocal(
        items: [FileItem],
        in directory: String,
        archiveName: String
    ) async throws -> String {
        guard !items.isEmpty else {
            throw ArchiveError.emptySelection
        }
        let cleanArchiveName = archiveName.hasSuffix(".zip") ? archiveName : "\(archiveName).zip"
        let args = ["-r", "-q", cleanArchiveName] + items.map(\.name)
        try await runProcess(
            executableURL: URL(fileURLWithPath: "/usr/bin/zip"),
            arguments: args,
            workingDirectory: URL(fileURLWithPath: directory, isDirectory: true)
        )
        return RemotePathUtilities.joining(directory, cleanArchiveName)
    }

    public static func extractLocal(archive: FileItem, in directory: String) async throws {
        let lower = archive.name.lowercased()
        let workDir = URL(fileURLWithPath: directory, isDirectory: true)

        if lower.hasSuffix(".zip") {
            try await runProcess(
                executableURL: URL(fileURLWithPath: "/usr/bin/unzip"),
                arguments: ["-o", "-q", archive.name],
                workingDirectory: workDir
            )
        } else if lower.hasSuffix(".tar.gz") || lower.hasSuffix(".tgz") {
            try await runProcess(
                executableURL: URL(fileURLWithPath: "/usr/bin/tar"),
                arguments: ["-xzf", archive.name],
                workingDirectory: workDir
            )
        } else if lower.hasSuffix(".tar") {
            try await runProcess(
                executableURL: URL(fileURLWithPath: "/usr/bin/tar"),
                arguments: ["-xf", archive.name],
                workingDirectory: workDir
            )
        } else {
            throw ArchiveError.unsupportedArchive(archive.name)
        }
    }

    public static func compressRemote(
        items: [FileItem],
        in directory: String,
        archiveName: String,
        using provider: any RemoteCommandExecutable
    ) async throws -> String {
        guard !items.isEmpty else {
            throw ArchiveError.emptySelection
        }
        let targetDirectory = commonDirectory(for: items, fallback: directory)
        let cleanArchiveName = archiveName.hasSuffix(".zip") ? archiveName : "\(archiveName).zip"
        let relativeTargets = items.map { relativePath(of: $0, from: targetDirectory) }
        let quotedNames = relativeTargets.map { shellQuoted($0) }.joined(separator: " ")
        let quotedDir = shellQuoted(targetDirectory)
        let quotedArchive = shellQuoted(cleanArchiveName)

        let command = """
        cd \(quotedDir) && \
        if command -v zip >/dev/null 2>&1; then \
            zip -r -q \(quotedArchive) \(quotedNames); \
        elif command -v python3 >/dev/null 2>&1; then \
            python3 -m zipfile -c \(quotedArchive) \(quotedNames); \
        else \
            echo 'Neither zip nor python3 is installed on this server.' >&2; exit 127; \
        fi
        """
        _ = try await provider.executeCommand(command)
        return RemotePathUtilities.joining(targetDirectory, cleanArchiveName)
    }

    public static func extractRemote(
        archive: FileItem,
        in directory: String,
        using provider: any RemoteCommandExecutable
    ) async throws {
        let lower = archive.name.lowercased()
        let targetDirectory = commonDirectory(for: [archive], fallback: directory)
        let quotedDir = shellQuoted(targetDirectory)
        let quotedName = shellQuoted(relativePath(of: archive, from: targetDirectory))

        let command: String
        if lower.hasSuffix(".zip") {
            command = """
            cd \(quotedDir) && \
            if command -v unzip >/dev/null 2>&1; then \
                unzip -o -q \(quotedName); \
            elif command -v python3 >/dev/null 2>&1; then \
                python3 -m zipfile -e \(quotedName) .; \
            else \
                echo 'Neither unzip nor python3 is installed on this server.' >&2; exit 127; \
            fi
            """
        } else if lower.hasSuffix(".tar.gz") || lower.hasSuffix(".tgz") {
            command = "cd \(quotedDir) && tar -xzf \(quotedName)"
        } else if lower.hasSuffix(".tar") {
            command = "cd \(quotedDir) && tar -xf \(quotedName)"
        } else {
            throw ArchiveError.unsupportedArchive(archive.name)
        }

        _ = try await provider.executeCommand(command)
    }

    private static func commonDirectory(for items: [FileItem], fallback: String) -> String {
        let parents = Set(items.map { RemotePathUtilities.parent(of: $0.path) })
        if parents.count == 1, let singleParent = parents.first, !singleParent.isEmpty {
            return singleParent
        }
        return fallback.isEmpty ? "/" : fallback
    }

    private static func relativePath(of item: FileItem, from baseDirectory: String) -> String {
        let normalizedBase = RemotePathUtilities.normalize(baseDirectory)
        let normalizedItem = RemotePathUtilities.normalize(item.path)
        let prefix = normalizedBase == "/" ? "/" : normalizedBase + "/"
        if normalizedItem.hasPrefix(prefix) {
            let rel = String(normalizedItem.dropFirst(prefix.count))
            if !rel.isEmpty {
                return rel
            }
        }
        return item.name
    }

    private static func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func runProcess(
        executableURL: URL,
        arguments: [String],
        workingDirectory: URL
    ) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let process = Process()
            process.executableURL = executableURL
            process.arguments = arguments
            process.currentDirectoryURL = workingDirectory

            let stderrPipe = Pipe()
            process.standardError = stderrPipe
            process.standardOutput = Pipe()

            process.terminationHandler = { proc in
                if proc.terminationStatus == 0 {
                    continuation.resume()
                } else {
                    let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                    let message = String(data: errData, encoding: .utf8)?
                        .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    continuation.resume(throwing: ArchiveError.commandFailed(message))
                }
            }

            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
}

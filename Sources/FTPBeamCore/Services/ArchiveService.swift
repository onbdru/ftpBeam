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
        let cleanArchiveName = archiveName.hasSuffix(".zip") ? archiveName : "\(archiveName).zip"
        let quotedNames = items.map { shellQuoted($0.name) }.joined(separator: " ")
        let command = "cd \(shellQuoted(directory)) && zip -r -q \(shellQuoted(cleanArchiveName)) \(quotedNames)"
        _ = try await provider.executeCommand(command)
        return RemotePathUtilities.joining(directory, cleanArchiveName)
    }

    public static func extractRemote(
        archive: FileItem,
        in directory: String,
        using provider: any RemoteCommandExecutable
    ) async throws {
        let lower = archive.name.lowercased()
        let quotedDir = shellQuoted(directory)
        let quotedName = shellQuoted(archive.name)

        let command: String
        if lower.hasSuffix(".zip") {
            command = "cd \(quotedDir) && unzip -o -q \(quotedName)"
        } else if lower.hasSuffix(".tar.gz") || lower.hasSuffix(".tgz") {
            command = "cd \(quotedDir) && tar -xzf \(quotedName)"
        } else if lower.hasSuffix(".tar") {
            command = "cd \(quotedDir) && tar -xf \(quotedName)"
        } else {
            throw ArchiveError.unsupportedArchive(archive.name)
        }

        _ = try await provider.executeCommand(command)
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

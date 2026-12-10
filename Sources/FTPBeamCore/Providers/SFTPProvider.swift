import Citadel
import Crypto
import Foundation
import NIOCore
import NIOSSH

public actor SFTPProvider: RemoteCommandExecutable {
    private let bookmark: Bookmark
    private let credentials: ConnectionCredentials
    private let hostTrustStore: HostTrustStore
    private let verificationHandler: HostVerificationHandler

    private var sshClient: SSHClient?
    private var sftpClient: SFTPClient?

    public init(
        bookmark: Bookmark,
        credentials: ConnectionCredentials,
        hostTrustStore: HostTrustStore = HostTrustStore(),
        verificationHandler: @escaping HostVerificationHandler = { _ in .reject }
    ) {
        self.bookmark = bookmark
        self.credentials = credentials
        self.hostTrustStore = hostTrustStore
        self.verificationHandler = verificationHandler
    }

    public var isConnected: Bool {
        sshClient?.isConnected == true && sftpClient?.isActive == true
    }

    public func connect() async throws {
        if isConnected { return }

        let authMethod = try buildAuthenticationMethod()
        let validator = TOFUHostKeyValidator(
            host: bookmark.host,
            port: bookmark.port,
            hostTrustStore: hostTrustStore,
            verificationHandler: verificationHandler
        )

        let maxAttempts = 2
        var lastError: Error?
        for attempt in 1...maxAttempts {
            try Task.checkCancellation()
            do {
                try await performSingleConnect(authMethod: authMethod, validator: validator)
                return
            } catch {
                lastError = error
                await disconnect()
                guard attempt < maxAttempts, isTransientConnectError(error) else {
                    throw mapError(error, path: bookmark.host)
                }
                try? await Task.sleep(nanoseconds: 400_000_000)
            }
        }

        if let lastError {
            throw mapError(lastError, path: bookmark.host)
        }
    }

    private func performSingleConnect(
        authMethod: SSHAuthenticationMethod,
        validator: TOFUHostKeyValidator
    ) async throws {
        let client = try await SSHClient.connect(
            host: bookmark.host,
            port: bookmark.port,
            authenticationMethod: authMethod,
            hostKeyValidator: .custom(validator),
            reconnect: .never,
            algorithms: .all
        )
        do {
            let sftp = try await client.openSFTP()
            self.sshClient = client
            self.sftpClient = sftp
        } catch {
            try? await client.close()
            throw error
        }
    }

    private func isTransientConnectError(_ error: Error) -> Bool {
        if error is CancellationError
            || error is InvalidHostKey
            || error is AuthenticationFailed {
            return false
        }
        if let fsError = error as? FileSystemError {
            switch fsError {
            case .hostVerificationRejected, .authenticationFailed, .cancelled:
                return false
            default:
                break
            }
        }
        if let clientError = error as? SSHClientError, case .allAuthenticationOptionsFailed = clientError {
            return false
        }
        if let channelError = error as? ChannelError {
            switch channelError {
            case .eof, .ioOnClosedChannel:
                return true
            default:
                break
            }
        }
        let typeName = String(describing: type(of: error))
        let nsDomain = (error as NSError).domain
        let details = "\(typeName) \(nsDomain) \(String(describing: error)) \(String(reflecting: error))"
        return typeName.contains("NIOConnectionError")
            || nsDomain.contains("NIOConnectionError")
            || details.contains("Disconnected")
            || details.contains("connectTimeout")
            || details.contains("connection reset")
    }

    public func disconnect() async {
        if let sftpClient {
            try? await sftpClient.close()
        }
        if let sshClient {
            try? await sshClient.close()
        }
        sftpClient = nil
        sshClient = nil
    }

    public func listDirectory(at path: String) async throws -> [FileItem] {
        let sftp = try await ensureSFTP()
        let normalized = RemotePathUtilities.normalize(path)

        do {
            let responses = try await sftp.listDirectory(atPath: normalized)
            var items: [FileItem] = []

            for response in responses {
                for component in response.components {
                    let name = component.filename
                    guard !name.isEmpty, name != ".", name != ".." else { continue }

                    let isDir = isDirectory(attributes: component.attributes, longname: component.longname)
                    let isLink = isSymlink(attributes: component.attributes, longname: component.longname)
                    let permissions = component.attributes.permissions.map { UInt16($0 & 0o7777) }
                    let size = Int64(component.attributes.size ?? 0)
                    let modifiedDate = component.attributes.accessModificationTime?.modificationTime
                    let fullPath = RemotePathUtilities.joining(normalized, name)

                    items.append(
                        FileItem(
                            name: name,
                            path: fullPath,
                            isDirectory: isDir,
                            isSymlink: isLink,
                            size: isDir ? 0 : size,
                            modifiedDate: modifiedDate,
                            permissions: permissions
                        )
                    )
                }
            }
            return items
        } catch {
            throw mapError(error, path: normalized)
        }
    }

    public func stat(path: String) async throws -> FileItem {
        let sftp = try await ensureSFTP()
        let normalized = RemotePathUtilities.normalize(path)
        do {
            let attrs = try await sftp.getAttributes(at: normalized)
            let isDir = isDirectory(attributes: attrs, longname: "")
            let isLink = isSymlink(attributes: attrs, longname: "")
            return FileItem(
                name: RemotePathUtilities.lastComponent(of: normalized),
                path: normalized,
                isDirectory: isDir,
                isSymlink: isLink,
                size: isDir ? 0 : Int64(attrs.size ?? 0),
                modifiedDate: attrs.accessModificationTime?.modificationTime,
                permissions: attrs.permissions.map { UInt16($0 & 0o7777) }
            )
        } catch {
            throw mapError(error, path: normalized)
        }
    }

    public func createDirectory(at path: String) async throws {
        let sftp = try await ensureSFTP()
        let normalized = RemotePathUtilities.normalize(path)
        do {
            try await sftp.createDirectory(atPath: normalized)
        } catch {
            throw mapError(error, path: normalized)
        }
    }

    public func delete(path: String, isDirectory: Bool) async throws {
        let sftp = try await ensureSFTP()
        let normalized = RemotePathUtilities.normalize(path)
        do {
            if isDirectory {
                let children = try await listDirectory(at: normalized)
                for child in children {
                    try Task.checkCancellation()
                    try await delete(path: child.path, isDirectory: child.isDirectory)
                }
                try await sftp.rmdir(at: normalized)
            } else {
                try await sftp.remove(at: normalized)
            }
        } catch {
            throw mapError(error, path: normalized)
        }
    }

    public func rename(from oldPath: String, to newPath: String) async throws {
        let sftp = try await ensureSFTP()
        let fromNorm = RemotePathUtilities.normalize(oldPath)
        let toNorm = RemotePathUtilities.normalize(newPath)
        do {
            try await sftp.rename(at: fromNorm, to: toNorm)
        } catch {
            throw mapError(error, path: fromNorm)
        }
    }

    public func download(
        remotePath: String,
        to localURL: URL,
        progress: TransferProgressHandler?
    ) async throws {
        let sftp = try await ensureSFTP()
        let normalized = RemotePathUtilities.normalize(remotePath)

        let parentDir = localURL.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: parentDir.path) {
            try FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)
        }

        let attrs = try await sftp.getAttributes(at: normalized)
        let totalBytes = attrs.size.map { Int64($0) }

        if !FileManager.default.fileExists(atPath: localURL.path) {
            FileManager.default.createFile(atPath: localURL.path, contents: nil)
        }
        let handle = try FileHandle(forWritingTo: localURL)
        var didComplete = false
        defer {
            try? handle.close()
            if !didComplete {
                try? FileManager.default.removeItem(at: localURL)
            }
        }
        try handle.truncate(atOffset: 0)

        let chunkSize: UInt32 = 128 * 1024
        do {
            try await sftp.withFile(filePath: normalized, flags: .read) { remoteFile in
                var offset: UInt64 = 0
                progress?(0, totalBytes)

                while true {
                    if Task.isCancelled {
                        throw FileSystemError.cancelled
                    }
                    let buffer = try await remoteFile.read(from: offset, length: chunkSize)
                    let count = buffer.readableBytes
                    if count == 0 {
                        break
                    }
                    try handle.write(contentsOf: Data(buffer.readableBytesView))
                    offset += UInt64(count)
                    progress?(Int64(offset), totalBytes)
                }
            }
            didComplete = true
        } catch {
            throw mapError(error, path: normalized)
        }
    }

    public func upload(
        localURL: URL,
        to remotePath: String,
        progress: TransferProgressHandler?
    ) async throws {
        let sftp = try await ensureSFTP()
        guard FileManager.default.fileExists(atPath: localURL.path) else {
            throw FileSystemError.fileNotFound(localURL.path)
        }
        let normalized = RemotePathUtilities.normalize(remotePath)

        let localAttrs = try FileManager.default.attributesOfItem(atPath: localURL.path)
        let totalBytes = (localAttrs[.size] as? NSNumber)?.int64Value ?? 0

        let handle = try FileHandle(forReadingFrom: localURL)
        defer { try? handle.close() }

        let chunkSize = 128 * 1024
        do {
            try await sftp.withFile(
                filePath: normalized,
                flags: [.write, .create, .truncate]
            ) { remoteFile in
                var offset: UInt64 = 0
                progress?(0, totalBytes)

                while true {
                    if Task.isCancelled {
                        throw FileSystemError.cancelled
                    }
                    let chunk = try handle.read(upToCount: chunkSize) ?? Data()
                    if chunk.isEmpty {
                        break
                    }
                    let buffer = ByteBuffer(data: chunk)
                    try await remoteFile.write(buffer, at: offset)
                    offset += UInt64(chunk.count)
                    progress?(Int64(offset), totalBytes)
                }
            }
        } catch {
            throw mapError(error, path: normalized)
        }
    }

    public func setPermissions(_ mode: UInt16, at path: String, recursive: Bool) async throws {
        let normalized = RemotePathUtilities.normalize(path)
        let masked = mode & 0o7777

        if recursive {
            let octal = String(format: "%o", masked)
            let command = "chmod -R \(octal) \(shellQuoted(normalized))"
            _ = try await executeCommand(command)
            return
        }

        let sftp = try await ensureSFTP()
        var attrs = SFTPFileAttributes()
        attrs.permissions = UInt32(masked)
        do {
            try await sftp.setAttributes(at: normalized, to: attrs)
        } catch {
            throw mapError(error, path: normalized)
        }
    }

    public func executeCommand(_ command: String) async throws -> String {
        if !isConnected {
            try await connect()
        }
        guard let sshClient else {
            throw FileSystemError.notConnected
        }
        do {
            let marker = "__FTPBEAM_EXIT__:"
            let wrapped = "(\(command)) 2>&1; printf '\\n\(marker)%d' $?"
            let buffer = try await sshClient.executeCommand(wrapped)
            let rawOutput = String(buffer: buffer)
            if let range = rawOutput.range(of: marker, options: .backwards) {
                let output = String(rawOutput[..<range.lowerBound])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let codeString = rawOutput[range.upperBound...]
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if let exitCode = Int(codeString), exitCode != 0 {
                    throw FileSystemError.networkError(
                        output.isEmpty ? "Remote command failed (exit code \(exitCode))." : output
                    )
                }
                return output
            }
            return rawOutput
        } catch let error as FileSystemError {
            throw error
        } catch {
            throw mapError(error, path: command)
        }
    }

    // MARK: - Helpers

    private func ensureSFTP() async throws -> SFTPClient {
        if !isConnected {
            try await connect()
        }
        guard let sftpClient else {
            throw FileSystemError.notConnected
        }
        return sftpClient
    }

    private func buildAuthenticationMethod() throws -> SSHAuthenticationMethod {
        switch bookmark.authMethod {
        case .password:
            return .passwordBased(username: bookmark.username, password: credentials.password ?? "")

        case .sshKey:
            guard let rawPath = bookmark.sshKeyPath, !rawPath.isEmpty else {
                throw FileSystemError.authenticationFailed("SSH key path is missing.")
            }
            let expandedPath = NSString(string: rawPath).expandingTildeInPath
            let keyString: String
            do {
                keyString = try String(contentsOfFile: expandedPath, encoding: .utf8)
            } catch {
                throw FileSystemError.fileNotFound(expandedPath)
            }

            let passphraseData = credentials.passphrase.flatMap { $0.isEmpty ? nil : Data($0.utf8) }

            if keyString.contains("BEGIN OPENSSH PRIVATE KEY") {
                let keyType = try SSHKeyDetection.detectPrivateKeyType(from: keyString)
                switch keyType {
                case .ed25519:
                    let key = try Curve25519.Signing.PrivateKey(sshEd25519: keyString, decryptionKey: passphraseData)
                    return .ed25519(username: bookmark.username, privateKey: key)
                case .rsa:
                    let key = try Insecure.RSA.PrivateKey(sshRsa: keyString, decryptionKey: passphraseData)
                    return .rsa(username: bookmark.username, privateKey: key)
                case .ecdsaP256, .ecdsaP384, .ecdsaP521:
                    throw FileSystemError.operationUnsupported("OpenSSH ECDSA private keys are not supported by Citadel; please convert to PKCS#8 PEM or use Ed25519/RSA.")
                default:
                    throw FileSystemError.operationUnsupported("Unsupported SSH key type: \(keyType.description)")
                }
            } else if let p256 = try? P256.Signing.PrivateKey(pemRepresentation: keyString) {
                return .p256(username: bookmark.username, privateKey: p256)
            } else if let p384 = try? P384.Signing.PrivateKey(pemRepresentation: keyString) {
                return .p384(username: bookmark.username, privateKey: p384)
            } else if let p521 = try? P521.Signing.PrivateKey(pemRepresentation: keyString) {
                return .p521(username: bookmark.username, privateKey: p521)
            } else {
                throw FileSystemError.authenticationFailed("Unsupported or invalid SSH private key format.")
            }
        }
    }

    private func isDirectory(attributes: SFTPFileAttributes, longname: String) -> Bool {
        if let permissions = attributes.permissions, (permissions & 0o170000) == 0o040000 {
            return true
        }
        return longname.first == "d"
    }

    private func isSymlink(attributes: SFTPFileAttributes, longname: String) -> Bool {
        if let permissions = attributes.permissions, (permissions & 0o170000) == 0o120000 {
            return true
        }
        return longname.first == "l"
    }

    private func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private func mapError(_ error: Error, path: String) -> FileSystemError {
        if let fsError = error as? FileSystemError {
            return fsError
        }
        if error is CancellationError {
            return .cancelled
        }
        if error is AuthenticationFailed {
            return .authenticationFailed("Authentication failed. Check username, password, or SSH key.")
        }
        if let clientError = error as? SSHClientError {
            switch clientError {
            case .allAuthenticationOptionsFailed:
                return .authenticationFailed("Authentication failed. Check username, password, or SSH key.")
            case .unsupportedPasswordAuthentication:
                return .authenticationFailed("Server does not accept password authentication.")
            case .unsupportedPrivateKeyAuthentication:
                return .authenticationFailed("Server does not accept SSH key authentication.")
            case .unsupportedHostBasedAuthentication:
                return .authenticationFailed("Server does not accept host-based authentication.")
            case .channelCreationFailed:
                return .networkError("Failed to open SSH session channel.")
            }
        }
        if error is InvalidHostKey {
            return .hostVerificationRejected
        }
        if let sshError = error as? NIOSSHError {
            return .networkError(String(describing: sshError))
        }
        let typeName = String(describing: type(of: error))
        let nsDomain = (error as NSError).domain
        let described = String(describing: error)
        let reflected = String(reflecting: error)
        let details = "\(typeName) \(nsDomain) \(described) \(reflected)"

        if details.contains("Disconnected") {
            return .networkError("Connection closed by remote host during SSH handshake (check port, firewall, VPN, or IP allowlist).")
        }
        if details.contains("connectTimeout") {
            return .networkError("Connection timed out while connecting to \(bookmark.host):\(bookmark.port).")
        }
        if typeName.contains("NIOConnectionError") || nsDomain.contains("NIOConnectionError") {
            if details.contains("No route to host")
                || details.contains("EHOSTUNREACH")
                || details.contains("Operation not permitted")
                || details.contains("EPERM") {
                return .networkError("Unable to reach \(bookmark.host):\(bookmark.port). Allow Local Network access in System Settings → Privacy & Security → Local Network and verify the server address.")
            }
            if details.contains("Connection refused") || details.contains("ECONNREFUSED") {
                return .networkError("Connection refused by \(bookmark.host):\(bookmark.port).")
            }
            if details.contains("nodename nor servname") || details.contains("EAI_NONAME") {
                return .networkError("Could not resolve host \(bookmark.host).")
            }
            return .networkError(described)
        }
        if let sftpError = error as? SFTPError {
            if case .errorStatus(let status) = sftpError {
                switch status.errorCode {
                case .noSuchFile:
                    return .fileNotFound(path)
                case .permissionDenied:
                    return .permissionDenied(path)
                case .unsupportedOperation:
                    return .operationUnsupported(status.message)
                case .noConnection, .connectionLost:
                    return .notConnected
                default:
                    return .unknown(status.message.isEmpty ? status.errorCode.debugDescription : status.message)
                }
            }
            if case .connectionClosed = sftpError {
                return .notConnected
            }
        }
        return .networkError(error.localizedDescription)
    }
}

// MARK: - TOFU SSH Host Key Validator

private final class TOFUHostKeyValidator: NIOSSHClientServerAuthenticationDelegate, @unchecked Sendable {
    private let host: String
    private let port: Int
    private let hostTrustStore: HostTrustStore
    private let verificationHandler: HostVerificationHandler

    init(
        host: String,
        port: Int,
        hostTrustStore: HostTrustStore,
        verificationHandler: @escaping HostVerificationHandler
    ) {
        self.host = host
        self.port = port
        self.hostTrustStore = hostTrustStore
        self.verificationHandler = verificationHandler
    }

    func validateHostKey(
        hostKey: NIOSSHPublicKey,
        validationCompletePromise: EventLoopPromise<Void>
    ) {
        var buffer = ByteBufferAllocator().buffer(capacity: 256)
        hostKey.write(to: &buffer)
        let rawBytes = Data(buffer.readableBytesView)
        let algorithm = Self.extractKeyAlgorithm(from: buffer)

        let digest = SHA256.hash(data: rawBytes)
        let base64 = Data(digest).base64EncodedString().replacingOccurrences(of: "=", with: "")
        let fingerprint = "SHA256:\(base64)"

        Task {
            let status = await hostTrustStore.status(
                forHost: host,
                port: port,
                kind: .sshHostKey,
                fingerprint: fingerprint
            )

            switch status {
            case .trusted:
                validationCompletePromise.succeed(())

            case .unknown, .mismatch:
                let previous: String? = if case .mismatch(let prev) = status { prev } else { nil }
                let challenge = HostVerificationChallenge(
                    kind: .sshHostKey,
                    host: host,
                    port: port,
                    fingerprint: fingerprint,
                    algorithm: algorithm,
                    subjectSummary: nil,
                    isMismatch: previous != nil,
                    previousFingerprint: previous
                )
                let decision = await verificationHandler(challenge)
                switch decision {
                case .trustAndSave:
                    do {
                        try await hostTrustStore.trust(
                            host: host,
                            port: port,
                            kind: .sshHostKey,
                            fingerprint: fingerprint
                        )
                        validationCompletePromise.succeed(())
                    } catch {
                        validationCompletePromise.fail(error)
                    }
                case .trustOnce:
                    validationCompletePromise.succeed(())
                case .reject:
                    validationCompletePromise.fail(FileSystemError.hostVerificationRejected)
                }
            }
        }
    }

    private static func extractKeyAlgorithm(from buffer: ByteBuffer) -> String? {
        var copy = buffer
        guard let length = copy.readInteger(as: UInt32.self),
              let algorithm = copy.readString(length: Int(length)) else {
            return nil
        }
        return algorithm
    }
}

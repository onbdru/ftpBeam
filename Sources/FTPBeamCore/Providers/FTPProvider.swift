import CLibCurl
import CryptoKit
import Foundation

public actor FTPProvider: FileSystemProvider {
    private let bookmark: Bookmark
    private let credentials: ConnectionCredentials
    private let hostTrustStore: HostTrustStore
    private let verificationHandler: HostVerificationHandler

    private var connected = false
    private var sessionTrustedFingerprint: String?
    private var supportsMLSD: Bool?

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
        ftpbeam_curl_global_init()
    }

    public var isConnected: Bool {
        connected
    }

    public func connect() async throws {
        _ = try await performWithTLSTrust { [self] allowSelfSigned in
            try performListCommand(at: bookmark.remotePath.isEmpty ? "/" : bookmark.remotePath, customRequest: "NLST", allowSelfSigned: allowSelfSigned)
        }
        connected = true
    }

    public func disconnect() async {
        connected = false
        sessionTrustedFingerprint = nil
    }

    public func listDirectory(at path: String) async throws -> [FileItem] {
        let normalized = RemotePathUtilities.normalize(path)

        if supportsMLSD != false {
            do {
                let rawMLSD = try await performWithTLSTrust { [self] allowSelfSigned in
                    try performListCommand(at: normalized, customRequest: "MLSD", allowSelfSigned: allowSelfSigned)
                }
                supportsMLSD = true
                connected = true
                return FTPListingParser.parseMLSD(rawMLSD, directoryPath: normalized)
            } catch let error as FileSystemError {
                if case .authenticationFailed = error { throw error }
                if case .hostVerificationRejected = error { throw error }
                if case .cancelled = error { throw error }
                supportsMLSD = false
            }
        }

        let rawList = try await performWithTLSTrust { [self] allowSelfSigned in
            try performListCommand(at: normalized, customRequest: "LIST", allowSelfSigned: allowSelfSigned)
        }
        connected = true
        return FTPListingParser.parseUnixList(rawList, directoryPath: normalized)
    }

    public func stat(path: String) async throws -> FileItem {
        let normalized = RemotePathUtilities.normalize(path)
        if normalized == "/" {
            return FileItem(name: "/", path: "/", isDirectory: true)
        }
        let parent = RemotePathUtilities.parent(of: normalized)
        let name = RemotePathUtilities.lastComponent(of: normalized)
        let items = try await listDirectory(at: parent)
        if let match = items.first(where: { $0.name == name }) {
            return match
        }
        throw FileSystemError.fileNotFound(normalized)
    }

    public func createDirectory(at path: String) async throws {
        let normalized = RemotePathUtilities.normalize(path)
        try await performWithTLSTrust { [self] allowSelfSigned in
            try performQuoteCommands(["MKD \(normalized)"], targetPath: "/", allowSelfSigned: allowSelfSigned)
        }
    }

    public func delete(path: String, isDirectory: Bool) async throws {
        let normalized = RemotePathUtilities.normalize(path)
        if isDirectory {
            let children = try await listDirectory(at: normalized)
            for child in children {
                try Task.checkCancellation()
                try await delete(path: child.path, isDirectory: child.isDirectory)
            }
            try await performWithTLSTrust { [self] allowSelfSigned in
                try performQuoteCommands(["RMD \(normalized)"], targetPath: "/", allowSelfSigned: allowSelfSigned)
            }
        } else {
            try await performWithTLSTrust { [self] allowSelfSigned in
                try performQuoteCommands(["DELE \(normalized)"], targetPath: "/", allowSelfSigned: allowSelfSigned)
            }
        }
    }

    public func rename(from oldPath: String, to newPath: String) async throws {
        let fromNorm = RemotePathUtilities.normalize(oldPath)
        let toNorm = RemotePathUtilities.normalize(newPath)
        try await performWithTLSTrust { [self] allowSelfSigned in
            try performQuoteCommands(["RNFR \(fromNorm)", "RNTO \(toNorm)"], targetPath: "/", allowSelfSigned: allowSelfSigned)
        }
    }

    public func download(
        remotePath: String,
        to localURL: URL,
        progress: TransferProgressHandler?
    ) async throws {
        let normalized = RemotePathUtilities.normalize(remotePath)
        let parentDir = localURL.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: parentDir.path) {
            try FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)
        }

        try await performWithTLSTrust { [self] allowSelfSigned in
            try performDownload(remotePath: normalized, to: localURL, allowSelfSigned: allowSelfSigned, progress: progress)
        }
    }

    public func upload(
        localURL: URL,
        to remotePath: String,
        progress: TransferProgressHandler?
    ) async throws {
        guard FileManager.default.fileExists(atPath: localURL.path) else {
            throw FileSystemError.fileNotFound(localURL.path)
        }
        let normalized = RemotePathUtilities.normalize(remotePath)
        try await performWithTLSTrust { [self] allowSelfSigned in
            try performUpload(localURL: localURL, to: normalized, allowSelfSigned: allowSelfSigned, progress: progress)
        }
    }

    public func setPermissions(_ mode: UInt16, at path: String, recursive: Bool) async throws {
        let normalized = RemotePathUtilities.normalize(path)
        let octal = String(format: "%o", mode & 0o7777)

        try await performWithTLSTrust { [self] allowSelfSigned in
            try performQuoteCommands(["SITE CHMOD \(octal) \(normalized)"], targetPath: "/", allowSelfSigned: allowSelfSigned)
        }

        if recursive {
            let item = try? await stat(path: normalized)
            if item?.isDirectory == true {
                let children = try await listDirectory(at: normalized)
                for child in children {
                    try Task.checkCancellation()
                    try await setPermissions(mode, at: child.path, recursive: true)
                }
            }
        }
    }

    // MARK: - TLS Trust Handling (TOFU)

    private func performWithTLSTrust<T>(
        _ operation: (_ allowSelfSigned: Bool) throws -> T
    ) async throws -> T {
        let isTLS = bookmark.protocolType == .ftpsExplicit || bookmark.protocolType == .ftpsImplicit
        if !isTLS {
            return try operation(false)
        }

        if sessionTrustedFingerprint != nil {
            do {
                return try operation(true)
            } catch {
                throw error
            }
        }

        do {
            return try operation(false)
        } catch let error as TLSVerificationRequiredError {
            let certInfo = try probeTLSCertificate()
            guard let fingerprint = certInfo.fingerprint else {
                throw FileSystemError.networkError(error.message)
            }

            let status = await hostTrustStore.status(
                forHost: bookmark.host,
                port: bookmark.port,
                kind: .tlsCertificate,
                fingerprint: fingerprint
            )

            switch status {
            case .trusted:
                sessionTrustedFingerprint = fingerprint
                return try operation(true)

            case .unknown, .mismatch:
                let previous: String? = if case .mismatch(let prev) = status { prev } else { nil }
                let challenge = HostVerificationChallenge(
                    kind: .tlsCertificate,
                    host: bookmark.host,
                    port: bookmark.port,
                    fingerprint: fingerprint,
                    algorithm: "SHA-256",
                    subjectSummary: certInfo.subject,
                    isMismatch: previous != nil,
                    previousFingerprint: previous
                )
                let decision = await verificationHandler(challenge)
                switch decision {
                case .trustAndSave:
                    try await hostTrustStore.trust(
                        host: bookmark.host,
                        port: bookmark.port,
                        kind: .tlsCertificate,
                        fingerprint: fingerprint
                    )
                    sessionTrustedFingerprint = fingerprint
                    return try operation(true)
                case .trustOnce:
                    sessionTrustedFingerprint = fingerprint
                    return try operation(true)
                case .reject:
                    throw FileSystemError.hostVerificationRejected
                }
            }
        }
    }

    private func probeTLSCertificate() throws -> (fingerprint: String?, subject: String?) {
        guard let curl = curl_easy_init() else {
            throw FileSystemError.networkError("Failed to initialize libcurl handle.")
        }
        defer { curl_easy_cleanup(curl) }

        let urlString = buildFTPURL(path: "/", isDirectory: true)
        var errorBuffer = [CChar](repeating: 0, count: Int(CURL_ERROR_SIZE))
        configureCommonOptions(curl: curl, urlString: urlString, allowSelfSigned: true, errorBuffer: &errorBuffer)
        _ = ftpbeam_curl_setopt_long(curl, CURLOPT_NOBODY, 1)
        _ = ftpbeam_curl_setopt_long(curl, CURLOPT_CERTINFO, 1)

        // Even if login fails or succeeds, certinfo is populated once TLS handshake completes
        _ = curl_easy_perform(curl)

        var certInfoPtr: UnsafeMutablePointer<curl_certinfo>?
        let infoRes = ftpbeam_curl_getinfo_certinfo(curl, &certInfoPtr)
        guard infoRes == CURLE_OK, let certInfo = certInfoPtr?.pointee, certInfo.num_of_certs > 0,
              let certArray = certInfo.certinfo, let firstSlist = certArray[0] else {
            return (nil, nil)
        }

        var subject: String?
        var pemCert: String?
        var current: UnsafeMutablePointer<curl_slist>? = firstSlist
        while let node = current {
            if let cStr = node.pointee.data {
                let line = String(cString: cStr)
                if line.hasPrefix("Subject:") {
                    subject = String(line.dropFirst("Subject:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
                } else if line.hasPrefix("Cert:") {
                    pemCert = String(line.dropFirst("Cert:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            current = node.pointee.next
        }

        guard let pemCert, let derData = decodePEMCertificate(pemCert) else {
            return (nil, subject)
        }
        let digest = SHA256.hash(data: derData)
        let fingerprint = digest.map { String(format: "%02x", $0) }.joined(separator: ":")
        return (fingerprint, subject)
    }

    private func decodePEMCertificate(_ pem: String) -> Data? {
        let base64 = pem
            .components(separatedBy: .newlines)
            .filter { !$0.hasPrefix("-----") && !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .joined()
        return Data(base64Encoded: base64, options: .ignoreUnknownCharacters)
    }

    // MARK: - Low-Level libcurl Operations

    private func performListCommand(at path: String, customRequest: String, allowSelfSigned: Bool) throws -> String {
        guard let curl = curl_easy_init() else {
            throw FileSystemError.networkError("Failed to initialize libcurl handle.")
        }
        defer { curl_easy_cleanup(curl) }

        let urlString = buildFTPURL(path: path, isDirectory: true)
        var errorBuffer = [CChar](repeating: 0, count: Int(CURL_ERROR_SIZE))
        configureCommonOptions(curl: curl, urlString: urlString, allowSelfSigned: allowSelfSigned, errorBuffer: &errorBuffer)

        _ = customRequest.withCString { cReq in
            ftpbeam_curl_setopt_string(curl, CURLOPT_CUSTOMREQUEST, cReq)
        }

        let box = MemoryWriteBox()
        let boxPtr = Unmanaged.passRetained(box).toOpaque()
        defer { Unmanaged<MemoryWriteBox>.fromOpaque(boxPtr).release() }

        _ = ftpbeam_curl_setopt_ptr(curl, CURLOPT_WRITEDATA, boxPtr)
        _ = ftpbeam_curl_setopt_write_cb(curl, curlMemoryWriteCallback)

        let code = curl_easy_perform(curl)
        if code != CURLE_OK {
            throw mapCurlError(code: code, errorBuffer: errorBuffer, curl: curl, path: path)
        }

        return String(data: box.data, encoding: .utf8)
            ?? String(data: box.data, encoding: .isoLatin1)
            ?? ""
    }

    private func performQuoteCommands(_ commands: [String], targetPath: String, allowSelfSigned: Bool) throws {
        guard let curl = curl_easy_init() else {
            throw FileSystemError.networkError("Failed to initialize libcurl handle.")
        }
        defer { curl_easy_cleanup(curl) }

        let urlString = buildFTPURL(path: targetPath, isDirectory: true)
        var errorBuffer = [CChar](repeating: 0, count: Int(CURL_ERROR_SIZE))
        configureCommonOptions(curl: curl, urlString: urlString, allowSelfSigned: allowSelfSigned, errorBuffer: &errorBuffer)

        var slist: UnsafeMutablePointer<curl_slist>?
        for command in commands {
            slist = command.withCString { curl_slist_append(slist, $0) }
        }
        defer {
            if let slist {
                curl_slist_free_all(slist)
            }
        }

        _ = ftpbeam_curl_setopt_long(curl, CURLOPT_NOBODY, 1)
        _ = ftpbeam_curl_setopt_slist(curl, CURLOPT_QUOTE, slist)

        let code = curl_easy_perform(curl)
        if code != CURLE_OK {
            throw mapCurlError(code: code, errorBuffer: errorBuffer, curl: curl, path: targetPath)
        }
    }

    private func performDownload(
        remotePath: String,
        to localURL: URL,
        allowSelfSigned: Bool,
        progress: TransferProgressHandler?
    ) throws {
        guard let curl = curl_easy_init() else {
            throw FileSystemError.networkError("Failed to initialize libcurl handle.")
        }
        defer { curl_easy_cleanup(curl) }

        if !FileManager.default.fileExists(atPath: localURL.path) {
            FileManager.default.createFile(atPath: localURL.path, contents: nil)
        }
        let fileHandle = try FileHandle(forWritingTo: localURL)
        var didComplete = false
        defer {
            try? fileHandle.close()
            if !didComplete {
                try? FileManager.default.removeItem(at: localURL)
            }
        }
        try fileHandle.truncate(atOffset: 0)

        let urlString = buildFTPURL(path: remotePath, isDirectory: false)
        var errorBuffer = [CChar](repeating: 0, count: Int(CURL_ERROR_SIZE))
        configureCommonOptions(curl: curl, urlString: urlString, allowSelfSigned: allowSelfSigned, errorBuffer: &errorBuffer)

        let writeBox = FileWriteBox(handle: fileHandle)
        let writePtr = Unmanaged.passRetained(writeBox).toOpaque()
        defer { Unmanaged<FileWriteBox>.fromOpaque(writePtr).release() }

        _ = ftpbeam_curl_setopt_ptr(curl, CURLOPT_WRITEDATA, writePtr)
        _ = ftpbeam_curl_setopt_write_cb(curl, curlFileWriteCallback)

        let progressBox = ProgressBox(isUpload: false, totalSize: nil, handler: progress)
        let progressPtr = Unmanaged.passRetained(progressBox).toOpaque()
        defer { Unmanaged<ProgressBox>.fromOpaque(progressPtr).release() }

        _ = ftpbeam_curl_setopt_long(curl, CURLOPT_NOPROGRESS, 0)
        _ = ftpbeam_curl_setopt_ptr(curl, CURLOPT_XFERINFODATA, progressPtr)
        _ = ftpbeam_curl_setopt_xferinfo_cb(curl, curlProgressCallback)

        let code = curl_easy_perform(curl)
        if let writeError = writeBox.error {
            throw FileSystemError.unknown(writeError.localizedDescription)
        }
        if code != CURLE_OK {
            throw mapCurlError(code: code, errorBuffer: errorBuffer, curl: curl, path: remotePath)
        }
        didComplete = true
    }

    private func performUpload(
        localURL: URL,
        to remotePath: String,
        allowSelfSigned: Bool,
        progress: TransferProgressHandler?
    ) throws {
        guard let curl = curl_easy_init() else {
            throw FileSystemError.networkError("Failed to initialize libcurl handle.")
        }
        defer { curl_easy_cleanup(curl) }

        let attributes = try FileManager.default.attributesOfItem(atPath: localURL.path)
        let fileSize = (attributes[.size] as? NSNumber)?.int64Value ?? 0
        let fileHandle = try FileHandle(forReadingFrom: localURL)
        defer { try? fileHandle.close() }

        let urlString = buildFTPURL(path: remotePath, isDirectory: false)
        var errorBuffer = [CChar](repeating: 0, count: Int(CURL_ERROR_SIZE))
        configureCommonOptions(curl: curl, urlString: urlString, allowSelfSigned: allowSelfSigned, errorBuffer: &errorBuffer)

        _ = ftpbeam_curl_setopt_long(curl, CURLOPT_UPLOAD, 1)
        _ = ftpbeam_curl_setopt_int64(curl, CURLOPT_INFILESIZE_LARGE, curl_off_t(fileSize))
        _ = ftpbeam_curl_setopt_long(curl, CURLOPT_FTP_CREATE_MISSING_DIRS, 1)

        let readBox = FileReadBox(handle: fileHandle)
        let readPtr = Unmanaged.passRetained(readBox).toOpaque()
        defer { Unmanaged<FileReadBox>.fromOpaque(readPtr).release() }

        _ = ftpbeam_curl_setopt_ptr(curl, CURLOPT_READDATA, readPtr)
        _ = ftpbeam_curl_setopt_read_cb(curl, curlFileReadCallback)

        let progressBox = ProgressBox(isUpload: true, totalSize: fileSize, handler: progress)
        let progressPtr = Unmanaged.passRetained(progressBox).toOpaque()
        defer { Unmanaged<ProgressBox>.fromOpaque(progressPtr).release() }

        _ = ftpbeam_curl_setopt_long(curl, CURLOPT_NOPROGRESS, 0)
        _ = ftpbeam_curl_setopt_ptr(curl, CURLOPT_XFERINFODATA, progressPtr)
        _ = ftpbeam_curl_setopt_xferinfo_cb(curl, curlProgressCallback)

        let code = curl_easy_perform(curl)
        if let readError = readBox.error {
            throw FileSystemError.unknown(readError.localizedDescription)
        }
        if code != CURLE_OK {
            throw mapCurlError(code: code, errorBuffer: errorBuffer, curl: curl, path: remotePath)
        }
    }

    private func configureCommonOptions(
        curl: UnsafeMutableRawPointer,
        urlString: String,
        allowSelfSigned: Bool,
        errorBuffer: inout [CChar]
    ) {
        _ = urlString.withCString { cURL in
            ftpbeam_curl_setopt_string(curl, CURLOPT_URL, cURL)
        }
        _ = ftpbeam_curl_setopt_long(curl, CURLOPT_PORT, bookmark.port)

        if !bookmark.username.isEmpty {
            _ = bookmark.username.withCString { cUser in
                ftpbeam_curl_setopt_string(curl, CURLOPT_USERNAME, cUser)
            }
        }
        if let password = credentials.password, !password.isEmpty {
            _ = password.withCString { cPass in
                ftpbeam_curl_setopt_string(curl, CURLOPT_PASSWORD, cPass)
            }
        }

        _ = ftpbeam_curl_setopt_long(curl, CURLOPT_CONNECTTIMEOUT, 20)
        _ = ftpbeam_curl_setopt_long(curl, CURLOPT_SERVER_RESPONSE_TIMEOUT, 30)

        errorBuffer.withUnsafeMutableBufferPointer { buf in
            if let base = buf.baseAddress {
                _ = ftpbeam_curl_setopt_ptr(curl, CURLOPT_ERRORBUFFER, base)
            }
        }

        switch bookmark.protocolType {
        case .ftp:
            break
        case .ftpsExplicit:
            _ = ftpbeam_curl_setopt_long(curl, CURLOPT_USE_SSL, Int(CURLUSESSL_ALL.rawValue))
            configureSSLVerification(curl: curl, allowSelfSigned: allowSelfSigned)
        case .ftpsImplicit:
            _ = ftpbeam_curl_setopt_long(curl, CURLOPT_USE_SSL, Int(CURLUSESSL_ALL.rawValue))
            configureSSLVerification(curl: curl, allowSelfSigned: allowSelfSigned)
        case .sftp:
            break
        }
    }

    private func configureSSLVerification(curl: UnsafeMutableRawPointer, allowSelfSigned: Bool) {
        _ = ftpbeam_curl_setopt_long(curl, CURLOPT_SSL_VERIFYPEER, allowSelfSigned ? 0 : 1)
        _ = ftpbeam_curl_setopt_long(curl, CURLOPT_SSL_VERIFYHOST, allowSelfSigned ? 0 : 2)
    }

    private func buildFTPURL(path: String, isDirectory: Bool) -> String {
        let scheme = bookmark.protocolType == .ftpsImplicit ? "ftps" : "ftp"
        let normalized = RemotePathUtilities.normalize(path)
        var encodedSegments = normalized
            .split(separator: "/", omittingEmptySubsequences: true)
            .map { segment -> String in
                let str = String(segment)
                return str.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? str
            }
            .joined(separator: "/")

        if !encodedSegments.isEmpty {
            encodedSegments = "/" + encodedSegments
        } else {
            encodedSegments = "/"
        }

        if isDirectory && !encodedSegments.hasSuffix("/") {
            encodedSegments += "/"
        }

        return "\(scheme)://\(bookmark.host):\(bookmark.port)\(encodedSegments)"
    }

    private func mapCurlError(
        code: CURLcode,
        errorBuffer: [CChar],
        curl: UnsafeMutableRawPointer,
        path: String
    ) -> Error {
        let rawErr = String(cString: errorBuffer)
        let cErrStr = curl_easy_strerror(code).map { String(cString: $0) } ?? "libcurl error \(code.rawValue)"
        let message = rawErr.isEmpty ? cErrStr : rawErr

        if code == CURLE_ABORTED_BY_CALLBACK {
            return FileSystemError.cancelled
        }
        if code == CURLE_PEER_FAILED_VERIFICATION || code == CURLE_SSL_CACERT_BADFILE {
            return TLSVerificationRequiredError(message: message)
        }
        if code == CURLE_LOGIN_DENIED {
            return FileSystemError.authenticationFailed(message)
        }
        if code == CURLE_REMOTE_FILE_NOT_FOUND {
            return FileSystemError.fileNotFound(path)
        }
        if code == CURLE_REMOTE_ACCESS_DENIED {
            return FileSystemError.permissionDenied(path)
        }
        return FileSystemError.networkError(message)
    }
}

// MARK: - Private Support Types & Callbacks

private struct TLSVerificationRequiredError: Error {
    let message: String
}

private final class MemoryWriteBox {
    var data = Data()
}

private final class FileWriteBox {
    let handle: FileHandle
    var error: Error?

    init(handle: FileHandle) {
        self.handle = handle
    }
}

private final class FileReadBox {
    let handle: FileHandle
    var error: Error?

    init(handle: FileHandle) {
        self.handle = handle
    }
}

private final class ProgressBox {
    let isUpload: Bool
    let totalSize: Int64?
    let handler: TransferProgressHandler?

    init(isUpload: Bool, totalSize: Int64?, handler: TransferProgressHandler?) {
        self.isUpload = isUpload
        self.totalSize = totalSize
        self.handler = handler
    }
}

private func curlMemoryWriteCallback(
    ptr: UnsafeMutablePointer<CChar>?,
    size: Int,
    nmemb: Int,
    userdata: UnsafeMutableRawPointer?
) -> Int {
    guard let ptr, let userdata else { return 0 }
    let byteCount = size * nmemb
    let box = Unmanaged<MemoryWriteBox>.fromOpaque(userdata).takeUnretainedValue()
    box.data.append(UnsafeRawPointer(ptr).assumingMemoryBound(to: UInt8.self), count: byteCount)
    return byteCount
}

private func curlFileWriteCallback(
    ptr: UnsafeMutablePointer<CChar>?,
    size: Int,
    nmemb: Int,
    userdata: UnsafeMutableRawPointer?
) -> Int {
    guard let ptr, let userdata else { return 0 }
    let byteCount = size * nmemb
    let box = Unmanaged<FileWriteBox>.fromOpaque(userdata).takeUnretainedValue()
    let data = Data(bytesNoCopy: UnsafeMutableRawPointer(ptr), count: byteCount, deallocator: .none)
    do {
        try box.handle.write(contentsOf: data)
        return byteCount
    } catch {
        box.error = error
        return 0
    }
}

private func curlFileReadCallback(
    ptr: UnsafeMutablePointer<CChar>?,
    size: Int,
    nmemb: Int,
    userdata: UnsafeMutableRawPointer?
) -> Int {
    guard let ptr, let userdata else { return 0 }
    let maxBytes = size * nmemb
    let box = Unmanaged<FileReadBox>.fromOpaque(userdata).takeUnretainedValue()
    do {
        guard let chunk = try box.handle.read(upToCount: maxBytes), !chunk.isEmpty else {
            return 0
        }
        chunk.copyBytes(to: UnsafeMutableRawPointer(ptr).assumingMemoryBound(to: UInt8.self), count: chunk.count)
        return chunk.count
    } catch {
        box.error = error
        return Int(CURL_READFUNC_ABORT)
    }
}

private func curlProgressCallback(
    clientp: UnsafeMutableRawPointer?,
    dltotal: curl_off_t,
    dlnow: curl_off_t,
    ultotal: curl_off_t,
    ulnow: curl_off_t
) -> Int32 {
    if Task.isCancelled {
        return 1 // Aborts transfer with CURLE_ABORTED_BY_CALLBACK
    }
    guard let clientp else { return 0 }
    let box = Unmanaged<ProgressBox>.fromOpaque(clientp).takeUnretainedValue()
    if box.isUpload {
        let total = box.totalSize ?? (ultotal > 0 ? Int64(ultotal) : nil)
        box.handler?(Int64(ulnow), total)
    } else {
        let total = dltotal > 0 ? Int64(dltotal) : nil
        box.handler?(Int64(dlnow), total)
    }
    return 0
}

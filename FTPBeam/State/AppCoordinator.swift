import AppKit
import Foundation
import FTPBeamCore
import Observation
import UniformTypeIdentifiers

@MainActor
@Observable
final class AppCoordinator {
    struct PendingHostChallenge: Identifiable {
        let id = UUID()
        let challenge: HostVerificationChallenge
        let continuation: CheckedContinuation<HostVerificationDecision, Never>
    }

    struct BookmarkEditorState: Identifiable {
        let id = UUID()
        var existingBookmark: Bookmark?
        var initialPassword: String
        var initialPassphrase: String
    }

    struct NewFolderState: Identifiable {
        let id = UUID()
        let paneSide: PaneSide
    }

    struct NewFileState: Identifiable {
        let id = UUID()
        let paneSide: PaneSide
    }

    struct RenameState: Identifiable {
        let id = UUID()
        let paneSide: PaneSide
        let item: FileItem
    }

    struct DeleteConfirmationState: Identifiable {
        let id = UUID()
        let paneSide: PaneSide
        let items: [FileItem]
    }

    struct FileInfoState: Identifiable {
        let id = UUID()
        let paneSide: PaneSide
        let items: [FileItem]
        let isLocal: Bool
    }

    struct ErrorDialogState: Identifiable {
        let id = UUID()
        let title: String
        let subtitle: String?
        let message: String
    }

    struct ToastMessage: Equatable {
        let id = UUID()
        let icon: String
        let text: String
    }

    let settings: AppSettings
    let leftPane: PaneViewModel
    let rightPane: PaneViewModel
    var activePaneSide: PaneSide

    var bookmarks: [Bookmark] = []
    var pendingHostChallenge: PendingHostChallenge?
    var bookmarkEditorState: BookmarkEditorState?
    var newFolderState: NewFolderState?
    var newFileState: NewFileState?
    var renameState: RenameState?
    var deleteConfirmationState: DeleteConfirmationState?
    var fileInfoState: FileInfoState?
    var errorDialogState: ErrorDialogState?
    var globalErrorMessage: String?
    var showShortcutsSheet = false
    var showWebDAVSyncSheet = false
    var toast: ToastMessage?

    private var toastDismissTask: Task<Void, Never>?
    private var connectTasks: [PaneSide: Task<Void, Never>] = [:]

    let transferQueue: TransferQueueController
    let bookmarkStore: BookmarkStore
    let keychainStore: KeychainStoring
    let hostTrustStore: HostTrustStore
    let remoteEditWatcher = RemoteEditWatcher()
    let webDAVSyncService = WebDAVSyncService()

    init(
        settings: AppSettings? = nil,
        bookmarkStore: BookmarkStore = BookmarkStore(),
        keychainStore: KeychainStoring = KeychainStore(),
        hostTrustStore: HostTrustStore = HostTrustStore()
    ) {
        let resolvedSettings = settings ?? AppSettings()
        self.settings = resolvedSettings
        self.transferQueue = TransferQueueController(settings: resolvedSettings)
        self.bookmarkStore = bookmarkStore
        self.keychainStore = keychainStore
        self.hostTrustStore = hostTrustStore

        let homePath = FileManager.default.homeDirectoryForCurrentUser.path
        let configuredLocal = resolvedSettings.defaultLocalPath
        let initialLocalPath = FileManager.default.fileExists(atPath: configuredLocal) ? configuredLocal : homePath

        if resolvedSettings.localPaneOnLeft {
            self.leftPane = PaneViewModel(side: .left, initialMode: .local(path: initialLocalPath))
            self.rightPane = PaneViewModel(side: .right, initialMode: .bookmarks)
            self.activePaneSide = .left
        } else {
            self.leftPane = PaneViewModel(side: .left, initialMode: .bookmarks)
            self.rightPane = PaneViewModel(side: .right, initialMode: .local(path: initialLocalPath))
            self.activePaneSide = .right
        }
    }

    var activePane: PaneViewModel {
        activePaneSide == .left ? leftPane : rightPane
    }

    var isAnyConnecting: Bool {
        leftPane.isConnecting || rightPane.isConnecting
    }

    func pane(for side: PaneSide) -> PaneViewModel {
        side == .left ? leftPane : rightPane
    }

    func loadInitialData() async {
        bookmarks = await bookmarkStore.load()
        await leftPane.refresh()
        await rightPane.refresh()
    }

    // MARK: - Bookmarks Management

    func presentAddBookmark() {
        bookmarkEditorState = BookmarkEditorState(
            existingBookmark: nil,
            initialPassword: "",
            initialPassphrase: ""
        )
    }

    func presentEditBookmark(_ bookmark: Bookmark) {
        let creds = keychainStore.credentials(for: bookmark.id)
        bookmarkEditorState = BookmarkEditorState(
            existingBookmark: bookmark,
            initialPassword: creds.password ?? "",
            initialPassphrase: creds.passphrase ?? ""
        )
    }

    func saveBookmark(_ bookmark: Bookmark, password: String, passphrase: String) async {
        if let index = bookmarks.firstIndex(where: { $0.id == bookmark.id }) {
            bookmarks[index] = bookmark
        } else {
            bookmarks.append(bookmark)
        }

        do {
            try await bookmarkStore.save(bookmarks)
            let credentials = ConnectionCredentials(
                password: password.isEmpty ? nil : password,
                passphrase: passphrase.isEmpty ? nil : passphrase
            )
            try keychainStore.saveCredentials(credentials, for: bookmark.id)
        } catch {
            globalErrorMessage = error.localizedDescription
        }
    }

    func duplicateBookmark(_ bookmark: Bookmark) async {
        let copy = Bookmark(
            id: UUID(),
            name: "\(bookmark.name) Copy",
            protocolType: bookmark.protocolType,
            host: bookmark.host,
            port: bookmark.port,
            username: bookmark.username,
            authMethod: bookmark.authMethod,
            sshKeyPath: bookmark.sshKeyPath,
            remotePath: bookmark.remotePath,
            localPath: bookmark.localPath
        )
        bookmarks.append(copy)
        do {
            try await bookmarkStore.save(bookmarks)
            let creds = keychainStore.credentials(for: bookmark.id)
            try keychainStore.saveCredentials(creds, for: copy.id)
        } catch {
            globalErrorMessage = error.localizedDescription
        }
    }

    func deleteBookmark(_ bookmark: Bookmark) async {
        bookmarks.removeAll { $0.id == bookmark.id }
        do {
            try await bookmarkStore.save(bookmarks)
            try keychainStore.deleteCredentials(for: bookmark.id)
        } catch {
            globalErrorMessage = error.localizedDescription
        }
    }

    func connectBookmark(_ bookmark: Bookmark, in pane: PaneViewModel) async {
        let credentials = keychainStore.credentials(for: bookmark.id)
        await connect(bookmark: bookmark, credentials: credentials, in: pane)
    }

    func connect(bookmark: Bookmark, credentials: ConnectionCredentials, in pane: PaneViewModel) async {
        activePaneSide = pane.side
        connectTasks[pane.side]?.cancel()

        let side = pane.side
        let task = Task { [weak self] in
            guard let self else { return }
            await pane.connect(
                to: bookmark,
                credentials: credentials,
                hostTrustStore: self.hostTrustStore
            ) { [weak self] challenge in
                guard let self else { return .reject }
                return await self.requestHostVerification(challenge)
            }
        }
        connectTasks[side] = task
        await task.value
        let wasCancelled = task.isCancelled
        if connectTasks[side] == task {
            connectTasks.removeValue(forKey: side)
        }
        guard !wasCancelled else { return }

        if let error = pane.errorMessage {
            presentError(
                title: String(localized: "Connection Error"),
                subtitle: "\(bookmark.protocolType.displayName) • \(bookmark.username)@\(bookmark.host):\(bookmark.port)",
                message: error
            )
            return
        }

        await applyBookmarkLocalPath(bookmark.localPath, oppositeTo: pane.side)
    }

    func cancelConnection(in side: PaneSide) {
        connectTasks.removeValue(forKey: side)?.cancel()
        let targetPane = pane(for: side)
        Task {
            await targetPane.cancelConnecting()
        }
    }

    private func applyBookmarkLocalPath(_ rawLocalPath: String, oppositeTo remoteSide: PaneSide) async {
        let trimmed = rawLocalPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let expanded = (trimmed as NSString).expandingTildeInPath
        let opposite = oppositePane(to: remoteSide)
        guard !opposite.mode.isRemote else { return }

        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: expanded, isDirectory: &isDir)
        guard exists && isDir.boolValue else {
            showToast(
                String(localized: "Local folder not found: \(trimmed)"),
                icon: "exclamationmark.triangle.fill"
            )
            return
        }

        if opposite.mode.isLocal {
            await opposite.navigate(to: expanded)
        } else {
            await opposite.switchToLocal(path: expanded)
        }
    }

    func presentError(title: String, subtitle: String? = nil, message: String) {
        errorDialogState = ErrorDialogState(title: title, subtitle: subtitle, message: message)
    }

    func exportBookmarks() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "ftpbeam-bookmarks.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        Task {
            do {
                try await bookmarkStore.exportJSON(bookmarks, to: url)
            } catch {
                globalErrorMessage = error.localizedDescription
            }
        }
    }

    func importBookmarks() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }

        Task {
            do {
                let imported = try await bookmarkStore.importJSON(from: url)
                let existingIDs = Set(bookmarks.map(\.id))
                for item in imported where !existingIDs.contains(item.id) {
                    bookmarks.append(item)
                }
                try await bookmarkStore.save(bookmarks)
            } catch {
                globalErrorMessage = error.localizedDescription
            }
        }
    }

    // MARK: - TOFU Verification

    private func requestHostVerification(_ challenge: HostVerificationChallenge) async -> HostVerificationDecision {
        await withCheckedContinuation { continuation in
            pendingHostChallenge = PendingHostChallenge(
                challenge: challenge,
                continuation: continuation
            )
        }
    }

    func resolveHostChallenge(with decision: HostVerificationDecision) {
        guard let pending = pendingHostChallenge else { return }
        pendingHostChallenge = nil
        pending.continuation.resume(returning: decision)
    }

    // MARK: - Global & Pane Commands

    func refreshActivePane() {
        Task {
            await activePane.refresh()
        }
    }

    func toggleHiddenFiles() {
        settings.showHiddenFiles.toggle()
    }

    func triggerSearch() {
        guard !activePane.mode.isBookmarks else { return }
        activePane.isSearchVisible = true
    }

    func triggerNewFolder() {
        guard !activePane.mode.isBookmarks else { return }
        newFolderState = NewFolderState(paneSide: activePaneSide)
    }

    func triggerNewFile() {
        guard !activePane.mode.isBookmarks else { return }
        newFileState = NewFileState(paneSide: activePaneSide)
    }

    func oppositePane(to side: PaneSide) -> PaneViewModel {
        side == .left ? rightPane : leftPane
    }

    func canTransfer(from sourceSide: PaneSide) -> Bool {
        let source = pane(for: sourceSide)
        let target = oppositePane(to: sourceSide)
        return !source.mode.isBookmarks && !target.mode.isBookmarks
    }

    func transferToOppositePane(items: [FileItem], from sourceSide: PaneSide) {
        guard !items.isEmpty else { return }
        let sourcePane = pane(for: sourceSide)
        let targetPane = oppositePane(to: sourceSide)
        guard !sourcePane.mode.isBookmarks, !targetPane.mode.isBookmarks else { return }

        transferQueue.enqueue(items: items, from: sourcePane, to: targetPane) {
            await targetPane.refresh()
        }
    }

    func handleDrop(providers: [NSItemProvider], onto targetPane: PaneViewModel) -> Bool {
        guard !targetPane.mode.isBookmarks, !providers.isEmpty else { return false }

        var accepted = false
        var finderProviders: [NSItemProvider] = []

        for itemProvider in providers {
            if itemProvider.hasItemConformingToTypeIdentifier(UTType.json.identifier) {
                accepted = true
                itemProvider.loadDataRepresentation(forTypeIdentifier: UTType.json.identifier) { [weak self] data, _ in
                    guard let data,
                          let payload = try? JSONDecoder().decode(PaneDragPayload.self, from: data) else {
                        return
                    }
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        guard payload.sourceSide != targetPane.side else { return }
                        let sourcePane = self.pane(for: payload.sourceSide)
                        self.transferQueue.enqueue(items: payload.items, from: sourcePane, to: targetPane) {
                            await targetPane.refresh()
                        }
                    }
                }
            } else if itemProvider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                accepted = true
                finderProviders.append(itemProvider)
            }
        }

        if !finderProviders.isEmpty {
            Task { @MainActor [weak self] in
                guard let self else { return }
                var urls: [URL] = []
                for provider in finderProviders {
                    if let url = await Self.loadFileURL(from: provider) {
                        urls.append(url)
                    }
                }
                guard !urls.isEmpty else { return }
                self.transferQueue.enqueueFinderURLs(urls, to: targetPane) {
                    await targetPane.refresh()
                }
            }
        }

        return accepted
    }

    private static func loadFileURL(from provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                if let url = item as? URL {
                    continuation.resume(returning: url)
                } else if let nsurl = item as? NSURL, let url = nsurl as URL? {
                    continuation.resume(returning: url)
                } else if let data = item as? Data,
                          let str = String(data: data, encoding: .utf8),
                          let url = URL(string: str) {
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    func triggerRename(in pane: PaneViewModel) {
        guard let item = pane.selectedItems.first else { return }
        renameState = RenameState(paneSide: pane.side, item: item)
    }

    func triggerDelete() {
        let selected = activePane.selectedItems
        guard !activePane.mode.isBookmarks, !selected.isEmpty else { return }
        deleteConfirmationState = DeleteConfirmationState(paneSide: activePaneSide, items: selected)
    }

    func triggerGetInfo() {
        let selected = activePane.selectedItems
        guard !activePane.mode.isBookmarks, !selected.isEmpty else { return }
        fileInfoState = FileInfoState(
            paneSide: activePaneSide,
            items: selected,
            isLocal: activePane.mode.isLocal
        )
    }

    func copyActivePaths() {
        guard !activePane.mode.isBookmarks else { return }
        activePane.copySelectedPaths()
        showToast(String(localized: "Path Copied"), icon: "doc.on.clipboard")
    }

    func showToast(_ text: String, icon: String = "checkmark.circle.fill") {
        toastDismissTask?.cancel()
        let message = ToastMessage(icon: icon, text: text)
        toast = message
        toastDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, self?.toast?.id == message.id else { return }
            self?.toast = nil
        }
    }

    // MARK: - External Editing & Auto-Upload

    func editInExternalEditor(item: FileItem, in pane: PaneViewModel) {
        guard !item.isDirectory else { return }

        if pane.mode.isLocal {
            openInConfiguredEditor(fileURL: URL(fileURLWithPath: item.path))
            return
        }

        guard let provider = pane.activeProvider else { return }
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ftpbeam-edit", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let tempFileURL = tempDir.appendingPathComponent(item.name)

        Task {
            do {
                try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
                try await provider.download(remotePath: item.path, to: tempFileURL, progress: nil)
                openInConfiguredEditor(fileURL: tempFileURL)

                try await remoteEditWatcher.watch(localURL: tempFileURL) { [weak self, weak pane] savedURL in
                    await self?.handleEditedFileSaved(
                        localURL: savedURL,
                        remotePath: item.path,
                        fileName: item.name,
                        provider: provider,
                        pane: pane
                    )
                }
            } catch {
                presentError(
                    title: String(localized: "Error"),
                    subtitle: item.path,
                    message: error.localizedDescription
                )
            }
        }
    }

    private func handleEditedFileSaved(
        localURL: URL,
        remotePath: String,
        fileName: String,
        provider: any FileSystemProvider,
        pane: PaneViewModel?
    ) async {
        guard settings.autoUploadOnSave else { return }
        do {
            try await provider.upload(localURL: localURL, to: remotePath, progress: nil)
            await pane?.refresh()
            showToast(String(localized: "Uploaded \(fileName)"), icon: "arrow.up.circle.fill")
        } catch {
            globalErrorMessage = error.localizedDescription
        }
    }

    private func openInConfiguredEditor(fileURL: URL) {
        let editorPath = settings.defaultEditorAppPath
        if !editorPath.isEmpty, FileManager.default.fileExists(atPath: editorPath) {
            let appURL = URL(fileURLWithPath: editorPath)
            NSWorkspace.shared.open(
                [fileURL],
                withApplicationAt: appURL,
                configuration: NSWorkspace.OpenConfiguration()
            )
        } else {
            NSWorkspace.shared.open(fileURL)
        }
    }

    // MARK: - Archives (ZIP / Extract)

    func canArchive(in pane: PaneViewModel) -> Bool {
        pane.mode.isLocal || (pane.activeProvider is any RemoteCommandExecutable)
    }

    func compressItems(_ items: [FileItem], in pane: PaneViewModel) {
        guard !items.isEmpty else { return }
        let dir = pane.mode.currentPath
        let archiveName = ArchiveService.defaultArchiveName(for: items)

        Task {
            do {
                if pane.mode.isLocal {
                    let targetDir = Set(items.map { RemotePathUtilities.parent(of: $0.path) }).count == 1
                        ? RemotePathUtilities.parent(of: items[0].path)
                        : dir
                    _ = try await ArchiveService.compressLocal(items: items, in: targetDir, archiveName: archiveName)
                } else if let remoteExec = pane.activeProvider as? any RemoteCommandExecutable {
                    _ = try await ArchiveService.compressRemote(items: items, in: dir, archiveName: archiveName, using: remoteExec)
                }
                await pane.refresh()
                showToast(String(localized: "Archive Created"), icon: "doc.zipper")
            } catch {
                presentError(title: String(localized: "Error"), subtitle: archiveName, message: error.localizedDescription)
            }
        }
    }

    func extractArchive(_ item: FileItem, in pane: PaneViewModel) {
        let dir = pane.mode.currentPath
        Task {
            do {
                if pane.mode.isLocal {
                    try await ArchiveService.extractLocal(archive: item, in: dir)
                } else if let remoteExec = pane.activeProvider as? any RemoteCommandExecutable {
                    try await ArchiveService.extractRemote(archive: item, in: dir, using: remoteExec)
                }
                await pane.refresh()
                showToast(String(localized: "Archive Extracted"), icon: "archivebox")
            } catch {
                presentError(title: String(localized: "Error"), subtitle: item.name, message: error.localizedDescription)
            }
        }
    }

    // MARK: - WebDAV Sync

    private static let webDAVPasswordKey = "webdav.password"

    func loadWebDAVPassword() -> String {
        (try? keychainStore.readSecret(forKey: Self.webDAVPasswordKey)) ?? ""
    }

    func saveWebDAVPassword(_ password: String) {
        do {
            if password.isEmpty {
                try keychainStore.deleteSecret(forKey: Self.webDAVPasswordKey)
            } else {
                try keychainStore.saveSecret(password, forKey: Self.webDAVPasswordKey)
            }
        } catch {
            globalErrorMessage = error.localizedDescription
        }
    }

    private func currentWebDAVConfig(passwordOverride: String? = nil) -> WebDAVConfig {
        WebDAVConfig(
            baseURL: settings.webDAVURL,
            username: settings.webDAVUsername,
            password: passwordOverride ?? loadWebDAVPassword(),
            folderName: settings.webDAVFolderName
        )
    }

    func testWebDAVConnection(passwordOverride: String? = nil) async throws {
        try await webDAVSyncService.testConnection(config: currentWebDAVConfig(passwordOverride: passwordOverride))
    }

    func syncWebDAVReplaceLocal() async throws {
        let remoteBookmarks = try await webDAVSyncService.downloadBookmarks(config: currentWebDAVConfig())
        bookmarks = remoteBookmarks
        try await bookmarkStore.save(remoteBookmarks)
        settings.lastSyncDate = Date()
        showToast(String(localized: "Bookmarks Synced"), icon: "checkmark.icloud")
    }

    func syncWebDAVReplaceServer() async throws {
        try await webDAVSyncService.uploadBookmarks(bookmarks, config: currentWebDAVConfig())
        settings.lastSyncDate = Date()
        showToast(String(localized: "Bookmarks Synced"), icon: "checkmark.icloud")
    }
}

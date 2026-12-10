import AppKit
import Foundation
import FTPBeamCore
import Observation

enum PaneSide: String, Codable, Sendable {
    case left
    case right
}

enum PaneMode: Equatable {
    case bookmarks
    case local(path: String)
    case remote(bookmark: Bookmark, path: String)

    var isBookmarks: Bool {
        if case .bookmarks = self { return true }
        return false
    }

    var isLocal: Bool {
        if case .local = self { return true }
        return false
    }

    var isRemote: Bool {
        if case .remote = self { return true }
        return false
    }

    var currentPath: String {
        switch self {
        case .bookmarks:
            return ""
        case .local(let path):
            return path
        case .remote(_, let path):
            return path
        }
    }

    var connectedBookmark: Bookmark? {
        if case .remote(let bookmark, _) = self {
            return bookmark
        }
        return nil
    }
}

struct FileTreeRow: Identifiable, Hashable {
    var id: String { item.id }
    let item: FileItem
    let depth: Int
    let isExpanded: Bool
    let isLoadingChildren: Bool

    var name: String { item.name }
    var sortableSize: Int64 { item.sortableSize }
    var sortableModifiedDate: Date { item.sortableModifiedDate }
    var sortablePermissions: UInt16 { item.sortablePermissions }
}

@MainActor
@Observable
final class PaneViewModel {
    let side: PaneSide
    var mode: PaneMode
    var items: [FileItem] = []
    var expandedPaths: Set<String> = []
    var childrenByPath: [String: [FileItem]] = [:]
    var loadingPaths: Set<String> = []
    var selection: Set<FileItem.ID> = []
    var isLoading = false
    var isConnecting = false
    var errorMessage: String?
    var isSearchVisible = false
    var searchQuery = ""
    var refreshTrigger = 0
    var sortOrder: [KeyPathComparator<FileItem>] = [
        KeyPathComparator(\.name, comparator: .localizedStandard)
    ]

    private var provider: (any FileSystemProvider)?
    private var connectingProvider: (any FileSystemProvider)?

    var activeProvider: (any FileSystemProvider)? {
        provider
    }

    init(side: PaneSide, initialMode: PaneMode) {
        self.side = side
        self.mode = initialMode
        if case .local = initialMode {
            self.provider = LocalFileSystemProvider()
        }
    }

    var allLoadedItems: [FileItem] {
        var result: [FileItem] = items
        var seen = Set(items.map(\.id))
        for list in childrenByPath.values {
            for item in list where !seen.contains(item.id) {
                seen.insert(item.id)
                result.append(item)
            }
        }
        return result
    }

    var selectedItems: [FileItem] {
        allLoadedItems.filter { selection.contains($0.id) }
    }

    var canNavigateUp: Bool {
        switch mode {
        case .bookmarks:
            return false
        case .local(let path), .remote(_, let path):
            return RemotePathUtilities.normalize(path) != "/"
        }
    }

    func displayedItems(showHidden: Bool) -> [FileItem] {
        sortAndFilter(items, showHidden: showHidden)
    }

    func displayedTreeRows(showHidden: Bool) -> [FileTreeRow] {
        if !searchQuery.isEmpty {
            return sortAndFilter(allLoadedItems, showHidden: showHidden).map {
                FileTreeRow(
                    item: $0,
                    depth: 0,
                    isExpanded: false,
                    isLoadingChildren: false
                )
            }
        }

        var rows: [FileTreeRow] = []
        appendTreeRows(from: items, depth: 0, showHidden: showHidden, into: &rows)
        return rows
    }

    private func appendTreeRows(
        from source: [FileItem],
        depth: Int,
        showHidden: Bool,
        into rows: inout [FileTreeRow]
    ) {
        let sorted = sortAndFilter(source, showHidden: showHidden)
        for item in sorted {
            let isExpanded = item.isDirectory && expandedPaths.contains(item.path)
            let isLoading = loadingPaths.contains(item.path)
            rows.append(
                FileTreeRow(
                    item: item,
                    depth: depth,
                    isExpanded: isExpanded,
                    isLoadingChildren: isLoading
                )
            )
            if isExpanded, let children = childrenByPath[item.path] {
                appendTreeRows(from: children, depth: depth + 1, showHidden: showHidden, into: &rows)
            }
        }
    }

    private func sortAndFilter(_ source: [FileItem], showHidden: Bool) -> [FileItem] {
        let filtered = source.filter { item in
            if !showHidden && item.isHidden {
                return false
            }
            if !searchQuery.isEmpty {
                return item.name.localizedCaseInsensitiveContains(searchQuery)
            }
            return true
        }

        return filtered.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory {
                return lhs.isDirectory
            }
            for comparator in sortOrder {
                let result = comparator.compare(lhs, rhs)
                if result != .orderedSame {
                    return result == .orderedAscending
                }
            }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    func toggleExpand(_ item: FileItem) async {
        guard item.isDirectory else { return }
        if expandedPaths.contains(item.path) {
            expandedPaths.remove(item.path)
            return
        }
        expandedPaths.insert(item.path)
        guard childrenByPath[item.path] == nil, let provider else { return }

        loadingPaths.insert(item.path)
        do {
            let children = try await provider.listDirectory(at: item.path)
            childrenByPath[item.path] = children
        } catch {
            expandedPaths.remove(item.path)
            errorMessage = error.localizedDescription
        }
        loadingPaths.remove(item.path)
    }

    func collapseFolder(_ item: FileItem) {
        expandedPaths.remove(item.path)
    }

    func switchToBookmarks() async {
        await disconnectCurrentRemoteIfNeeded()
        provider = nil
        mode = .bookmarks
        items = []
        expandedPaths = []
        childrenByPath = [:]
        loadingPaths = []
        selection = []
        errorMessage = nil
        isSearchVisible = false
        searchQuery = ""
    }

    func switchToLocal(path: String = FileManager.default.homeDirectoryForCurrentUser.path) async {
        await disconnectCurrentRemoteIfNeeded()
        let normalized = RemotePathUtilities.normalize(path)
        provider = LocalFileSystemProvider()
        mode = .local(path: normalized)
        expandedPaths = []
        childrenByPath = [:]
        loadingPaths = []
        selection = []
        errorMessage = nil
        await refresh()
    }

    func connect(
        to bookmark: Bookmark,
        credentials: ConnectionCredentials,
        hostTrustStore: HostTrustStore,
        verificationHandler: @escaping HostVerificationHandler
    ) async {
        await disconnectCurrentRemoteIfNeeded()

        isConnecting = true
        errorMessage = nil
        selection = []

        let newProvider: any FileSystemProvider
        switch bookmark.protocolType {
        case .sftp:
            newProvider = SFTPProvider(
                bookmark: bookmark,
                credentials: credentials,
                hostTrustStore: hostTrustStore,
                verificationHandler: verificationHandler
            )
        case .ftp, .ftpsExplicit, .ftpsImplicit:
            newProvider = FTPProvider(
                bookmark: bookmark,
                credentials: credentials,
                hostTrustStore: hostTrustStore,
                verificationHandler: verificationHandler
            )
        }

        let startPath = RemotePathUtilities.normalize(bookmark.remotePath.isEmpty ? "/" : bookmark.remotePath)
        connectingProvider = newProvider

        do {
            try await newProvider.connect()
            try Task.checkCancellation()
            let listed = try await newProvider.listDirectory(at: startPath)
            try Task.checkCancellation()
            self.connectingProvider = nil
            self.provider = newProvider
            self.mode = .remote(bookmark: bookmark, path: startPath)
            self.items = listed
            self.expandedPaths = []
            self.childrenByPath = [:]
            self.loadingPaths = []
            self.isConnecting = false
        } catch {
            self.connectingProvider = nil
            await newProvider.disconnect()
            self.isConnecting = false
            if Task.isCancelled || error is CancellationError {
                self.errorMessage = nil
            } else {
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func cancelConnecting() async {
        let pending = connectingProvider
        connectingProvider = nil
        isConnecting = false
        errorMessage = nil
        if let pending {
            await pending.disconnect()
        }
    }

    func disconnect() async {
        await switchToBookmarks()
    }

    func refresh() async {
        guard let provider else { return }
        let path = mode.currentPath
        guard !path.isEmpty else { return }

        refreshTrigger += 1
        isLoading = true
        errorMessage = nil
        do {
            let listed = try await provider.listDirectory(at: path)
            self.items = listed

            for expandedPath in expandedPaths {
                if let subItems = try? await provider.listDirectory(at: expandedPath) {
                    childrenByPath[expandedPath] = subItems
                }
            }

            let validIDs = Set(allLoadedItems.map(\.id))
            self.selection = self.selection.intersection(validIDs)
        } catch {
            self.errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    func navigate(to rawPath: String) async {
        guard provider != nil else { return }
        let normalized = RemotePathUtilities.normalize(rawPath)
        switch mode {
        case .bookmarks:
            return
        case .local:
            mode = .local(path: normalized)
        case .remote(let bookmark, _):
            mode = .remote(bookmark: bookmark, path: normalized)
        }
        expandedPaths = []
        childrenByPath = [:]
        loadingPaths = []
        selection = []
        await refresh()
    }

    func navigateUp() async {
        let current = mode.currentPath
        guard !current.isEmpty else { return }
        let parent = RemotePathUtilities.parent(of: current)
        guard parent != current else { return }
        await navigate(to: parent)
    }

    func openItem(_ item: FileItem) async {
        if item.isDirectory {
            await navigate(to: item.path)
        } else if mode.isLocal {
            NSWorkspace.shared.open(URL(fileURLWithPath: item.path))
        }
    }

    func createDirectory(named name: String) async {
        guard let provider else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let targetPath = RemotePathUtilities.joining(mode.currentPath, trimmed)
        errorMessage = nil
        do {
            try await provider.createDirectory(at: targetPath)
            await refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func createEmptyFile(named name: String) async {
        guard let provider else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let targetPath = RemotePathUtilities.joining(mode.currentPath, trimmed)
        errorMessage = nil
        do {
            if (try? await provider.stat(path: targetPath)) != nil {
                throw FileSystemError.alreadyExists(targetPath)
            }
            let tempURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("ftpbeam-empty-\(UUID().uuidString)")
            FileManager.default.createFile(atPath: tempURL.path, contents: Data())
            defer { try? FileManager.default.removeItem(at: tempURL) }
            try await provider.upload(localURL: tempURL, to: targetPath, progress: nil)
            await refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func renameItem(_ item: FileItem, to newName: String) async {
        guard let provider else { return }
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != item.name else { return }
        let parent = RemotePathUtilities.parent(of: item.path)
        let destination = RemotePathUtilities.joining(parent, trimmed)
        errorMessage = nil
        do {
            try await provider.rename(from: item.path, to: destination)
            await refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func deleteItems(_ targets: [FileItem]) async {
        guard let provider, !targets.isEmpty else { return }
        errorMessage = nil
        do {
            for item in targets {
                try await provider.delete(path: item.path, isDirectory: item.isDirectory)
            }
            selection.removeAll()
            await refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func setPermissions(_ mode: UInt16, for targets: [FileItem], recursive: Bool) async throws {
        guard let provider, !targets.isEmpty else { return }
        errorMessage = nil
        for item in targets {
            try await provider.setPermissions(mode, at: item.path, recursive: recursive && item.isDirectory)
        }
        await refresh()
    }

    func copySelectedPaths() {
        let paths = selectedItems.map(\.path)
        let text = paths.isEmpty ? mode.currentPath : paths.joined(separator: "\n")
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func disconnectCurrentRemoteIfNeeded() async {
        if mode.isRemote, let currentProvider = provider {
            await currentProvider.disconnect()
        }
    }
}

extension FileItem {
    var sortableSize: Int64 {
        isDirectory ? -1 : size
    }

    var sortableModifiedDate: Date {
        modifiedDate ?? .distantPast
    }

    var sortablePermissions: UInt16 {
        permissions ?? 0
    }
}

import AppKit
import FTPBeamCore
import SwiftUI
import UniformTypeIdentifiers

struct PaneView: View {
    @Bindable var pane: PaneViewModel
    @Bindable var coordinator: AppCoordinator
    let isActive: Bool

    @State private var bookmarksTab: BookmarksListView.SectionTab = .servers
    @State private var pathInput: String = ""
    @State private var isEditingPath = false
    @State private var isDropTargeted = false
    @State private var showCancelConnectConfirmation = false
    @FocusState private var isSearchFocused: Bool
    @FocusState private var isPathFieldFocused: Bool

    private struct BreadcrumbSegment: Identifiable {
        let id: String
        let name: String
        let path: String
    }

    private struct QuickLocation: Identifiable {
        var id: String { path }
        let title: String
        let icon: String
        let path: String
    }

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(isActive ? Color.accentColor : Color.clear)
                .frame(height: 2)
                .animation(.easeOut(duration: 0.15), value: isActive)

            headerBar
            Divider()

            if pane.isSearchVisible && !pane.mode.isBookmarks {
                searchBar
                    .transition(.move(edge: .top).combined(with: .opacity))
                Divider()
            }

            contentArea
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .textBackgroundColor))
                .overlay {
                    if isDropTargeted && !pane.mode.isBookmarks {
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                            .background(Color.accentColor.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                            .padding(4)
                            .allowsHitTesting(false)
                    }
                }
                .animation(.easeOut(duration: 0.15), value: isDropTargeted)
                .onDrop(of: [.json, .fileURL], isTargeted: $isDropTargeted) { providers in
                    coordinator.handleDrop(providers: providers, onto: pane)
                }

            Divider()
            statusBar
        }
        .animation(.easeOut(duration: 0.2), value: pane.isSearchVisible)
        .background(Color(nsColor: .textBackgroundColor))
        .background(PaneMouseActivationMonitor(onMouseDown: {
            if coordinator.activePaneSide != pane.side {
                coordinator.activePaneSide = pane.side
            }
        }))
        .contentShape(Rectangle())
        .simultaneousGesture(
            TapGesture().onEnded {
                coordinator.activePaneSide = pane.side
            }
        )
        .onChange(of: pane.mode) { _, newMode in
            pathInput = newMode.currentPath
            isEditingPath = false
        }
        .onChange(of: pane.isSearchVisible) { _, visible in
            if visible {
                isSearchFocused = true
            }
        }
        .onChange(of: isEditingPath) { _, editing in
            if editing {
                pathInput = pane.mode.currentPath
                isPathFieldFocused = true
            }
        }
        .onAppear {
            pathInput = pane.mode.currentPath
        }
        .alert("Cancel Connection?", isPresented: $showCancelConnectConfirmation) {
            Button("Cancel Connection", role: .destructive) {
                coordinator.cancelConnection(in: pane.side)
            }
            Button("Continue", role: .cancel) {}
        }
    }

    // MARK: - Unified Compact Header Bar

    private var headerBar: some View {
        HStack(spacing: 6) {
            modeToggleButton

            if pane.mode.isBookmarks {
                Spacer(minLength: 4)

                Picker("", selection: $bookmarksTab) {
                    Label("Servers", systemImage: "globe")
                        .tag(BookmarksListView.SectionTab.servers)
                    Label("Quick Connect", systemImage: "bolt.fill")
                        .tag(BookmarksListView.SectionTab.quickConnect)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .frame(maxWidth: 260)

                Spacer(minLength: 4)

                Color.clear
                    .frame(width: 24, height: 1)
            } else {
                Divider()
                    .frame(height: 14)

                Menu {
                    ForEach(quickLocations) { loc in
                        Button {
                            coordinator.activePaneSide = pane.side
                            Task { await pane.navigate(to: loc.path) }
                        } label: {
                            Label(loc.title, systemImage: loc.icon)
                        }
                    }
                } label: {
                    Image(systemName: pane.mode.isLocal ? "house" : "externaldrive")
                        .font(.system(size: 12))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Quick Locations")

                Divider()
                    .frame(height: 14)

                if isEditingPath {
                    TextField("Path", text: $pathInput)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                        .font(.callout.monospaced())
                        .focused($isPathFieldFocused)
                        .onSubmit {
                            coordinator.activePaneSide = pane.side
                            isEditingPath = false
                            Task { await pane.navigate(to: pathInput) }
                        }
                        .onExitCommand {
                            isEditingPath = false
                        }
                } else {
                    breadcrumbTrail
                }

                Spacer(minLength: 4)

                if pane.mode.isRemote {
                    Button {
                        coordinator.activePaneSide = pane.side
                        Task { await pane.disconnect() }
                    } label: {
                        Image(systemName: "eject")
                    }
                    .buttonStyle(.borderless)
                    .focusEffectDisabled()
                    .help("Disconnect")
                }

                Button {
                    coordinator.activePaneSide = pane.side
                    Task { await pane.refresh() }
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .rotateSymbolEffect(trigger: pane.refreshTrigger)
                }
                .buttonStyle(.borderless)
                .focusEffectDisabled()
                .help("Refresh (⌘R)")
            }
        }
        .frame(height: 32)
        .padding(.horizontal, 8)
        .background(.ultraThinMaterial)
    }

    private var modeToggleButton: some View {
        Button {
            coordinator.activePaneSide = pane.side
            Task {
                if pane.mode.isBookmarks {
                    let path = coordinator.settings.defaultLocalPath
                    await pane.switchToLocal(
                        path: FileManager.default.fileExists(atPath: path)
                            ? path
                            : FileManager.default.homeDirectoryForCurrentUser.path
                    )
                } else {
                    await pane.switchToBookmarks()
                }
            }
        } label: {
            Image(systemName: modeIconName)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(pane.mode.isRemote ? Color.accentColor : Color.primary)
                .frame(width: 24, height: 22)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .help(pane.mode.isBookmarks ? "Switch to Local" : "Switch to Bookmarks")
    }

    private var modeIconName: String {
        switch pane.mode {
        case .bookmarks:
            return "bookmark"
        case .local:
            return "internaldrive"
        case .remote:
            return "externaldrive.connected.to.line.below"
        }
    }

    private var quickLocations: [QuickLocation] {
        switch pane.mode {
        case .bookmarks:
            return []
        case .local:
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first?.path
                ?? RemotePathUtilities.joining(home, "Downloads")
            let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first?.path
                ?? RemotePathUtilities.joining(home, "Desktop")

            var locs: [QuickLocation] = [
                QuickLocation(title: (home as NSString).lastPathComponent, icon: "house", path: home),
                QuickLocation(title: String(localized: "Downloads"), icon: "arrow.down.circle", path: downloads),
                QuickLocation(title: String(localized: "Desktop"), icon: "desktopcomputer", path: desktop)
            ]

            let customDefault = RemotePathUtilities.normalize(coordinator.settings.defaultLocalPath)
            if !customDefault.isEmpty,
               !locs.contains(where: { RemotePathUtilities.normalize($0.path) == customDefault }),
               FileManager.default.fileExists(atPath: customDefault) {
                locs.append(
                    QuickLocation(
                        title: RemotePathUtilities.lastComponent(of: customDefault),
                        icon: "folder",
                        path: customDefault
                    )
                )
            }
            return locs

        case .remote(let bookmark, _):
            let remoteHome = RemotePathUtilities.normalize(bookmark.remotePath.isEmpty ? "/" : bookmark.remotePath)
            var locs = [
                QuickLocation(title: bookmark.name, icon: "externaldrive.connected.to.line.below", path: remoteHome)
            ]
            if remoteHome != "/" {
                locs.append(QuickLocation(title: String(localized: "Root"), icon: "externaldrive", path: "/"))
            }
            return locs
        }
    }

    private var breadcrumbTrail: some View {
        let segments = visibleBreadcrumbSegments(for: pane.mode.currentPath)
        return HStack(spacing: 4) {
            ForEach(Array(segments.enumerated()), id: \.element.id) { index, segment in
                let isLast = index == segments.count - 1
                if index > 0 {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }

                if isLast {
                    Menu {
                        ForEach(ancestorSegments(for: pane.mode.currentPath).reversed()) { ancestor in
                            Button {
                                coordinator.activePaneSide = pane.side
                                Task { await pane.navigate(to: ancestor.path) }
                            } label: {
                                Label(
                                    ancestor.name,
                                    systemImage: ancestor.path == "/" ? "externaldrive" : "folder"
                                )
                            }
                        }

                        Divider()

                        if pane.mode.isLocal {
                            Button("Choose...") {
                                chooseLocalFolder()
                            }
                        }

                        Button("Edit Path...") {
                            isEditingPath = true
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(segment.name)
                                .font(.callout.weight(.medium))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help(pane.mode.currentPath)
                } else {
                    Button {
                        coordinator.activePaneSide = pane.side
                        Task { await pane.navigate(to: segment.path) }
                    } label: {
                        Text(segment.name)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .buttonStyle(.plain)
                    .help(segment.path)
                }
            }
        }
    }

    private func ancestorSegments(for rawPath: String) -> [BreadcrumbSegment] {
        let normalized = RemotePathUtilities.normalize(rawPath)
        var result = [BreadcrumbSegment(id: "/", name: "/", path: "/")]
        guard normalized != "/" else { return result }

        var running = ""
        for part in normalized.split(separator: "/", omittingEmptySubsequences: true) {
            running += "/\(part)"
            result.append(BreadcrumbSegment(id: running, name: String(part), path: running))
        }
        return result
    }

    private func visibleBreadcrumbSegments(for rawPath: String) -> [BreadcrumbSegment] {
        let all = ancestorSegments(for: rawPath)
        if all.count <= 3 {
            return all
        }
        return Array(all.suffix(3))
    }

    private func chooseLocalFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.directoryURL = URL(fileURLWithPath: pane.mode.currentPath)
        if panel.runModal() == .OK, let url = panel.url {
            coordinator.activePaneSide = pane.side
            Task { await pane.navigate(to: url.path) }
        }
    }

    // MARK: - Search Bar, Content, Status Bar

    private var searchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Filter files...", text: $pane.searchQuery)
                .textFieldStyle(.plain)
                .focused($isSearchFocused)
                .onExitCommand {
                    pane.searchQuery = ""
                    pane.isSearchVisible = false
                }
            if !pane.searchQuery.isEmpty {
                let matchCount = pane.displayedTreeRows(showHidden: coordinator.settings.showHiddenFiles).count
                Text("\(matchCount)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: Capsule())

                Button {
                    pane.searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            Button {
                pane.searchQuery = ""
                pane.isSearchVisible = false
            } label: {
                Image(systemName: "xmark")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color(nsColor: .textBackgroundColor))
    }

    @ViewBuilder
    private var contentArea: some View {
        if pane.isConnecting {
            VStack(spacing: 12) {
                ProgressView()
                    .controlSize(.small)
                Text("Connecting...")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Button("Cancel") {
                    showCancelConnectConfirmation = true
                }
                .buttonStyle(.link)
                .controlSize(.small)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if pane.mode.isBookmarks {
            BookmarksListView(pane: pane, coordinator: coordinator, activeTab: $bookmarksTab)
        } else {
            FileTableView(pane: pane, coordinator: coordinator)
        }
    }

    private var statusBar: some View {
        HStack(spacing: 8) {
            if let error = pane.errorMessage {
                Button {
                    let subtitle = pane.mode.connectedBookmark.map {
                        "\($0.protocolType.displayName) • \($0.username)@\($0.host):\($0.port)"
                    }
                    coordinator.presentError(
                        title: String(localized: "Connection Error"),
                        subtitle: subtitle,
                        message: error
                    )
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(error)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .foregroundStyle(.primary)
                        Image(systemName: "info.circle")
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(error)
            } else if pane.isConnecting {
                Text("Connecting...")
                    .foregroundStyle(.secondary)
            } else if pane.mode.isBookmarks {
                Text("\(coordinator.bookmarks.count) items")
                    .foregroundStyle(.secondary)
            } else {
                let count = pane.displayedTreeRows(showHidden: coordinator.settings.showHiddenFiles).count
                Text("\(count) items")
                    .foregroundStyle(.secondary)
                if !pane.selection.isEmpty {
                    Text("•")
                        .foregroundStyle(.tertiary)
                    Text("\(pane.selection.count) selected")
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if pane.isLoading {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .font(.caption)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.ultraThinMaterial)
    }
}

private struct PaneMouseActivationMonitor: NSViewRepresentable {
    let onMouseDown: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onMouseDown: onMouseDown)
    }

    func makeNSView(context: Context) -> MonitorView {
        let view = MonitorView()
        context.coordinator.hostView = view
        context.coordinator.installMonitorIfNeeded()
        return view
    }

    func updateNSView(_ nsView: MonitorView, context: Context) {
        context.coordinator.onMouseDown = onMouseDown
        context.coordinator.hostView = nsView
        context.coordinator.installMonitorIfNeeded()
    }

    static func dismantleNSView(_ nsView: MonitorView, coordinator: Coordinator) {
        coordinator.removeMonitor()
    }

    final class Coordinator {
        var onMouseDown: () -> Void
        weak var hostView: NSView?
        private var monitor: Any?

        init(onMouseDown: @escaping () -> Void) {
            self.onMouseDown = onMouseDown
        }

        deinit {
            removeMonitor()
        }

        func installMonitorIfNeeded() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                guard let self,
                      let hostView = self.hostView,
                      let window = hostView.window,
                      event.window === window else {
                    return event
                }
                let pointInView = hostView.convert(event.locationInWindow, from: nil)
                if hostView.bounds.contains(pointInView) {
                    self.onMouseDown()
                }
                return event
            }
        }

        func removeMonitor() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }
    }

    final class MonitorView: NSView {}
}

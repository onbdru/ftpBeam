import AppKit
import FTPBeamCore
import SwiftUI
import UniformTypeIdentifiers

struct FileTableView: View {
    @Bindable var pane: PaneViewModel
    @Bindable var coordinator: AppCoordinator

    @State private var tableSortOrder: [KeyPathComparator<FileTreeRow>] = [
        KeyPathComparator(\.name, comparator: .localizedStandard)
    ]

    private var displayedRows: [FileTreeRow] {
        pane.displayedTreeRows(showHidden: coordinator.settings.showHiddenFiles)
    }

    private static let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    var body: some View {
        Group {
            if displayedRows.isEmpty && !pane.isLoading {
                if !pane.searchQuery.isEmpty {
                    ContentUnavailableView.search(text: pane.searchQuery)
                } else {
                    ContentUnavailableView {
                        Label("Empty Folder", systemImage: "folder")
                    } description: {
                        Text("This folder has no items.")
                    } actions: {
                        Button {
                            coordinator.activePaneSide = pane.side
                            coordinator.triggerNewFolder()
                        } label: {
                            Label("New Folder", systemImage: "folder.badge.plus")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            } else {
                Table(of: FileTreeRow.self, selection: $pane.selection, sortOrder: $tableSortOrder) {
                    TableColumn("Name", value: \.name) { row in
                        HStack(spacing: 4) {
                            if row.depth > 0 {
                                Color.clear
                                    .frame(width: CGFloat(row.depth) * 14, height: 1)
                            }

                            if row.item.isDirectory {
                                Button {
                                    coordinator.activePaneSide = pane.side
                                    Task { await pane.toggleExpand(row.item) }
                                } label: {
                                    Group {
                                        if row.isLoadingChildren {
                                            ProgressView()
                                                .controlSize(.mini)
                                        } else {
                                            Image(systemName: "chevron.right")
                                                .font(.system(size: 10, weight: .semibold))
                                                .foregroundStyle(.secondary)
                                                .rotationEffect(.degrees(row.isExpanded ? 90 : 0))
                                                .animation(.snappy(duration: 0.16), value: row.isExpanded)
                                        }
                                    }
                                    .frame(width: 12, height: 14)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help(row.isExpanded ? "Collapse Folder" : "Expand Folder")
                            } else {
                                Color.clear
                                    .frame(width: 12, height: 14)
                            }

                            Image(nsImage: icon(for: row.item))
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 16, height: 16)

                            Text(row.item.name)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .foregroundStyle(row.item.isHidden ? .secondary : .primary)
                        }
                    }
                    .width(min: 100, ideal: 180, max: .infinity)

                    TableColumn("Size", value: \.sortableSize) { row in
                        Text(row.item.isDirectory ? "·" : Self.byteFormatter.string(fromByteCount: row.item.size))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .width(min: 52, ideal: 64, max: 84)

                    TableColumn("Modified", value: \.sortableModifiedDate) { row in
                        if let date = row.item.modifiedDate {
                            Text(date.formatted(date: .abbreviated, time: .shortened))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        } else {
                            Text("—")
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .width(min: 86, ideal: 112, max: 150)

                    TableColumn("Permissions", value: \.sortablePermissions) { row in
                        Text(row.item.permissionsOctalString ?? "—")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    .width(min: 42, ideal: 48, max: 64)
                } rows: {
                    ForEach(displayedRows) { row in
                        TableRow(row)
                            .draggable(dragPayload(for: row.item))
                    }
                }
                .tableStyle(.inset(alternatesRowBackgrounds: false))
                .background(DisableTableHorizontalScrollView())
                .onChange(of: pane.selection) { _, newSelection in
                    if !newSelection.isEmpty {
                        coordinator.activePaneSide = pane.side
                    }
                }
                .onChange(of: tableSortOrder) { _, newOrder in
                    syncSortOrder(from: newOrder)
                }
                .contextMenu(forSelectionType: FileTreeRow.ID.self) { selectedIDs in
                    let targets = displayedRows.map(\.item).filter { selectedIDs.contains($0.id) }
                    if !targets.isEmpty {
                        Button(transferMenuTitle(for: targets)) {
                            coordinator.activePaneSide = pane.side
                            pane.selection = selectedIDs
                            coordinator.transferToOppositePane(items: targets, from: pane.side)
                        }
                        .disabled(!coordinator.canTransfer(from: pane.side))
                    }

                    if !targets.isEmpty {
                        Button("Get Info") {
                            coordinator.activePaneSide = pane.side
                            pane.selection = selectedIDs
                            coordinator.fileInfoState = AppCoordinator.FileInfoState(
                                paneSide: pane.side,
                                items: targets,
                                isLocal: pane.mode.isLocal
                            )
                        }
                        .keyboardShortcut("i", modifiers: .command)
                    }

                    if !targets.isEmpty {
                        Divider()
                    }

                    if let first = targets.first, targets.count == 1 {
                        Button("Open") {
                            Task { await pane.openItem(first) }
                        }

                        if first.isDirectory {
                            let isExpanded = displayedRows.first(where: { $0.id == first.id })?.isExpanded ?? false
                            Button(isExpanded ? "Collapse Folder" : "Expand Folder") {
                                Task { await pane.toggleExpand(first) }
                            }
                        } else {
                            Button("Edit in External Editor") {
                                coordinator.activePaneSide = pane.side
                                coordinator.editInExternalEditor(item: first, in: pane)
                            }
                        }
                    }

                    if !targets.isEmpty {
                        Button("Copy Path") {
                            coordinator.activePaneSide = pane.side
                            pane.selection = selectedIDs
                            coordinator.copyActivePaths()
                        }
                        .keyboardShortcut("c", modifiers: [.command, .option])

                        if coordinator.canArchive(in: pane) {
                            Button("Compress to ZIP") {
                                coordinator.activePaneSide = pane.side
                                coordinator.compressItems(targets, in: pane)
                            }

                            if let first = targets.first, targets.count == 1,
                               !first.isDirectory,
                               ArchiveService.isSupportedArchive(first.name) {
                                Button("Extract") {
                                    coordinator.activePaneSide = pane.side
                                    coordinator.extractArchive(first, in: pane)
                                }
                            }
                        }

                        Divider()

                        Button("Delete...", role: .destructive) {
                            coordinator.activePaneSide = pane.side
                            pane.selection = selectedIDs
                            coordinator.triggerDelete()
                        }
                        .keyboardShortcut(.delete, modifiers: .command)
                    }

                    if targets.count == 1 {
                        Button("Rename") {
                            coordinator.activePaneSide = pane.side
                            pane.selection = selectedIDs
                            coordinator.triggerRename(in: pane)
                        }
                        .keyboardShortcut(.return, modifiers: [])
                    }

                    Divider()

                    Button("New Folder") {
                        coordinator.activePaneSide = pane.side
                        coordinator.triggerNewFolder()
                    }
                    .keyboardShortcut("n", modifiers: [.command, .shift])

                    Button("New File") {
                        coordinator.activePaneSide = pane.side
                        coordinator.triggerNewFile()
                    }

                    Button("Refresh") {
                        coordinator.activePaneSide = pane.side
                        Task { await pane.refresh() }
                    }
                    .keyboardShortcut("r", modifiers: .command)
                } primaryAction: { selectedIDs in
                    coordinator.activePaneSide = pane.side
                    guard let firstID = selectedIDs.first,
                          let row = displayedRows.first(where: { $0.id == firstID }) else {
                        return
                    }
                    Task { await pane.openItem(row.item) }
                }
                .onKeyPress(.return) {
                    coordinator.activePaneSide = pane.side
                    guard let item = pane.selectedItems.first, pane.selectedItems.count == 1 else {
                        return .ignored
                    }
                    if item.isDirectory {
                        Task { await pane.openItem(item) }
                    } else {
                        coordinator.triggerRename(in: pane)
                    }
                    return .handled
                }
                .onKeyPress(.rightArrow) {
                    coordinator.activePaneSide = pane.side
                    guard let item = pane.selectedItems.first, pane.selectedItems.count == 1,
                          item.isDirectory,
                          let row = displayedRows.first(where: { $0.id == item.id }),
                          !row.isExpanded else {
                        return .ignored
                    }
                    Task { await pane.toggleExpand(item) }
                    return .handled
                }
                .onKeyPress(.leftArrow) {
                    coordinator.activePaneSide = pane.side
                    guard let item = pane.selectedItems.first, pane.selectedItems.count == 1,
                          let row = displayedRows.first(where: { $0.id == item.id }),
                          row.isExpanded else {
                        return .ignored
                    }
                    pane.collapseFolder(item)
                    return .handled
                }
            }
        }
    }

    private func syncSortOrder(from newOrder: [KeyPathComparator<FileTreeRow>]) {
        let mapped: [KeyPathComparator<FileItem>] = newOrder.map { comparator in
            switch comparator.keyPath {
            case \FileTreeRow.sortableSize:
                return KeyPathComparator(\FileItem.sortableSize, order: comparator.order)
            case \FileTreeRow.sortableModifiedDate:
                return KeyPathComparator(\FileItem.sortableModifiedDate, order: comparator.order)
            case \FileTreeRow.sortablePermissions:
                return KeyPathComparator(\FileItem.sortablePermissions, order: comparator.order)
            default:
                return KeyPathComparator(\FileItem.name, comparator: .localizedStandard, order: comparator.order)
            }
        }
        pane.sortOrder = mapped.isEmpty
            ? [KeyPathComparator(\FileItem.name, comparator: .localizedStandard)]
            : mapped
    }

    private func dragPayload(for item: FileItem) -> PaneDragPayload {
        if pane.selection.contains(item.id), !pane.selectedItems.isEmpty {
            return PaneDragPayload(sourceSide: pane.side, items: pane.selectedItems)
        }
        return PaneDragPayload(sourceSide: pane.side, items: [item])
    }

    private func transferMenuTitle(for targets: [FileItem]) -> String {
        let opposite = coordinator.oppositePane(to: pane.side)
        let actionKey: String
        if pane.mode.isRemote && !opposite.mode.isRemote {
            actionKey = "Download"
        } else if pane.mode.isLocal && opposite.mode.isRemote {
            actionKey = "Upload"
        } else {
            actionKey = "Copy"
        }

        if targets.count == 1, let first = targets.first {
            switch actionKey {
            case "Download":
                return String(localized: "Download \"\(first.name)\"")
            case "Upload":
                return String(localized: "Upload \"\(first.name)\"")
            default:
                return String(localized: "Copy \"\(first.name)\"")
            }
        }

        switch actionKey {
        case "Download":
            return String(localized: "Download \(targets.count) items")
        case "Upload":
            return String(localized: "Upload \(targets.count) items")
        default:
            return String(localized: "Copy \(targets.count) items")
        }
    }

    private func icon(for item: FileItem) -> NSImage {
        if pane.mode.isLocal {
            return NSWorkspace.shared.icon(forFile: item.path)
        }
        if item.isDirectory {
            return NSWorkspace.shared.icon(for: .folder)
        }
        let ext = (item.name as NSString).pathExtension
        if !ext.isEmpty, let type = UTType(filenameExtension: ext) {
            return NSWorkspace.shared.icon(for: type)
        }
        return NSWorkspace.shared.icon(for: .data)
    }
}

private struct DisableTableHorizontalScrollView: NSViewRepresentable {
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.coordinator = context.coordinator
        return view
    }

    func updateNSView(_ nsView: ProbeView, context: Context) {
        nsView.coordinator = context.coordinator
        DispatchQueue.main.async { [weak nsView] in
            nsView?.configureTableScrollIfNeeded()
        }
    }

    final class Coordinator: NSObject {
        weak var observedClipView: NSClipView?
        weak var observedTableView: NSTableView?
        private var isApplyingConstraints = false

        deinit {
            NotificationCenter.default.removeObserver(self)
        }

        func observe(clipView: NSClipView, scrollView: NSScrollView, tableView: NSTableView) {
            if observedClipView !== clipView || observedTableView !== tableView {
                NotificationCenter.default.removeObserver(self)
                observedClipView = clipView
                observedTableView = tableView
                clipView.postsFrameChangedNotifications = true
                clipView.postsBoundsChangedNotifications = true
                tableView.postsFrameChangedNotifications = true

                NotificationCenter.default.addObserver(
                    self,
                    selector: #selector(handleObservedChange(_:)),
                    name: NSView.frameDidChangeNotification,
                    object: clipView
                )
                NotificationCenter.default.addObserver(
                    self,
                    selector: #selector(handleObservedChange(_:)),
                    name: NSView.boundsDidChangeNotification,
                    object: clipView
                )
                NotificationCenter.default.addObserver(
                    self,
                    selector: #selector(handleObservedChange(_:)),
                    name: NSView.frameDidChangeNotification,
                    object: tableView
                )
            }
            applyConstraints(scrollView: scrollView, tableView: tableView)
        }

        @objc private func handleObservedChange(_ notification: Notification) {
            guard !isApplyingConstraints,
                  let clipView = observedClipView,
                  let scrollView = clipView.enclosingScrollView,
                  let tableView = observedTableView else {
                return
            }
            applyConstraints(scrollView: scrollView, tableView: tableView)
        }

        private func applyConstraints(scrollView: NSScrollView, tableView: NSTableView) {
            guard !isApplyingConstraints else { return }
            isApplyingConstraints = true
            defer { isApplyingConstraints = false }

            if scrollView.hasHorizontalScroller {
                scrollView.hasHorizontalScroller = false
            }
            if scrollView.horizontalScrollElasticity != .none {
                scrollView.horizontalScrollElasticity = .none
            }
            if tableView.columnAutoresizingStyle != .firstColumnOnlyAutoresizingStyle {
                tableView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
            }

            let availableWidth = scrollView.contentSize.width
            if availableWidth > 0, tableView.frame.width > availableWidth {
                let overflow = tableView.frame.width - availableWidth
                if let firstColumn = tableView.tableColumns.first {
                    let minWidth = max(firstColumn.minWidth, 80)
                    let targetWidth = max(minWidth, firstColumn.width - overflow)
                    if abs(firstColumn.width - targetWidth) > 0.5 {
                        firstColumn.width = targetWidth
                    }
                }
                tableView.sizeLastColumnToFit()
                if tableView.frame.width > availableWidth {
                    var frame = tableView.frame
                    frame.size.width = availableWidth
                    tableView.frame = frame
                }
            }

            let currentOrigin = scrollView.contentView.bounds.origin
            if currentOrigin.x != 0 {
                scrollView.contentView.setBoundsOrigin(NSPoint(x: 0, y: currentOrigin.y))
                scrollView.reflectScrolledClipView(scrollView.contentView)
            }
        }
    }

    final class ProbeView: NSView {
        weak var coordinator: Coordinator?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in
                self?.configureTableScrollIfNeeded()
            }
        }

        override func layout() {
            super.layout()
            configureTableScrollIfNeeded()
        }

        func configureTableScrollIfNeeded() {
            guard let coordinator else { return }
            var current: NSView? = superview
            for _ in 0..<8 {
                guard let container = current, !(container is NSSplitView) else { break }
                if let (scrollView, tableView) = findMatchingTableScrollView(in: container) {
                    coordinator.observe(clipView: scrollView.contentView, scrollView: scrollView, tableView: tableView)
                    return
                }
                current = container.superview
            }
        }

        private func findMatchingTableScrollView(in root: NSView) -> (NSScrollView, NSTableView)? {
            let probeCenter = convert(NSPoint(x: bounds.midX, y: bounds.midY), to: root)
            var queue: [NSView] = [root]
            var matches: [(NSScrollView, NSTableView, Bool)] = []
            while !queue.isEmpty {
                let node = queue.removeFirst()
                if node === self { continue }
                if let scrollView = node as? NSScrollView,
                   let tableView = scrollView.documentView as? NSTableView {
                    let scrollFrame = scrollView.convert(scrollView.bounds, to: root)
                    let overlaps = scrollFrame.contains(probeCenter) || abs(scrollFrame.width - bounds.width) < 4
                    matches.append((scrollView, tableView, overlaps))
                }
                queue.append(contentsOf: node.subviews)
            }
            if let overlapping = matches.first(where: { $0.2 }) {
                return (overlapping.0, overlapping.1)
            }
            if matches.count == 1 {
                return (matches[0].0, matches[0].1)
            }
            return nil
        }
    }
}

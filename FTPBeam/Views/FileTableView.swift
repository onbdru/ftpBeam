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
                    .width(min: 150, ideal: 240, max: .infinity)

                    TableColumn("Size", value: \.sortableSize) { row in
                        Text(row.item.isDirectory ? "·" : Self.byteFormatter.string(fromByteCount: row.item.size))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .width(min: 58, ideal: 72, max: 90)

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
                    .width(min: 95, ideal: 128, max: 170)

                    TableColumn("Permissions", value: \.sortablePermissions) { row in
                        Text(row.item.permissionsOctalString ?? "—")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    .width(min: 48, ideal: 56, max: 72)
                } rows: {
                    ForEach(displayedRows) { row in
                        TableRow(row)
                            .draggable(dragPayload(for: row.item))
                    }
                }
                .tableStyle(.bordered(alternatesRowBackgrounds: false))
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

                        Button("Permissions...") {
                            coordinator.activePaneSide = pane.side
                            pane.selection = selectedIDs
                            coordinator.fileInfoState = AppCoordinator.FileInfoState(
                                paneSide: pane.side,
                                items: targets,
                                isLocal: pane.mode.isLocal
                            )
                        }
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
                    }

                    if targets.count == 1 {
                        Button("Rename") {
                            coordinator.activePaneSide = pane.side
                            pane.selection = selectedIDs
                            coordinator.triggerRename(in: pane)
                        }
                    }

                    Divider()

                    Button("New Folder") {
                        coordinator.activePaneSide = pane.side
                        coordinator.triggerNewFolder()
                    }

                    Button("New File") {
                        coordinator.activePaneSide = pane.side
                        coordinator.triggerNewFile()
                    }

                    Button("Refresh") {
                        coordinator.activePaneSide = pane.side
                        Task { await pane.refresh() }
                    }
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

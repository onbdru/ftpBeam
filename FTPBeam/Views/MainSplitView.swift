import AppKit
import FTPBeamCore
import SwiftUI

struct MainSplitView: View {
    @Bindable var coordinator: AppCoordinator

    var body: some View {
        HSplitView {
            PaneView(
                pane: coordinator.leftPane,
                coordinator: coordinator,
                isActive: coordinator.activePaneSide == .left
            )
            .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)

            PaneView(
                pane: coordinator.rightPane,
                coordinator: coordinator,
                isActive: coordinator.activePaneSide == .right
            )
            .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .background(TitlebarTransferAccessory(queue: coordinator.transferQueue))
        .sheet(item: $coordinator.pendingHostChallenge) { pending in
            HostVerificationSheet(challenge: pending.challenge) { decision in
                coordinator.resolveHostChallenge(with: decision)
            }
        }
        .sheet(item: $coordinator.bookmarkEditorState) { editorState in
            BookmarkEditorSheet(
                existingBookmark: editorState.existingBookmark,
                initialPassword: editorState.initialPassword,
                initialPassphrase: editorState.initialPassphrase,
                defaultLocalPath: coordinator.settings.defaultLocalPath
            ) { bookmark, password, passphrase in
                Task {
                    await coordinator.saveBookmark(bookmark, password: password, passphrase: passphrase)
                }
            }
        }
        .sheet(item: $coordinator.newFolderState) { state in
            NewFolderSheet { folderName in
                Task {
                    await coordinator.pane(for: state.paneSide).createDirectory(named: folderName)
                    coordinator.showToast(String(localized: "Folder Created"))
                }
            }
        }
        .sheet(item: $coordinator.newFileState) { state in
            NewFileSheet { fileName in
                Task {
                    await coordinator.pane(for: state.paneSide).createEmptyFile(named: fileName)
                    coordinator.showToast(String(localized: "File Created"))
                }
            }
        }
        .sheet(
            item: Binding(
                get: { coordinator.transferQueue.pendingConflict },
                set: { coordinator.transferQueue.pendingConflict = $0 }
            )
        ) { pending in
            TransferConflictSheet(conflict: pending.conflict) { resolution in
                coordinator.transferQueue.resolveConflict(with: resolution)
            }
        }
        .sheet(item: $coordinator.renameState) { state in
            RenameSheet(currentName: state.item.name) { newName in
                Task {
                    await coordinator.pane(for: state.paneSide).renameItem(state.item, to: newName)
                }
            }
        }
        .sheet(item: $coordinator.fileInfoState) { infoState in
            FileInfoSheet(state: infoState) { mode, recursive in
                try await coordinator.pane(for: infoState.paneSide)
                    .setPermissions(mode, for: infoState.items, recursive: recursive)
                coordinator.showToast(String(localized: "Permissions Updated"))
            }
        }
        .sheet(item: $coordinator.errorDialogState) { errorState in
            ErrorDetailSheet(state: errorState)
        }
        .sheet(isPresented: $coordinator.showShortcutsSheet) {
            ShortcutsSheet()
        }
        .sheet(isPresented: $coordinator.showWebDAVSyncSheet) {
            WebDAVSyncSheet(coordinator: coordinator)
        }
        .overlay(alignment: .bottom) {
            if let toast = coordinator.toast {
                HStack(spacing: 8) {
                    Image(systemName: toast.icon)
                        .foregroundStyle(Color.accentColor)
                    Text(toast.text)
                        .font(.callout.weight(.medium))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(
                    Capsule()
                        .stroke(Color.primary.opacity(0.1), lineWidth: 0.5)
                )
                .shadow(color: Color.black.opacity(0.14), radius: 10, y: 4)
                .padding(.bottom, 34)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.2), value: coordinator.toast)
        .alert(
            "Delete Confirmation",
            isPresented: Binding(
                get: { coordinator.deleteConfirmationState != nil },
                set: { if !$0 { coordinator.deleteConfirmationState = nil } }
            ),
            presenting: coordinator.deleteConfirmationState
        ) { state in
            Button("Cancel", role: .cancel) {
                coordinator.deleteConfirmationState = nil
            }
            Button("Delete", role: .destructive) {
                let targetPane = coordinator.pane(for: state.paneSide)
                let items = state.items
                coordinator.deleteConfirmationState = nil
                Task {
                    await targetPane.deleteItems(items)
                }
            }
        } message: { state in
            Text("Delete \(state.items.count) selected item(s)? This action cannot be undone.")
        }
        .alert(
            "Error",
            isPresented: Binding(
                get: { coordinator.globalErrorMessage != nil },
                set: { if !$0 { coordinator.globalErrorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {
                coordinator.globalErrorMessage = nil
            }
        } message: {
            Text(coordinator.globalErrorMessage ?? "")
        }
    }
}

private struct TransferQueueTitlebarButton: View {
    @Bindable var queue: TransferQueueController
    @State private var showQueuePopover = false
    @State private var isHovering = false
    @State private var pulsePhase = false
    @State private var spinPhase = false

    var body: some View {
        Button {
            showQueuePopover.toggle()
        } label: {
            Group {
                if queue.hasActiveTransfers {
                    ZStack {
                        Circle()
                            .stroke(Color.accentColor.opacity(0.24), lineWidth: 1.75)
                            .frame(width: 17, height: 17)

                        if queue.overallProgress <= 0.01 {
                            Circle()
                                .trim(from: 0, to: 0.28)
                                .stroke(
                                    Color.accentColor,
                                    style: StrokeStyle(lineWidth: 1.75, lineCap: .round)
                                )
                                .frame(width: 17, height: 17)
                                .rotationEffect(.degrees(spinPhase ? 270 : -90))
                        } else {
                            Circle()
                                .trim(from: 0, to: max(0.08, queue.overallProgress))
                                .stroke(
                                    Color.accentColor,
                                    style: StrokeStyle(lineWidth: 1.75, lineCap: .round)
                                )
                                .frame(width: 17, height: 17)
                                .rotationEffect(.degrees(-90))
                                .animation(.linear(duration: 0.2), value: queue.overallProgress)
                        }

                        Image(systemName: "arrow.up.arrow.down")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(Color.accentColor)
                            .offset(y: pulsePhase ? -1.2 : 1.2)
                            .symbolEffect(.pulse, options: .repeating, isActive: true)
                    }
                } else {
                    Image(systemName: "arrow.up.arrow.down.circle")
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 26, height: 22)
            .background(
                isHovering ? Color.primary.opacity(0.08) : Color.clear,
                in: RoundedRectangle(cornerRadius: 5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help("Transfer Queue")
        .onChange(of: queue.hasActiveTransfers, initial: true) { _, isActive in
            if isActive {
                withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true)) {
                    pulsePhase = true
                }
                withAnimation(.linear(duration: 1.0).repeatForever(autoreverses: false)) {
                    spinPhase = true
                }
            } else {
                withAnimation(.default) {
                    pulsePhase = false
                    spinPhase = false
                }
            }
        }
        .popover(isPresented: $showQueuePopover, arrowEdge: .bottom) {
            TransferQueuePopover(queue: queue)
        }
    }
}

private final class TransferTitlebarAccessoryViewController: NSTitlebarAccessoryViewController {
    private let queue: TransferQueueController

    init(queue: TransferQueueController) {
        self.queue = queue
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let hostingView = NSHostingView(
            rootView: TransferQueueTitlebarButton(queue: queue)
                .padding(.trailing, 8)
        )
        hostingView.frame = NSRect(x: 0, y: 0, width: 34, height: 28)
        self.view = hostingView
    }
}

private struct TitlebarTransferAccessory: NSViewRepresentable {
    let queue: TransferQueueController

    final class InstallerView: NSView {
        var queue: TransferQueueController

        init(queue: TransferQueueController) {
            self.queue = queue
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            if !window.titlebarAccessoryViewControllers.contains(where: { $0 is TransferTitlebarAccessoryViewController }) {
                let controller = TransferTitlebarAccessoryViewController(queue: queue)
                controller.layoutAttribute = .trailing
                window.addTitlebarAccessoryViewController(controller)
            }
        }
    }

    func makeNSView(context: Context) -> InstallerView {
        InstallerView(queue: queue)
    }

    func updateNSView(_ nsView: InstallerView, context: Context) {
        nsView.queue = queue
    }
}

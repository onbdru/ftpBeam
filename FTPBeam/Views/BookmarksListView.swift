import AppKit
import FTPBeamCore
import SwiftUI

struct BookmarksListView: View {
    enum SectionTab: String, CaseIterable, Identifiable {
        case servers
        case quickConnect

        var id: String { rawValue }
    }

    @Bindable var pane: PaneViewModel
    @Bindable var coordinator: AppCoordinator
    @Binding var activeTab: SectionTab

    @State private var selectedBookmarkID: Bookmark.ID?

    // Quick Connect form state
    @State private var qcProtocol: ProtocolType = .sftp
    @State private var qcHost: String = ""
    @State private var qcPortText: String = String(ProtocolType.sftp.defaultPort)
    @State private var qcUsername: String = ""
    @State private var qcAuthMethod: AuthMethod = .password
    @State private var qcPassword: String = ""
    @State private var qcSSHKeyPath: String = ""
    @State private var qcPassphrase: String = ""
    @State private var qcRemotePath: String = "/"
    @State private var qcLocalPath: String = ""

    private var selectedBookmark: Bookmark? {
        coordinator.bookmarks.first { $0.id == selectedBookmarkID }
    }

    private var canQuickConnect: Bool {
        !qcHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch activeTab {
                case .servers:
                    serversContent
                case .quickConnect:
                    quickConnectForm
                }
            }
            .animation(.snappy(duration: 0.18), value: activeTab)

            if activeTab == .servers {
                Divider()
                serversBottomBar
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
        .onAppear {
            if qcLocalPath.isEmpty {
                qcLocalPath = defaultQuickConnectLocalPath()
            }
        }
        .onChange(of: activeTab) { _, newTab in
            if newTab == .quickConnect, qcLocalPath.isEmpty {
                qcLocalPath = defaultQuickConnectLocalPath()
            }
        }
    }

    @ViewBuilder
    private var serversContent: some View {
        if coordinator.bookmarks.isEmpty {
            ContentUnavailableView {
                Label("No Bookmarks", systemImage: "bookmark")
            } description: {
                Text("Add a server connection to get started.")
            } actions: {
                Button {
                    coordinator.presentAddBookmark()
                } label: {
                    Label("Add Bookmark", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List(coordinator.bookmarks, selection: $selectedBookmarkID) { bookmark in
                HStack(spacing: 8) {
                    Image(systemName: iconName(for: bookmark.protocolType))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 18, height: 18)

                    Text(bookmark.name)
                        .font(.body)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 8)

                    Text("\(bookmark.host):\(bookmark.port)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Text(shortBadge(for: bookmark.protocolType))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(.quaternary, in: Capsule())
                }
                .padding(.vertical, 2)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    coordinator.activePaneSide = pane.side
                    Task { await coordinator.connectBookmark(bookmark, in: pane) }
                }
                .onTapGesture(count: 1) {
                    selectedBookmarkID = bookmark.id
                    coordinator.activePaneSide = pane.side
                }
                .contextMenu {
                    Button("Connect") {
                        coordinator.activePaneSide = pane.side
                        Task { await coordinator.connectBookmark(bookmark, in: pane) }
                    }
                    Divider()
                    Button("Edit") {
                        coordinator.presentEditBookmark(bookmark)
                    }
                    Button("Duplicate") {
                        Task { await coordinator.duplicateBookmark(bookmark) }
                    }
                    Divider()
                    Button("Delete", role: .destructive) {
                        Task { await coordinator.deleteBookmark(bookmark) }
                    }
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: false))
        }
    }

    private var serversBottomBar: some View {
        HStack(spacing: 10) {
            Button {
                coordinator.activePaneSide = pane.side
                coordinator.presentAddBookmark()
            } label: {
                Image(systemName: "plus")
            }
            .buttonStyle(.borderless)
            .help("Add Bookmark")

            Button {
                if let bookmark = selectedBookmark {
                    coordinator.presentEditBookmark(bookmark)
                }
            } label: {
                Image(systemName: "pencil")
            }
            .buttonStyle(.borderless)
            .disabled(selectedBookmark == nil)
            .help("Edit")

            Spacer()

            Menu {
                if let bookmark = selectedBookmark {
                    Button("Connect") {
                        coordinator.activePaneSide = pane.side
                        Task { await coordinator.connectBookmark(bookmark, in: pane) }
                    }
                    Button("Duplicate") {
                        Task { await coordinator.duplicateBookmark(bookmark) }
                    }
                    Button("Delete", role: .destructive) {
                        Task { await coordinator.deleteBookmark(bookmark) }
                    }
                    Divider()
                }
                Button("Import JSON") {
                    coordinator.importBookmarks()
                }
                Button("Export JSON") {
                    coordinator.exportBookmarks()
                }
                .disabled(coordinator.bookmarks.isEmpty)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Actions")
        }
        .font(.system(size: 12))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.ultraThinMaterial)
    }

    private var quickConnectForm: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Form {
                    Picker("Protocol", selection: $qcProtocol) {
                        ForEach(ProtocolType.allCases, id: \.self) { proto in
                            Text(proto.displayName).tag(proto)
                        }
                    }
                    .onChange(of: qcProtocol) { oldProto, newProto in
                        if Int(qcPortText) == oldProto.defaultPort || qcPortText.isEmpty {
                            qcPortText = String(newProto.defaultPort)
                        }
                        if newProto != .sftp {
                            qcAuthMethod = .password
                        }
                    }

                    HStack(spacing: 8) {
                        TextField("Host", text: $qcHost)
                        Text("Port")
                            .foregroundStyle(.secondary)
                            .fixedSize()
                        TextField("", text: $qcPortText)
                            .labelsHidden()
                            .frame(width: 56)
                    }

                    TextField("Username", text: $qcUsername)

                    if qcProtocol == .sftp {
                        Picker("Authentication", selection: $qcAuthMethod) {
                            Text("Password").tag(AuthMethod.password)
                            Text("SSH Key").tag(AuthMethod.sshKey)
                        }
                        .pickerStyle(.segmented)
                    }

                    if qcProtocol != .sftp || qcAuthMethod == .password {
                        SecureField("Password", text: $qcPassword)
                    } else {
                        HStack {
                            TextField("SSH Key", text: $qcSSHKeyPath)
                            Button("Choose Key...") {
                                chooseSSHKeyFile()
                            }
                        }
                        SecureField("Passphrase", text: $qcPassphrase)
                    }

                    TextField("Remote Path", text: $qcRemotePath)

                    HStack {
                        TextField("Local Path", text: $qcLocalPath)
                        Button("Choose...") {
                            chooseLocalDirectory()
                        }
                    }
                }
                .formStyle(.grouped)

                HStack {
                    Button("Save as Bookmark") {
                        let bookmark = makeQuickConnectBookmark()
                        let passwordToSave = qcPassword
                        let passphraseToSave = qcPassphrase
                        coordinator.activePaneSide = pane.side
                        Task {
                            await coordinator.saveBookmark(
                                bookmark,
                                password: passwordToSave,
                                passphrase: passphraseToSave
                            )
                            activeTab = .servers
                            selectedBookmarkID = bookmark.id
                        }
                    }
                    .disabled(!canQuickConnect)

                    Spacer()

                    Button("Connect") {
                        let bookmark = makeQuickConnectBookmark()
                        let creds = ConnectionCredentials(
                            password: qcPassword.isEmpty ? nil : qcPassword,
                            passphrase: qcPassphrase.isEmpty ? nil : qcPassphrase
                        )
                        coordinator.activePaneSide = pane.side
                        Task {
                            await coordinator.connect(
                                bookmark: bookmark,
                                credentials: creds,
                                in: pane
                            )
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!canQuickConnect)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onSubmit {
            guard canQuickConnect else { return }
            let bookmark = makeQuickConnectBookmark()
            let creds = ConnectionCredentials(
                password: qcPassword.isEmpty ? nil : qcPassword,
                passphrase: qcPassphrase.isEmpty ? nil : qcPassphrase
            )
            coordinator.activePaneSide = pane.side
            Task {
                await coordinator.connect(bookmark: bookmark, credentials: creds, in: pane)
            }
        }
    }

    private func makeQuickConnectBookmark() -> Bookmark {
        let trimmedHost = qcHost.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedUser = qcUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsedPort = Int(qcPortText) ?? qcProtocol.defaultPort
        let displayName = trimmedUser.isEmpty ? trimmedHost : "\(trimmedUser)@\(trimmedHost)"
        let resolvedRemotePath = qcRemotePath.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedLocalPath = qcLocalPath.trimmingCharacters(in: .whitespacesAndNewlines)

        return Bookmark(
            name: displayName,
            protocolType: qcProtocol,
            host: trimmedHost,
            port: parsedPort,
            username: trimmedUser,
            authMethod: qcProtocol == .sftp ? qcAuthMethod : .password,
            sshKeyPath: (qcProtocol == .sftp && qcAuthMethod == .sshKey && !qcSSHKeyPath.isEmpty) ? qcSSHKeyPath : nil,
            remotePath: resolvedRemotePath.isEmpty ? "/" : resolvedRemotePath,
            localPath: resolvedLocalPath.isEmpty ? defaultQuickConnectLocalPath() : resolvedLocalPath
        )
    }

    private func defaultQuickConnectLocalPath() -> String {
        let opposite = coordinator.oppositePane(to: pane.side)
        if opposite.mode.isLocal, !opposite.mode.currentPath.isEmpty {
            return opposite.mode.currentPath
        }
        let configured = coordinator.settings.defaultLocalPath.trimmingCharacters(in: .whitespacesAndNewlines)
        return configured.isEmpty ? FileManager.default.homeDirectoryForCurrentUser.path : configured
    }

    private func chooseLocalDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        let current = qcLocalPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !current.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: (current as NSString).expandingTildeInPath, isDirectory: true)
        }
        if panel.runModal() == .OK, let url = panel.url {
            qcLocalPath = url.path
        }
    }

    private func chooseSSHKeyFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.showsHiddenFiles = true
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh")
        if panel.runModal() == .OK, let url = panel.url {
            qcSSHKeyPath = url.path
        }
    }

    private func iconName(for protocolType: ProtocolType) -> String {
        switch protocolType {
        case .sftp:
            return "lock.shield"
        case .ftp:
            return "server.rack"
        case .ftpsExplicit, .ftpsImplicit:
            return "lock.rectangle"
        }
    }

    private func shortBadge(for protocolType: ProtocolType) -> String {
        switch protocolType {
        case .sftp: return "SFTP"
        case .ftp: return "FTP"
        case .ftpsExplicit: return "FTPS"
        case .ftpsImplicit: return "FTPS-I"
        }
    }
}

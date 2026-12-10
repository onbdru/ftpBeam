import AppKit
import FTPBeamCore
import SwiftUI

struct BookmarkEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    let existingBookmark: Bookmark?
    let onSave: (Bookmark, String, String) -> Void

    @State private var name: String
    @State private var protocolType: ProtocolType
    @State private var host: String
    @State private var portText: String
    @State private var username: String
    @State private var authMethod: AuthMethod
    @State private var password: String
    @State private var sshKeyPath: String
    @State private var passphrase: String
    @State private var remotePath: String
    @State private var localPath: String

    init(
        existingBookmark: Bookmark?,
        initialPassword: String,
        initialPassphrase: String,
        defaultLocalPath: String = FileManager.default.homeDirectoryForCurrentUser.path,
        onSave: @escaping (Bookmark, String, String) -> Void
    ) {
        self.existingBookmark = existingBookmark
        self.onSave = onSave

        let defaultProto = existingBookmark?.protocolType ?? .sftp
        let trimmedDefault = defaultLocalPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackLocalPath = trimmedDefault.isEmpty
            ? FileManager.default.homeDirectoryForCurrentUser.path
            : trimmedDefault
        _name = State(initialValue: existingBookmark?.name ?? "")
        _protocolType = State(initialValue: defaultProto)
        _host = State(initialValue: existingBookmark?.host ?? "")
        _portText = State(initialValue: String(existingBookmark?.port ?? defaultProto.defaultPort))
        _username = State(initialValue: existingBookmark?.username ?? "")
        _authMethod = State(initialValue: existingBookmark?.authMethod ?? .password)
        _password = State(initialValue: initialPassword)
        _sshKeyPath = State(initialValue: existingBookmark?.sshKeyPath ?? "")
        _passphrase = State(initialValue: initialPassphrase)
        _remotePath = State(initialValue: existingBookmark?.remotePath ?? "/")
        _localPath = State(
            initialValue: existingBookmark?.localPath ?? fallbackLocalPath
        )
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty
            && !host.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(existingBookmark == nil ? "Add Bookmark" : "Edit Bookmark")
                .font(.headline)
                .padding(.top, 16)

            Form {
                TextField("Name", text: $name)

                Picker("Protocol", selection: $protocolType) {
                    ForEach(ProtocolType.allCases, id: \.self) { proto in
                        Text(proto.displayName).tag(proto)
                    }
                }
                .onChange(of: protocolType) { oldProto, newProto in
                    if Int(portText) == oldProto.defaultPort || portText.isEmpty {
                        portText = String(newProto.defaultPort)
                    }
                    if newProto != .sftp {
                        authMethod = .password
                    }
                }

                HStack(spacing: 8) {
                    TextField("Host", text: $host)
                    Text("Port")
                        .foregroundStyle(.secondary)
                        .fixedSize()
                    TextField("", text: $portText)
                        .labelsHidden()
                        .frame(width: 56)
                }

                TextField("Username", text: $username)

                if protocolType == .sftp {
                    Picker("Authentication", selection: $authMethod) {
                        Text("Password").tag(AuthMethod.password)
                        Text("SSH Key").tag(AuthMethod.sshKey)
                    }
                    .pickerStyle(.segmented)
                }

                if protocolType != .sftp || authMethod == .password {
                    SecureField("Password", text: $password)
                } else {
                    HStack {
                        TextField("SSH Key", text: $sshKeyPath)
                        Button("Choose Key...") {
                            chooseSSHKeyFile()
                        }
                    }
                    SecureField("Passphrase", text: $passphrase)
                }

                TextField("Remote Path", text: $remotePath)

                HStack {
                    TextField("Local Path", text: $localPath)
                    Button("Choose...") {
                        chooseLocalDirectory()
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Button("Cancel", role: .cancel) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button("Save") {
                    let parsedPort = Int(portText) ?? protocolType.defaultPort
                    let bookmark = Bookmark(
                        id: existingBookmark?.id ?? UUID(),
                        name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                        protocolType: protocolType,
                        host: host.trimmingCharacters(in: .whitespacesAndNewlines),
                        port: parsedPort,
                        username: username.trimmingCharacters(in: .whitespacesAndNewlines),
                        authMethod: protocolType == .sftp ? authMethod : .password,
                        sshKeyPath: (protocolType == .sftp && authMethod == .sshKey && !sshKeyPath.isEmpty) ? sshKeyPath : nil,
                        remotePath: remotePath.isEmpty ? "/" : remotePath,
                        localPath: localPath.isEmpty ? FileManager.default.homeDirectoryForCurrentUser.path : localPath
                    )
                    onSave(bookmark, password, passphrase)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
            }
            .padding()
        }
        .frame(width: 460)
    }

    private func chooseSSHKeyFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.showsHiddenFiles = true
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh")
        if panel.runModal() == .OK, let url = panel.url {
            sshKeyPath = url.path
        }
    }

    private func chooseLocalDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            localPath = url.path
        }
    }
}

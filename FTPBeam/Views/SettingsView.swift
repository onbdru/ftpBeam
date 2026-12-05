import AppKit
import FTPBeamCore
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Bindable var coordinator: AppCoordinator

    var body: some View {
        TabView {
            GeneralSettingsTab(settings: coordinator.settings)
                .tabItem {
                    Label("General", systemImage: "gearshape")
                }

            EditorsSettingsTab(settings: coordinator.settings)
                .tabItem {
                    Label("Editors", systemImage: "pencil.and.outline")
                }

            TransfersSettingsTab(settings: coordinator.settings)
                .tabItem {
                    Label("Transfers", systemImage: "arrow.up.arrow.down")
                }

            SyncSettingsTab(coordinator: coordinator, settings: coordinator.settings)
                .tabItem {
                    Label("Sync", systemImage: "arrow.triangle.2.circlepath.circle")
                }
        }
        .frame(width: 520, height: 390)
    }
}

private struct GeneralSettingsTab: View {
    @Bindable var settings: AppSettings

    var body: some View {
        Form {
            Picker("Default Pane Layout", selection: $settings.localPaneOnLeft) {
                Text("Bookmarks Left / Local Right").tag(false)
                Text("Local Left / Bookmarks Right").tag(true)
            }

            HStack {
                TextField("Default Local Folder", text: $settings.defaultLocalPath)
                Button("Choose...") {
                    chooseFolder()
                }
            }

            Toggle("Show hidden files", isOn: $settings.showHiddenFiles)

            Picker("Interface Language", selection: $settings.interfaceLanguage) {
                Text("System Default").tag("system")
                Text("English").tag("en")
                Text("Русский").tag("ru")
            }

            Text("Language changes take full effect after restarting FTP Beam.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        .padding(.vertical, 4)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.directoryURL = URL(fileURLWithPath: settings.defaultLocalPath)
        if panel.runModal() == .OK, let url = panel.url {
            settings.defaultLocalPath = url.path
        }
    }
}

private struct EditorsSettingsTab: View {
    @Bindable var settings: AppSettings

    private static let knownEditorPaths: [(name: String, path: String)] = [
        ("Visual Studio Code", "/Applications/Visual Studio Code.app"),
        ("Cursor", "/Applications/Cursor.app"),
        ("Sublime Text", "/Applications/Sublime Text.app"),
        ("Xcode", "/Applications/Xcode.app"),
        ("TextEdit", "/System/Applications/TextEdit.app")
    ]

    private var availableEditors: [(name: String, path: String)] {
        Self.knownEditorPaths.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    var body: some View {
        Form {
            Picker("Default Editor", selection: $settings.defaultEditorAppPath) {
                Text("System Default").tag("")
                ForEach(availableEditors, id: \.path) { editor in
                    Text(editor.name).tag(editor.path)
                }
                if !settings.defaultEditorAppPath.isEmpty,
                   !availableEditors.contains(where: { $0.path == settings.defaultEditorAppPath }) {
                    Text(URL(fileURLWithPath: settings.defaultEditorAppPath).deletingPathExtension().lastPathComponent)
                        .tag(settings.defaultEditorAppPath)
                }
            }

            HStack {
                Spacer()
                Button("Choose App...") {
                    chooseEditorApp()
                }
            }

            Toggle("Automatically upload file when saved", isOn: $settings.autoUploadOnSave)
        }
        .formStyle(.grouped)
        .padding(.vertical, 4)
    }

    private func chooseEditorApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        if panel.runModal() == .OK, let url = panel.url {
            settings.defaultEditorAppPath = url.path
        }
    }
}

private struct TransfersSettingsTab: View {
    @Bindable var settings: AppSettings

    var body: some View {
        Form {
            Picker("When a file exists", selection: $settings.fileConflictPolicy) {
                Text("Ask me what to do").tag(FileConflictPolicy.ask)
                Text("Overwrite").tag(FileConflictPolicy.overwrite)
                Text("Keep Both").tag(FileConflictPolicy.keepBoth)
                Text("Skip").tag(FileConflictPolicy.skip)
            }

            Picker("When a folder exists", selection: $settings.folderConflictPolicy) {
                Text("Ask me what to do").tag(FolderConflictPolicy.ask)
                Text("Merge the existing folder").tag(FolderConflictPolicy.merge)
                Text("Replace the existing folder").tag(FolderConflictPolicy.replace)
                Text("Keep both folders").tag(FolderConflictPolicy.keepBoth)
                Text("Skip the folder").tag(FolderConflictPolicy.skip)
            }

            Stepper(value: $settings.maxConcurrentTransfers, in: 1...5) {
                LabeledContent("Simultaneous transfers") {
                    Text("\(settings.maxConcurrentTransfers)")
                        .monospacedDigit()
                }
            }

            Toggle("Play sound when complete", isOn: $settings.playCompletionSound)

            if settings.playCompletionSound {
                Picker("Completion Sound", selection: $settings.completionSoundName) {
                    ForEach(AppSettings.systemSoundNames, id: \.self) { sound in
                        Text(sound).tag(sound)
                    }
                }
                .onChange(of: settings.completionSoundName) { _, newValue in
                    settings.playSound(named: newValue)
                }
            }

            Picker("Remove completed items", selection: $settings.autoClearCompletedTransfers) {
                Text("Manually").tag(false)
                Text("Upon completion").tag(true)
            }
        }
        .formStyle(.grouped)
        .padding(.vertical, 4)
    }
}

private struct SyncSettingsTab: View {
    @Bindable var coordinator: AppCoordinator
    @Bindable var settings: AppSettings
    @State private var passwordInput = ""
    @State private var isTesting = false
    @State private var testStatusMessage: String?
    @State private var testSucceeded = false

    var body: some View {
        Form {
            Section("WebDAV") {
                TextField("WebDAV URL", text: $settings.webDAVURL, prompt: Text("https://webdav.yandex.ru"))
                TextField("Username", text: $settings.webDAVUsername)
                SecureField("Password", text: $passwordInput)
                    .onChange(of: passwordInput) { _, newValue in
                        coordinator.saveWebDAVPassword(newValue)
                    }
                TextField("Folder Name", text: $settings.webDAVFolderName)

                HStack {
                    Button("Test Connection") {
                        runConnectionTest()
                    }
                    .disabled(isTesting || settings.webDAVURL.isEmpty)

                    if isTesting {
                        ProgressView()
                            .controlSize(.small)
                    } else if let testStatusMessage {
                        Label(
                            testStatusMessage,
                            systemImage: testSucceeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                        )
                        .font(.caption)
                        .foregroundStyle(testSucceeded ? .green : .red)
                        .lineLimit(1)
                    }

                    Spacer()

                    Button("Sync Now") {
                        coordinator.showWebDAVSyncSheet = true
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(settings.webDAVURL.isEmpty)
                }

                if let lastSync = settings.lastSyncDate {
                    LabeledContent("Last Sync") {
                        Text(lastSync.formatted(date: .abbreviated, time: .shortened))
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("Local Backup") {
                HStack {
                    Button("Import JSON") {
                        coordinator.importBookmarks()
                    }
                    Spacer()
                    Button("Export JSON") {
                        coordinator.exportBookmarks()
                    }
                    .disabled(coordinator.bookmarks.isEmpty)
                }
            }
        }
        .formStyle(.grouped)
        .padding(.vertical, 4)
        .onAppear {
            passwordInput = coordinator.loadWebDAVPassword()
        }
    }

    private func runConnectionTest() {
        isTesting = true
        testStatusMessage = nil
        Task {
            do {
                try await coordinator.testWebDAVConnection(passwordOverride: passwordInput)
                isTesting = false
                testSucceeded = true
                testStatusMessage = String(localized: "Connection Successful")
            } catch {
                isTesting = false
                testSucceeded = false
                testStatusMessage = error.localizedDescription
            }
        }
    }
}

import AppKit
import FTPBeamCore
import SwiftUI
import UniformTypeIdentifiers

struct NewFolderSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var folderName = ""
    let onCreate: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("New Folder")
                .font(.headline)

            TextField("Folder Name", text: $folderName)
                .textFieldStyle(.roundedBorder)

            HStack {
                Button("Cancel", role: .cancel) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button("Create") {
                    onCreate(folderName)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(folderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 340)
    }
}

struct NewFileSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var fileName = ""
    let onCreate: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("New File")
                .font(.headline)

            TextField("File Name", text: $fileName)
                .textFieldStyle(.roundedBorder)

            HStack {
                Button("Cancel", role: .cancel) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button("Create") {
                    onCreate(fileName)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(fileName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 340)
    }
}

struct RenameSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var newName: String
    let currentName: String
    let onRename: (String) -> Void

    init(currentName: String, onRename: @escaping (String) -> Void) {
        self.currentName = currentName
        self.onRename = onRename
        _newName = State(initialValue: currentName)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Rename")
                .font(.headline)

            TextField("New Name", text: $newName)
                .textFieldStyle(.roundedBorder)

            HStack {
                Button("Cancel", role: .cancel) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button("Save") {
                    onRename(newName)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || newName == currentName)
            }
        }
        .padding(20)
        .frame(width: 340)
    }
}

struct FileInfoSheet: View {
    @Environment(\.dismiss) private var dismiss

    let state: AppCoordinator.FileInfoState
    let onApplyPermissions: (UInt16, Bool) async throws -> Void

    @State private var mode: UInt16
    @State private var octalText: String
    @State private var applyRecursively = false
    @State private var isApplying = false
    @State private var errorMessage: String?

    private static let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    init(
        state: AppCoordinator.FileInfoState,
        onApplyPermissions: @escaping (UInt16, Bool) async throws -> Void
    ) {
        self.state = state
        self.onApplyPermissions = onApplyPermissions
        let initialMode: UInt16 = state.items.first?.permissions ?? (state.items.first?.isDirectory == true ? 0o755 : 0o644)
        let masked = initialMode & 0o777
        _mode = State(initialValue: masked)
        _octalText = State(initialValue: String(format: "%03o", masked))
    }

    private var singleItem: FileItem? {
        state.items.count == 1 ? state.items.first : nil
    }

    private var hasDirectory: Bool {
        state.items.contains(where: \.isDirectory)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(nsImage: iconImage)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 40, height: 40)

                VStack(alignment: .leading, spacing: 2) {
                    if let item = singleItem {
                        Text(item.name)
                            .font(.headline)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(itemKindText(for: item))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("\(state.items.count) items")
                            .font(.headline)
                        Text("Permissions")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if let item = singleItem {
                Divider()

                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                    GridRow {
                        Text("Path")
                            .foregroundStyle(.secondary)
                        Text(item.path)
                            .textSelection(.enabled)
                            .lineLimit(3)
                    }

                    GridRow {
                        Text("Size")
                            .foregroundStyle(.secondary)
                        Text(item.isDirectory ? "—" : Self.byteFormatter.string(fromByteCount: item.size))
                    }

                    if let modified = item.modifiedDate {
                        GridRow {
                            Text("Modified")
                                .foregroundStyle(.secondary)
                            Text(modified.formatted(date: .long, time: .shortened))
                        }
                    }

                    if let owner = item.owner {
                        GridRow {
                            Text("Owner")
                                .foregroundStyle(.secondary)
                            Text(owner)
                        }
                    }

                    if let group = item.group {
                        GridRow {
                            Text("Group")
                                .foregroundStyle(.secondary)
                            Text(group)
                        }
                    }
                }
                .font(.callout)
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Permissions")
                        .font(.headline)
                    Spacer()
                    Text(symbolicString(for: mode))
                        .font(.callout.monospaced())
                        .foregroundStyle(.secondary)
                }

                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 8) {
                    GridRow {
                        Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                        Text("Read").font(.caption).foregroundStyle(.secondary)
                        Text("Write").font(.caption).foregroundStyle(.secondary)
                        Text("Execute").font(.caption).foregroundStyle(.secondary)
                    }

                    permissionRow(title: "Owner", readBit: 0o400, writeBit: 0o200, execBit: 0o100)
                    permissionRow(title: "Group", readBit: 0o040, writeBit: 0o020, execBit: 0o010)
                    permissionRow(title: "Others", readBit: 0o004, writeBit: 0o002, execBit: 0o001)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))

                HStack(spacing: 12) {
                    Text("Octal")
                        .foregroundStyle(.secondary)
                    TextField("755", text: $octalText)
                        .textFieldStyle(.roundedBorder)
                        .font(.body.monospaced())
                        .frame(width: 74)
                        .onChange(of: octalText) { _, newValue in
                            let filtered = newValue.filter { "01234567".contains($0) }
                            if filtered != newValue {
                                octalText = String(filtered.prefix(4))
                                return
                            }
                            if let parsed = UInt16(filtered, radix: 8), parsed <= 0o7777 {
                                mode = parsed & 0o777
                            }
                        }

                    Spacer()

                    if hasDirectory {
                        Toggle("Apply recursively", isOn: $applyRecursively)
                    }
                }
            }

            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Button("Close", role: .cancel) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                if isApplying {
                    ProgressView()
                        .controlSize(.small)
                        .padding(.trailing, 6)
                }

                Button("Apply") {
                    applyChanges()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(isApplying || UInt16(octalText, radix: 8) == nil)
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    private func permissionRow(title: LocalizedStringKey, readBit: UInt16, writeBit: UInt16, execBit: UInt16) -> some View {
        GridRow {
            Text(title)
                .font(.callout)
                .frame(width: 68, alignment: .leading)
            Toggle("", isOn: bitBinding(readBit))
                .labelsHidden()
            Toggle("", isOn: bitBinding(writeBit))
                .labelsHidden()
            Toggle("", isOn: bitBinding(execBit))
                .labelsHidden()
        }
    }

    private func bitBinding(_ bit: UInt16) -> Binding<Bool> {
        Binding(
            get: { (mode & bit) != 0 },
            set: { enabled in
                if enabled {
                    mode |= bit
                } else {
                    mode &= ~bit
                }
                octalText = String(format: "%03o", mode)
            }
        )
    }

    private func symbolicString(for value: UInt16) -> String {
        let masks: [(UInt16, Character)] = [
            (0o400, "r"), (0o200, "w"), (0o100, "x"),
            (0o040, "r"), (0o020, "w"), (0o010, "x"),
            (0o004, "r"), (0o002, "w"), (0o001, "x")
        ]
        return String(masks.map { (value & $0.0) != 0 ? $0.1 : "-" })
    }

    private func applyChanges() {
        let targetMode = UInt16(octalText, radix: 8) ?? mode
        isApplying = true
        errorMessage = nil
        Task {
            do {
                try await onApplyPermissions(targetMode, applyRecursively)
                isApplying = false
                dismiss()
            } catch {
                isApplying = false
                errorMessage = error.localizedDescription
            }
        }
    }

    private func itemKindText(for item: FileItem) -> LocalizedStringKey {
        if item.isSymlink { return "Symbolic Link" }
        if item.isDirectory { return "Folder" }
        return "File"
    }

    private var iconImage: NSImage {
        guard let item = singleItem else {
            return NSWorkspace.shared.icon(for: hasDirectory ? .folder : .data)
        }
        if state.isLocal {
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

struct ErrorDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    let state: AppCoordinator.ErrorDialogState

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(.orange)

                VStack(alignment: .leading, spacing: 4) {
                    Text(state.title)
                        .font(.headline)
                    if let subtitle = state.subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            ScrollView {
                Text(state.message)
                    .font(.body)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
            .frame(minHeight: 72, maxHeight: 180)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
            )

            HStack {
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(state.message, forType: .string)
                }

                Spacer()

                Button("OK") {
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 460)
    }
}

struct ShortcutsSheet: View {
    @Environment(\.dismiss) private var dismiss

    private let rows: [(title: LocalizedStringKey, keys: [String])] = [
        ("Refresh", ["⌘", "R"]),
        ("New Folder", ["⇧", "⌘", "N"]),
        ("Show Hidden Files", ["⇧", "⌘", "."]),
        ("Get Info", ["⌘", "I"]),
        ("Copy Path", ["⌥", "⌘", "C"]),
        ("Search", ["⌘", "F"]),
        ("Delete", ["⌘", "⌫"]),
        ("Rename / Open Folder", ["↩"]),
        ("Keyboard Shortcuts", ["⌘", "/"])
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "keyboard")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                Text("Keyboard Shortcuts")
                    .font(.headline)
            }

            Divider()

            VStack(spacing: 8) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack {
                        Text(row.title)
                            .font(.callout)
                        Spacer()
                        HStack(spacing: 4) {
                            ForEach(row.keys, id: \.self) { key in
                                KeyCapView(label: key)
                            }
                        }
                    }
                }
            }

            HStack {
                Spacer()
                Button("Close") {
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 380)
    }
}

private struct KeyCapView: View {
    let label: String

    var body: some View {
        Text(label)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 4))
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(Color.primary.opacity(0.15), lineWidth: 0.5)
            )
    }
}

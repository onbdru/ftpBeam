import FTPBeamCore
import SwiftUI

struct TransferConflictSheet: View {
    let conflict: TransferConflict
    let onResolve: (ConflictResolution) -> Void

    @State private var applyToAll = false
    @State private var isRenaming = false
    @State private var newName: String

    private static let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    init(conflict: TransferConflict, onResolve: @escaping (ConflictResolution) -> Void) {
        self.conflict = conflict
        self.onResolve = onResolve
        _newName = State(initialValue: Self.suggestedRename(for: conflict.fileName))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "doc.badge.ellipsis")
                    .font(.system(size: 32))
                    .foregroundStyle(.orange)

                VStack(alignment: .leading, spacing: 2) {
                    Text("File Already Exists")
                        .font(.headline)
                    Text(conflict.fileName)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(conflict.destinationPath)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(2)

                HStack(spacing: 16) {
                    if let existingSize = conflict.existingSize {
                        LabeledContent("Existing Size", value: Self.byteFormatter.string(fromByteCount: existingSize))
                    }
                    if let incomingSize = conflict.incomingSize {
                        LabeledContent("Incoming Size", value: Self.byteFormatter.string(fromByteCount: incomingSize))
                    }
                }
                .font(.caption)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))

            if isRenaming {
                TextField("New Name", text: $newName)
                    .textFieldStyle(.roundedBorder)
            }

            Toggle("Apply to All", isOn: $applyToAll)

            HStack {
                Button("Skip") {
                    onResolve(ConflictResolution(action: .skip, applyToAll: applyToAll))
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                if isRenaming {
                    Button("Save") {
                        onResolve(ConflictResolution(action: .rename(newName), applyToAll: applyToAll))
                    }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } else {
                    Button("Rename") {
                        isRenaming = true
                    }

                    Button("Overwrite") {
                        onResolve(ConflictResolution(action: .overwrite, applyToAll: applyToAll))
                    }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(.top, 4)
        }
        .padding(20)
        .frame(width: 460)
    }

    private static func suggestedRename(for fileName: String) -> String {
        let nsName = fileName as NSString
        let ext = nsName.pathExtension
        let stem = nsName.deletingPathExtension
        return ext.isEmpty ? "\(stem) (1)" : "\(stem) (1).\(ext)"
    }
}

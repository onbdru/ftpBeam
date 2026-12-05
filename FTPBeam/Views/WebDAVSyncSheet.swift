import SwiftUI

struct WebDAVSyncSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var coordinator: AppCoordinator

    @State private var isSyncing = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.triangle.2.circlepath.icloud")
                    .font(.system(size: 32))
                    .foregroundStyle(Color.accentColor)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Sync Bookmarks (WebDAV)")
                        .font(.headline)
                    Text(coordinator.settings.webDAVURL)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            Text("Choose how to resolve synchronization between your local bookmarks and the WebDAV server:")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 10) {
                Button {
                    runSync {
                        try await coordinator.syncWebDAVReplaceLocal()
                    }
                } label: {
                    HStack {
                        Image(systemName: "icloud.and.arrow.down")
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Replace Local Data")
                                .fontWeight(.medium)
                            Text("Download bookmarks from WebDAV and overwrite local list.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .disabled(isSyncing)

                Button {
                    runSync {
                        try await coordinator.syncWebDAVReplaceServer()
                    }
                } label: {
                    HStack {
                        Image(systemName: "icloud.and.arrow.up")
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Replace Server Data")
                                .fontWeight(.medium)
                            Text("Upload local bookmarks to WebDAV and overwrite server copy.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .disabled(isSyncing)
            }

            HStack {
                if isSyncing {
                    ProgressView()
                        .controlSize(.small)
                }
                Spacer()
                Button("Cancel", role: .cancel) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                .disabled(isSyncing)
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    private func runSync(_ action: @escaping () async throws -> Void) {
        isSyncing = true
        errorMessage = nil
        Task {
            do {
                try await action()
                isSyncing = false
                dismiss()
            } catch {
                isSyncing = false
                errorMessage = error.localizedDescription
            }
        }
    }
}

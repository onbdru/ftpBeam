import FTPBeamCore
import SwiftUI

struct TransferQueuePopover: View {
    @Bindable var queue: TransferQueueController

    private static let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label("Transfer Queue", systemImage: "arrow.up.arrow.down.circle.fill")
                    .font(.headline)
                Spacer()
                if queue.hasActiveTransfers {
                    Button("Stop All") {
                        queue.stopAll()
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.red)
                } else if !queue.items.isEmpty {
                    Button("Clear") {
                        queue.clearFinished()
                    }
                    .buttonStyle(.borderless)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider()

            if queue.items.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tray")
                        .font(.title2)
                        .foregroundStyle(.tertiary)
                    Text("No active transfers")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 110)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(queue.items) { item in
                            row(for: item)
                        }
                    }
                    .padding(12)
                }
                .frame(maxHeight: 280)
            }
        }
        .frame(width: 340)
    }

    private func row(for item: TransferItem) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: directionIcon(item.direction))
                .foregroundStyle(statusColor(item.status))
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(item.fileName)
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    statusLabel(for: item)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                if item.status == .inProgress || item.status == .queued {
                    ProgressView(value: item.progress)
                        .progressViewStyle(.linear)
                }

                HStack(spacing: 6) {
                    if item.totalBytes > 0 {
                        Text("\(Self.byteFormatter.string(fromByteCount: item.transferredBytes)) / \(Self.byteFormatter.string(fromByteCount: item.totalBytes))")
                    }
                    if item.status == .inProgress, item.bytesPerSecond > 0 {
                        Text("•")
                        Text(formatSpeed(item.bytesPerSecond))
                    }
                    if item.status == .inProgress, let eta = item.etaSeconds, eta > 0 {
                        Text("•")
                        Text(formatETA(eta))
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }

            if !item.status.isTerminal {
                Button {
                    queue.cancelItem(id: item.id)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Cancel")
            }
        }
        .padding(8)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
    }

    private func directionIcon(_ direction: TransferDirection) -> String {
        switch direction {
        case .upload: return "arrow.up.circle.fill"
        case .download: return "arrow.down.circle.fill"
        case .copy: return "doc.on.doc.fill"
        }
    }

    private func statusColor(_ status: TransferStatus) -> Color {
        switch status {
        case .queued, .inProgress: return .accentColor
        case .completed: return .green
        case .failed: return .red
        case .cancelled, .skipped: return .secondary
        }
    }

    private func statusLabel(for item: TransferItem) -> Text {
        switch item.status {
        case .queued:
            return Text("Queued")
        case .inProgress:
            return Text("\(Int(item.progress * 100))%")
        case .completed:
            return Text("Completed")
        case .failed(let msg):
            return Text(msg)
        case .cancelled:
            return Text("Cancelled")
        case .skipped:
            return Text("Skipped")
        }
    }

    private func formatSpeed(_ bytesPerSecond: Double) -> String {
        let mbps = bytesPerSecond / (1024 * 1024)
        if mbps >= 0.1 {
            return String(format: "%.1f MB/s", mbps)
        }
        let kbps = bytesPerSecond / 1024
        return String(format: "%.0f KB/s", max(1, kbps))
    }

    private func formatETA(_ seconds: TimeInterval) -> String {
        let rounded = Int(seconds.rounded())
        if rounded < 60 {
            return "\(rounded)s"
        }
        let mins = rounded / 60
        let secs = rounded % 60
        return String(format: "%d:%02d", mins, secs)
    }
}

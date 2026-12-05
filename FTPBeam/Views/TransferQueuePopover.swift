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
            headerBar
            Divider()

            if queue.hasActiveTransfers {
                overallSummaryBar
                Divider()
            }

            if queue.items.isEmpty && !queue.hasActiveTransfers {
                VStack(spacing: 8) {
                    Image(systemName: "tray")
                        .font(.title2)
                        .foregroundStyle(.tertiary)
                    Text("No active transfers")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        if !queue.activeItems.isEmpty {
                            sectionHeader("Active", count: queue.activeItems.count)
                            ForEach(queue.activeItems) { item in
                                activeRow(for: item)
                            }
                        }

                        if !queue.completedItems.isEmpty {
                            sectionHeader("History", count: queue.completedItems.count)
                                .padding(.top, queue.activeItems.isEmpty ? 0 : 4)
                            ForEach(queue.completedItems) { item in
                                historyRow(for: item)
                            }
                        }
                    }
                    .padding(10)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transaction { $0.animation = nil }
            }
        }
        .frame(width: 360, height: (queue.items.isEmpty && !queue.hasActiveTransfers) ? 140 : 340)
    }

    private var headerBar: some View {
        HStack {
            Label("Transfer Queue", systemImage: "arrow.up.arrow.down.circle.fill")
                .font(.headline)
            Spacer()
            if queue.hasActiveTransfers {
                Button("Stop All") {
                    queue.stopAll()
                }
                .buttonStyle(.bordered)
                .tint(.red)
                .controlSize(.small)
                .help("Stop All")
            } else if !queue.items.isEmpty {
                Button("Clear") {
                    queue.clearFinished()
                }
                .buttonStyle(.borderless)
                .help("Clear")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private var overallSummaryBar: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text("Transferring...")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)

                if queue.totalCompletedCount > 0 {
                    Text("\(queue.totalCompletedCount)")
                        .font(.caption2.monospacedDigit().weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(.quaternary, in: Capsule())
                }

                Spacer()

                HStack(spacing: 5) {
                    if queue.currentSpeedBytesPerSecond > 0 {
                        Text(formatSpeed(queue.currentSpeedBytesPerSecond))
                    }
                    if let eta = queue.estimatedTimeRemaining, eta > 0 {
                        Text("•")
                        Text(formatETA(eta))
                    }
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            }

            if queue.overallProgress <= 0.01 {
                ProgressView()
                    .progressViewStyle(.linear)
            } else {
                ProgressView(value: queue.overallProgress)
                    .progressViewStyle(.linear)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
        .transaction { $0.animation = nil }
    }

    private func sectionHeader(_ title: LocalizedStringKey, count: Int) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            Text("\(count)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 2)
    }

    private func activeRow(for item: TransferItem) -> some View {
        HStack(alignment: .center, spacing: 9) {
            Image(systemName: directionIcon(item.direction))
                .foregroundStyle(statusColor(item.status))
                .frame(width: 16)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.fileName)
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    statusLabel(for: item)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                ProgressView(value: item.progress)
                    .progressViewStyle(.linear)

                HStack(spacing: 5) {
                    if item.totalBytes > 0 {
                        Text("\(Self.byteFormatter.string(fromByteCount: item.transferredBytes)) / \(Self.byteFormatter.string(fromByteCount: item.totalBytes))")
                    }
                    if item.status == .inProgress, item.bytesPerSecond > 0 {
                        Text("•")
                        Text(formatSpeed(item.bytesPerSecond))
                    }
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }

            Button {
                queue.cancelItem(id: item.id)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Cancel")
        }
        .padding(.horizontal, 8)
        .frame(height: 54)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
    }

    private func historyRow(for item: TransferItem) -> some View {
        HStack(alignment: .center, spacing: 9) {
            Image(systemName: directionIcon(item.direction))
                .foregroundStyle(statusColor(item.status))
                .frame(width: 16)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.fileName)
                        .font(.callout)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    statusLabel(for: item)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if item.totalBytes > 0 {
                    Text(Self.byteFormatter.string(fromByteCount: item.totalBytes))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 40)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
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

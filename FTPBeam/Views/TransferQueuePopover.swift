import FTPBeamCore
import SwiftUI

struct TransferQueuePopover: View {
    @Bindable var queue: TransferQueueController

    @State private var expandedGroupIDs: Set<UUID> = []
    @State private var collapsedActiveGroupIDs: Set<UUID> = []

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

            if queue.groups.isEmpty && !queue.hasActiveTransfers {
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
                    LazyVStack(alignment: .leading, spacing: 0) {
                        let active = queue.activeGroups
                        let history = queue.completedGroups

                        if !active.isEmpty {
                            sectionHeader("Active", count: active.count)
                                .padding(.horizontal, 12)
                                .padding(.top, 8)
                                .padding(.bottom, 4)

                            ForEach(Array(active.enumerated()), id: \.element.id) { index, group in
                                groupBlock(for: group, isActiveGroup: true)
                                if index < active.count - 1 {
                                    Divider()
                                        .padding(.leading, 12)
                                }
                            }
                        }

                        if !history.isEmpty {
                            if !active.isEmpty {
                                Divider()
                                    .padding(.top, 4)
                            }
                            sectionHeader("History", count: history.count)
                                .padding(.horizontal, 12)
                                .padding(.top, 8)
                                .padding(.bottom, 4)

                            ForEach(Array(history.enumerated()), id: \.element.id) { index, group in
                                groupBlock(for: group, isActiveGroup: false)
                                if index < history.count - 1 {
                                    Divider()
                                        .padding(.leading, 12)
                                }
                            }
                        }
                    }
                    .padding(.bottom, 6)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transaction { $0.animation = nil }
            }
        }
        .frame(width: 390, height: (queue.groups.isEmpty && !queue.hasActiveTransfers) ? 140 : 380)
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
            } else if !queue.groups.isEmpty || !queue.items.isEmpty {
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

    @ViewBuilder
    private func groupBlock(for group: TransferQueueController.TransferGroup, isActiveGroup: Bool) -> some View {
        let isExpanded = isActiveGroup
            ? !collapsedActiveGroupIDs.contains(group.id)
            : expandedGroupIDs.contains(group.id)
        let groupItems = queue.items(for: group.id)

        VStack(alignment: .leading, spacing: 0) {
            groupHeaderRow(for: group, isActiveGroup: isActiveGroup, isExpanded: isExpanded, items: groupItems)

            if isExpanded && !groupItems.isEmpty {
                ForEach(Array(groupItems.enumerated()), id: \.element.id) { index, item in
                    Divider()
                        .padding(.leading, 34)
                    if item.status.isTerminal {
                        historyRow(for: item)
                            .padding(.leading, 22)
                    } else {
                        activeRow(for: item)
                            .padding(.leading, 22)
                    }
                    if index == groupItems.count - 1 {
                        EmptyView()
                    }
                }
            }
        }
    }

    private func groupHeaderRow(
        for group: TransferQueueController.TransferGroup,
        isActiveGroup: Bool,
        isExpanded: Bool,
        items: [TransferItem]
    ) -> some View {
        let completed = queue.groupCompletedCount(for: group.id)
        let total = queue.groupTotalCount(for: group.id)
        let progress = queue.groupProgress(for: group.id)
        let speed = queue.groupSpeed(for: group.id)

        return HStack(alignment: .center, spacing: 8) {
            Button {
                toggleGroupExpansion(group.id, isActiveGroup: isActiveGroup)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .frame(width: 12, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Image(systemName: directionIcon(group.direction))
                .foregroundStyle(isActiveGroup ? Color.accentColor : groupHistoryColor(items: items))
                .frame(width: 16)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(group.title)
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Text("→ \(group.destinationSummary)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Spacer(minLength: 4)

                    if total > 0 {
                        Text("\(completed)/\(total)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    } else if isActiveGroup {
                        Text("Preparing...")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                if isActiveGroup {
                    HStack(spacing: 6) {
                        if total == 0 || progress <= 0.01 {
                            ProgressView()
                                .progressViewStyle(.linear)
                        } else {
                            ProgressView(value: progress)
                                .progressViewStyle(.linear)
                        }

                        if speed > 0 {
                            Text(formatSpeed(speed))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .fixedSize()
                        }
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                toggleGroupExpansion(group.id, isActiveGroup: isActiveGroup)
            }

            if isActiveGroup {
                Button {
                    queue.cancelGroup(id: group.id)
                } label: {
                    Image(systemName: "xmark.circle")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Cancel Group")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func toggleGroupExpansion(_ id: UUID, isActiveGroup: Bool) {
        if isActiveGroup {
            if collapsedActiveGroupIDs.contains(id) {
                collapsedActiveGroupIDs.remove(id)
            } else {
                collapsedActiveGroupIDs.insert(id)
            }
        } else {
            if expandedGroupIDs.contains(id) {
                expandedGroupIDs.remove(id)
            } else {
                expandedGroupIDs.insert(id)
            }
        }
    }

    private func groupHistoryColor(items: [TransferItem]) -> Color {
        if items.contains(where: { if case .failed = $0.status { return true }; return false }) {
            return .red
        }
        if items.allSatisfy({ $0.status == .cancelled || $0.status == .skipped }) {
            return .secondary
        }
        return .green
    }

    private func activeRow(for item: TransferItem) -> some View {
        HStack(alignment: .center, spacing: 9) {
            Image(systemName: directionIcon(item.direction))
                .font(.caption)
                .foregroundStyle(statusColor(item.status))
                .frame(width: 14)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.fileName)
                        .font(.callout)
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
        .padding(.horizontal, 12)
        .frame(height: 52)
    }

    private func historyRow(for item: TransferItem) -> some View {
        HStack(alignment: .center, spacing: 9) {
            Image(systemName: directionIcon(item.direction))
                .font(.caption)
                .foregroundStyle(statusColor(item.status))
                .frame(width: 14)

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
        .padding(.horizontal, 12)
        .frame(height: 40)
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

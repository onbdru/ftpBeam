import FTPBeamCore
import SwiftUI

struct HostVerificationSheet: View {
    let challenge: HostVerificationChallenge
    let onDecision: (HostVerificationDecision) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: challenge.isMismatch ? "exclamationmark.shield.fill" : "checkmark.shield")
                    .font(.system(size: 32))
                    .foregroundStyle(challenge.isMismatch ? Color.red : Color.accentColor)

                VStack(alignment: .leading, spacing: 2) {
                    Text(challenge.kind == .sshHostKey ? "Verify Host Key" : "Verify TLS Certificate")
                        .font(.headline)
                    Text("\(challenge.host):\(challenge.port)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            if challenge.isMismatch {
                Label("Host Key Changed Warning", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .font(.callout.weight(.medium))
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
            }

            VStack(alignment: .leading, spacing: 8) {
                if let algorithm = challenge.algorithm {
                    LabeledContent("Algorithm", value: algorithm)
                }
                if let subject = challenge.subjectSummary {
                    LabeledContent("Subject", value: subject)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Fingerprint")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(challenge.fingerprint)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                }

                if let previous = challenge.previousFingerprint {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Previous Fingerprint")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(previous)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            HStack {
                Button("Reject", role: .cancel) {
                    onDecision(.reject)
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button("Trust Once") {
                    onDecision(.trustOnce)
                }

                Button("Trust & Save") {
                    onDecision(.trustAndSave)
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
            .padding(.top, 4)
        }
        .padding(20)
        .frame(width: 480)
    }
}

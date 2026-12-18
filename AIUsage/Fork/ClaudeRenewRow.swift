import SwiftUI

/// Fork feature: the Renew login button on the Claude card.
struct ClaudeRenewRow: View {
    let renewer: ClaudeLoginRenewer

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Button {
                    Task { await renewer.renew(from: .panel) }
                } label: {
                    HStack(spacing: 6) {
                        if renewer.isRenewing {
                            ProgressView()
                                .controlSize(.mini)
                            Text("Renewing…")
                        } else {
                            Image(systemName: "arrow.triangle.2.circlepath")
                            Text("Renew login")
                        }
                    }
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .disabled(renewer.isRenewing)
                .help("Runs Claude Code once so it renews its login. No sign-in needed.")

                Spacer(minLength: 0)
            }

            if let message = renewer.failureMessage {
                Text(LocalizedStringKey(message))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

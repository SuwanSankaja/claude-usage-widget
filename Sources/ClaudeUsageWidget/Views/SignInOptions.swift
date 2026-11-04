import SwiftUI

/// Sign-in buttons shared by the menu bar popover and the mascot card.
struct SignInOptions: View {
    @ObservedObject private var flow = BrowserSignIn.shared

    var body: some View {
        let browser = flow.defaultBrowser
        VStack(alignment: .leading, spacing: 8) {
            if case .waiting(let name) = flow.phase {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Finish signing in to Claude in \(name)…")
                        .font(.system(size: 11.5))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Cancel") { flow.cancel() }
                        .buttonStyle(.plain)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            } else if case .needsPermission(let name) = flow.phase {
                Text("macOS needs your OK before Claude Usage can read \(name)'s login.")
                    .font(.system(size: 11.5, weight: .medium))
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("1. Open **Full Disk Access** and turn on **Claude Usage**.")
                    Text("2. Restart Claude Usage so macOS applies it.")
                }
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    SecondaryButton(title: "Open Settings") { flow.openPrivacySettings() }
                    PrimaryButton(title: "Restart") { flow.relaunchAndRetry() }
                }
                Button("Use a private sign-in window instead") {
                    flow.cancel()
                    LoginWindowController.shared.show()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(Theme.claude)
            } else if let browser, browser.canImportSession {
                PrimaryButton(title: "Sign in with \(browser.name)") { flow.start() }
                Text("Uses your existing \(browser.name) login. macOS will ask once to let Claude Usage read \(browser.name)'s cookies. Choose **Always Allow**.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Use a private sign-in window instead") { LoginWindowController.shared.show() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.claude)
            } else {
                PrimaryButton(title: "Sign in to Claude") { LoginWindowController.shared.show() }
            }

            if case .failed(let message) = flow.phase {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct SecondaryButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.10)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct PrimaryButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .foregroundStyle(.white)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.claude))
        }
        .buttonStyle(.plain)
    }
}

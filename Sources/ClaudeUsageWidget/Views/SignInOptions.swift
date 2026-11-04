import SwiftUI

/// Sign-in buttons shared by the menu bar popover and the mascot card.
struct SignInOptions: View {
    @ObservedObject private var flow = BrowserSignIn.shared

    var body: some View {
        let browser = flow.defaultBrowser
        VStack(alignment: .leading, spacing: 8) {
            if case .scanning(let name) = flow.phase {
                progress("Looking for Claude logins in \(name)…")
            } else if case .waiting(let name, let switching) = flow.phase {
                progress(switching
                    ? "In \(name), open Claude, log out (your name at the bottom left → Log out), then sign in with the account you want."
                    : "Sign in to Claude in \(name). This updates automatically once you're in.")
            } else if case .choosing(let name, let accounts) = flow.phase {
                Text("Choose a Claude account from \(name)")
                    .font(.system(size: 12, weight: .semibold))
                VStack(spacing: 6) {
                    ForEach(accounts) { account in
                        AccountRow(account: account) { flow.choose(account) }
                    }
                }
                Text("These logins are shared with \(name): logging out of Claude there signs the app out too. To keep the app signed in on its own, use its own sign-in window.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Use a different account…") { flow.useDifferentAccount() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.claude)
                privateWindowLink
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
                privateWindowLink
            } else {
                PrimaryButton(title: "Sign in to Claude") { LoginWindowController.shared.show() }
                Text("Opens Claude's sign-in in its own window. Claude Usage keeps this login until you sign out here, whatever you do in your browser. Tip: **Continue with email** sends a sign-in code to your inbox.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let browser, browser.canImportSession {
                    Button("Or use your \(browser.name) login (shared with \(browser.name))") { flow.start() }
                        .buttonStyle(.plain)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.claude)
                }
            }

            if case .failed(let message) = flow.phase {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var privateWindowLink: some View {
        Button("Use Claude Usage's own sign-in window instead") {
            flow.cancel()
            LoginWindowController.shared.show()
        }
        .buttonStyle(.plain)
        .font(.system(size: 11))
        .foregroundStyle(Theme.claude)
    }

    private func progress(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            ProgressView().controlSize(.small)
            Text(message)
                .font(.system(size: 11.5))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("Cancel") { flow.cancel() }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }
}

private struct AccountRow: View {
    let account: BrowserSignIn.Account
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(String(account.label.prefix(1)).uppercased())
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Theme.claude))
                VStack(alignment: .leading, spacing: 1) {
                    Text(account.label)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text([account.plan.isEmpty ? nil : "\(account.plan) plan", "\(account.profileName) profile"]
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(hovering ? 0.12 : 0.06)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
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

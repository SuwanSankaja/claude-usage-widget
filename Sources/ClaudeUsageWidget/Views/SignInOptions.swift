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
                Text("macOS is blocking access to \(name)'s data. Add **Claude Usage** to **Full Disk Access**: drag it from the Finder window into the list (or click **+**), turn it on, then try again.")
                    .font(.system(size: 11.5))
                    .fixedSize(horizontal: false, vertical: true)
                PrimaryButton(title: "Open Privacy Settings") { flow.openPrivacySettings() }
                VStack(alignment: .leading, spacing: 6) {
                    Button("Try again") { flow.start() }
                    Button("Use a private sign-in window instead") {
                        flow.cancel()
                        LoginWindowController.shared.show()
                    }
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

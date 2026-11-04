import SwiftUI

struct SignInView: View {
    @EnvironmentObject private var store: UsageStore
    @State private var showKeyField = false
    @State private var sessionKey = ""

    var body: some View {
        VStack(spacing: 14) {
            ClaudeMark(size: 48)
                .shadow(color: Theme.claude.opacity(0.4), radius: 10, y: 4)
                .padding(.top, 6)

            VStack(spacing: 4) {
                Text("Claude Usage")
                    .font(.system(size: 17, weight: .semibold))
                Text("Sign in to your Claude account to see your session and weekly limits.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if case .signedOut(let reason?) = store.status {
                Text(reason)
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
            }

            Button {
                LoginWindowController.shared.show()
            } label: {
                Text("Sign in to Claude")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .foregroundStyle(.white)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.claude))
            }
            .buttonStyle(.plain)

            DisclosureGroup(isExpanded: $showKeyField) {
                HStack {
                    SecureField("sk-ant-sid01-…", text: $sessionKey)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(saveKey)
                    Button("Save", action: saveKey)
                        .disabled(sessionKey.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(.top, 6)
            } label: {
                Text("Use a session key instead")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            HStack {
                Label("Stored only in your Keychain", systemImage: "lock.fill")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(20)
    }

    private func saveKey() {
        var key = sessionKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if key.hasPrefix("sessionKey=") { key = String(key.dropFirst("sessionKey=".count)) }
        guard !key.isEmpty else { return }
        store.signIn(cookieHeader: "sessionKey=\(key)")
        sessionKey = ""
    }
}

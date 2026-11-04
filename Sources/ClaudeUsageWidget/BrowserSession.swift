import AppKit
import CommonCrypto
import Foundation
import LocalAuthentication
import Security
import SQLite3

/// The user's default web browser and, if supported, how to read its cookies.
struct Browser: Sendable {
    enum Engine: Sendable {
        /// Chromium stores cookies AES-encrypted with a key kept in the login Keychain.
        case chromium(dataDirectory: String, keychainService: String)
        case firefox
    }

    let name: String
    let appURL: URL
    let engine: Engine?

    var canImportSession: Bool { engine != nil }

    static func systemDefault() -> Browser? {
        guard let appURL = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://claude.ai")!) else {
            return nil
        }
        let bundleID = Bundle(url: appURL)?.bundleIdentifier ?? ""
        let name = FileManager.default.displayName(atPath: appURL.path)
            .replacingOccurrences(of: ".app", with: "")
        return Browser(name: name, appURL: appURL, engine: engines[bundleID])
    }

    private static let engines: [String: Engine] = [
        "com.brave.Browser": .chromium(dataDirectory: "BraveSoftware/Brave-Browser", keychainService: "Brave Safe Storage"),
        "com.google.Chrome": .chromium(dataDirectory: "Google/Chrome", keychainService: "Chrome Safe Storage"),
        "com.microsoft.edgemac": .chromium(dataDirectory: "Microsoft Edge", keychainService: "Microsoft Edge Safe Storage"),
        "company.thebrowser.Browser": .chromium(dataDirectory: "Arc/User Data", keychainService: "Arc Safe Storage"),
        "com.vivaldi.Vivaldi": .chromium(dataDirectory: "Vivaldi", keychainService: "Vivaldi Safe Storage"),
        "com.operasoftware.Opera": .chromium(dataDirectory: "com.operasoftware.Opera", keychainService: "Opera Safe Storage"),
        "org.chromium.Chromium": .chromium(dataDirectory: "Chromium", keychainService: "Chromium Safe Storage"),
        "org.mozilla.firefox": .firefox,
    ]
}

enum BrowserSessionError: LocalizedError {
    case dataAccessDenied(String)
    case keyAccessDenied(String)
    case keyMissing(String)

    var errorDescription: String? {
        switch self {
        case .dataAccessDenied(let browser):
            "macOS blocked access to \(browser)'s data. Allow Claude Usage under Privacy & Security, then try again."
        case .keyAccessDenied(let browser):
            "macOS didn't allow access to \(browser)'s cookie key. Try again and choose Always Allow."
        case .keyMissing(let browser):
            "Couldn't find \(browser)'s cookie key in the Keychain."
        }
    }
}

/// Reads only the claude.ai `sessionKey` / `lastActiveOrg` cookies from the browser's profiles.
struct BrowserSessionReader: Sendable {
    let browser: Browser

    private static let cookieNames = ["sessionKey", "lastActiveOrg"]

    /// For Chromium browsers this reads "<Browser> Safe Storage" from the Keychain,
    /// which makes macOS ask the user for permission. Call it off the main thread.
    /// With `allowUI: false` it fails instead of prompting (for background use).
    func encryptionKey(allowUI: Bool = true) throws -> Data? {
        guard case .chromium(_, let service) = browser.engine else { return nil }
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        if !allowUI {
            let context = LAContext()
            context.interactionNotAllowed = true
            query[kSecUseAuthenticationContext as String] = context
        }
        var result: AnyObject?
        switch SecItemCopyMatching(query as CFDictionary, &result) {
        case errSecSuccess:
            guard let password = result as? Data else { throw BrowserSessionError.keyMissing(browser.name) }
            return Self.deriveKey(from: password)
        case errSecItemNotFound:
            throw BrowserSessionError.keyMissing(browser.name)
        default:
            throw BrowserSessionError.keyAccessDenied(browser.name)
        }
    }

    /// The browser's cookie databases, one per profile. Throws if macOS blocks access
    /// to the browser's data (this is also what triggers the macOS permission prompt).
    func cookieFiles() throws -> [(profile: String, url: URL)] {
        switch browser.engine {
        case .chromium(let directory, _):
            let root = applicationSupport.appendingPathComponent(directory)
            return try profiles(in: root)
                .filter { $0 == "Default" || $0.hasPrefix("Profile ") }
                .compactMap { profile in
                    ["Network/Cookies", "Cookies"]
                        .map { root.appendingPathComponent(profile).appendingPathComponent($0) }
                        .first { FileManager.default.fileExists(atPath: $0.path) }
                        .map { (profile, $0) }
                }
        case .firefox:
            let root = applicationSupport.appendingPathComponent("Firefox/Profiles")
            return try profiles(in: root)
                .map { ($0, root.appendingPathComponent($0).appendingPathComponent("cookies.sqlite")) }
                .filter { FileManager.default.fileExists(atPath: $0.1.path) }
        case nil:
            return []
        }
    }

    /// Every browser profile that is signed in to claude.ai, most recently used first.
    func sessions(key: Data?) throws -> [ProfileSession] {
        let files = try cookieFiles()
        let names = profileDisplayNames()
        let found: [(String, ProfileCookies)]
        switch browser.engine {
        case .chromium:
            guard let key else { return [] }
            found = files.compactMap { file in readChromium(file.url, key: key).map { (file.profile, $0) } }
        case .firefox:
            found = files.compactMap { file in readFirefox(file.url).map { (file.profile, $0) } }
        case nil:
            return []
        }
        return found
            .sorted { $0.1.lastAccess > $1.1.lastAccess }
            .map { profile, cookies in
                var header = "sessionKey=\(cookies.sessionKey)"
                if let org = cookies.lastActiveOrg { header += "; lastActiveOrg=\(org)" }
                return ProfileSession(cookieHeader: header, profileName: names[profile] ?? profile)
            }
    }

    // MARK: - Profiles

    struct ProfileSession: Sendable, Hashable {
        var cookieHeader: String
        /// The browser's own name for the profile, e.g. "Personal" or "Work".
        var profileName: String
    }

    private struct ProfileCookies {
        var sessionKey: String
        var lastActiveOrg: String?
        var lastAccess: Int64
    }

    private var applicationSupport: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
    }

    /// Chromium keeps profile names ("Personal", "Work"…) in "Local State";
    /// Firefox profile folders are "<random>.<name>".
    private func profileDisplayNames() -> [String: String] {
        switch browser.engine {
        case .chromium(let directory, _):
            let file = applicationSupport.appendingPathComponent(directory).appendingPathComponent("Local State")
            guard let data = try? Data(contentsOf: file),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let cache = (json["profile"] as? [String: Any])?["info_cache"] as? [String: [String: Any]]
            else { return [:] }
            return cache.compactMapValues { $0["name"] as? String }
        case .firefox:
            let root = applicationSupport.appendingPathComponent("Firefox/Profiles")
            let folders = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
            return Dictionary(uniqueKeysWithValues: folders.map { ($0, $0.split(separator: ".", maxSplits: 1).last.map(String.init) ?? $0) })
        case nil:
            return [:]
        }
    }

    private func profiles(in root: URL) throws -> [String] {
        do {
            return try FileManager.default.contentsOfDirectory(atPath: root.path)
        } catch CocoaError.fileReadNoSuchFile {
            return []
        } catch {
            throw BrowserSessionError.dataAccessDenied(browser.name)
        }
    }

    // MARK: - Reading

    private func readChromium(_ file: URL, key: Data) -> ProfileCookies? {
        Self.withDatabaseCopy(file) { db in
            // Since cookie DB version 24, Chromium prefixes the plaintext with a SHA-256 of the host.
            let version = Self.rows(db, "SELECT value FROM meta WHERE key = 'version'") { Int(Self.text($0, 0)) ?? 0 }.first ?? 0
            let sql = """
                SELECT name, value, encrypted_value, last_access_utc FROM cookies
                WHERE host_key IN ('.claude.ai', 'claude.ai') AND name IN ('sessionKey', 'lastActiveOrg')
                """
            let cookies = Self.rows(db, sql) { stmt -> (String, String, Int64) in
                let plain = Self.text(stmt, 1)
                let value = plain.isEmpty
                    ? Self.decrypt(Self.blob(stmt, 2), key: key, stripHostHash: version >= 24) ?? ""
                    : plain
                return (Self.text(stmt, 0), value, sqlite3_column_int64(stmt, 3))
            }
            return Self.combine(cookies)
        }
    }

    private func readFirefox(_ file: URL) -> ProfileCookies? {
        Self.withDatabaseCopy(file) { db in
            let sql = """
                SELECT name, value, lastAccessed FROM moz_cookies
                WHERE host IN ('.claude.ai', 'claude.ai') AND name IN ('sessionKey', 'lastActiveOrg')
                """
            let cookies = Self.rows(db, sql) { (Self.text($0, 0), Self.text($0, 1), sqlite3_column_int64($0, 2)) }
            return Self.combine(cookies)
        }
    }

    private static func combine(_ cookies: [(name: String, value: String, lastAccess: Int64)]) -> ProfileCookies? {
        guard let session = cookies.first(where: { $0.name == "sessionKey" && $0.value.hasPrefix("sk-ant-") }) else {
            return nil
        }
        let org = cookies.first { $0.name == "lastActiveOrg" && !$0.value.isEmpty }?.value
        return ProfileCookies(sessionKey: session.value, lastActiveOrg: org, lastAccess: session.lastAccess)
    }

    // MARK: - SQLite

    /// Browsers keep their cookie databases open, so read a private copy (with its WAL).
    private static func withDatabaseCopy<T>(_ file: URL, _ body: (OpaquePointer) -> T?) -> T? {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: dir) }
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            for suffix in ["", "-wal", "-shm"] {
                let source = URL(fileURLWithPath: file.path + suffix)
                if fm.fileExists(atPath: source.path) {
                    try fm.copyItem(at: source, to: dir.appendingPathComponent("cookies" + suffix))
                }
            }
        } catch {
            return nil
        }
        var db: OpaquePointer?
        guard sqlite3_open_v2(dir.appendingPathComponent("cookies").path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK,
              let db
        else { return nil }
        defer { sqlite3_close(db) }
        return body(db)
    }

    private static func rows<T>(_ db: OpaquePointer, _ sql: String, _ map: (OpaquePointer) -> T) -> [T] {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return [] }
        defer { sqlite3_finalize(stmt) }
        var result: [T] = []
        while sqlite3_step(stmt) == SQLITE_ROW { result.append(map(stmt)) }
        return result
    }

    private static func text(_ stmt: OpaquePointer, _ column: Int32) -> String {
        sqlite3_column_text(stmt, column).map { String(cString: $0) } ?? ""
    }

    private static func blob(_ stmt: OpaquePointer, _ column: Int32) -> Data {
        guard let bytes = sqlite3_column_blob(stmt, column) else { return Data() }
        return Data(bytes: bytes, count: Int(sqlite3_column_bytes(stmt, column)))
    }

    // MARK: - Chromium crypto

    private static func deriveKey(from password: Data) -> Data {
        let salt = Array("saltysalt".utf8)
        var key = [UInt8](repeating: 0, count: kCCKeySizeAES128)
        password.withUnsafeBytes { pw in
            _ = CCKeyDerivationPBKDF(
                CCPBKDFAlgorithm(kCCPBKDF2),
                pw.bindMemory(to: CChar.self).baseAddress, password.count,
                salt, salt.count,
                CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA1), 1003,
                &key, key.count
            )
        }
        return Data(key)
    }

    private static func decrypt(_ blob: Data, key: Data, stripHostHash: Bool) -> String? {
        guard blob.count > 3, blob.prefix(3) == Data("v10".utf8) else { return nil }
        let cipher = Array(blob.dropFirst(3))
        let iv = [UInt8](repeating: 0x20, count: kCCBlockSizeAES128)
        let keyBytes = Array(key)
        var output = [UInt8](repeating: 0, count: cipher.count + kCCBlockSizeAES128)
        var length = 0
        let status = CCCrypt(
            CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding),
            keyBytes, keyBytes.count, iv,
            cipher, cipher.count,
            &output, output.count, &length
        )
        guard status == kCCSuccess else { return nil }
        var plain = output.prefix(length)
        if stripHostHash, plain.count >= 32 { plain = plain.dropFirst(32) }
        return String(bytes: plain, encoding: .utf8)
    }
}

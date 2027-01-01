import Engine
import Security
import SwiftUI

/// The films in the folders the laptop shares, and how to get to them.
/// ponytail: one laptop. For a second one, keep a list of these.
@MainActor
final class Laptop: ObservableObject {
    static let shared = Laptop()

    /// As of the last time it could be reached, so the library stays whole while the laptop is off.
    @Published private(set) var files: [URL: SharedFile] = [:]
    @Published private(set) var host = UserDefaults.standard.string(forKey: "laptopHost")
    @Published private(set) var user = UserDefaults.standard.string(forKey: "laptopUser") ?? ""
    @Published private(set) var problem: String?
    @Published private(set) var isLooking = false
    /// Whether it answered the last time. Nothing but playing is tried while it does not.
    @Published private(set) var isThere = false

    private static let list = URL.applicationSupportDirectory.appending(path: "laptop.json")

    private init() {
        guard host != nil, let data = try? Data(contentsOf: Self.list) else { return }
        keep((try? JSONDecoder().decode([SharedFile].self, from: data)) ?? [])
    }

    private var login: Login? { host.flatMap { host in Self.password.map { Login(host: host, user: user, password: $0) } } }

    /// Looks for new films. What is known stays if the laptop can't be reached.
    func look() async {
        guard host != nil, !isLooking else { return }
        guard let login else { problem = "The password was lost. Remove the laptop and add it again."; return }
        await look(with: login)
    }

    @discardableResult
    private func look(with login: Login) async -> Bool {
        isLooking = true
        defer { isLooking = false }
        do {
            let found = try await Shares.videos(login)
            problem = nil
            isThere = true
            keep(found)
            do {
                try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
                try JSONEncoder().encode(found).write(to: Self.list, options: .atomic)
            } catch { Log.write("[app] could not save the laptop's list: \(error)") }
            Log.write("[app] laptop: \(found.count) videos")
            Library.shared.refresh()
            return true
        } catch {
            problem = error.localizedDescription
            isThere = false
            Log.write("[app] laptop: \(error)")
            return false
        }
    }

    /// Keeps the address and the password only if they work.
    func connect(host typed: String, user: String, password: String) async {
        guard !isLooking else { return }
        var host = typed.trimmingCharacters(in: .whitespaces).replacing(#/^(smb:)?[\/\\]+/#, with: "")
        host = String(host.prefix { $0 != "/" && $0 != "\\" })
        if !host.contains(".") { host += ".local" }   // how a Windows name is found on a home network
        let user = user.trimmingCharacters(in: .whitespaces)
        guard await look(with: Login(host: host, user: user, password: password)) else { return }
        self.host = host
        self.user = user
        UserDefaults.standard.set(host, forKey: "laptopHost")
        UserDefaults.standard.set(user, forKey: "laptopUser")
        Self.password = password
    }

    /// Forgets the laptop. Its films stay where they are, and so does how far each has been watched.
    func remove() {
        host = nil
        user = ""
        problem = nil
        isThere = false
        files = [:]
        Self.password = nil
        UserDefaults.standard.removeObject(forKey: "laptopHost")
        UserDefaults.standard.removeObject(forKey: "laptopUser")
        try? FileManager.default.removeItem(at: Self.list)
        Library.shared.refresh()
    }

    func open(_ file: URL) async throws -> SharedSource {
        guard let login else { throw ShareError.unreachable }
        do {
            let source = try await SharedSource(file, login)
            if !isThere { isThere = true }
            return source
        } catch {
            if case ShareError.unreachable = error, isThere { isThere = false }
            throw error
        }
    }

    private func keep(_ found: [SharedFile]) { files = Dictionary(found.map { ($0.url, $0) }) { first, _ in first } }

    /// In the iPad's Keychain. It never leaves this iPad except to sign in to the laptop.
    private static var password: String? {
        get {
            var found: CFTypeRef?
            let query = entry.merging([kSecReturnData: true]) { $1 }
            guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
            return String(data: data, encoding: .utf8)
        }
        set {
            SecItemDelete(entry as CFDictionary)
            guard let newValue else { return }
            let status = SecItemAdd(entry.merging([kSecValueData: Data(newValue.utf8),
                                                   kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 } as CFDictionary, nil)
            if status != errSecSuccess { Log.write("[app] could not keep the laptop's password: \(status)") }
        }
    }
    private static let entry: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "laptop"]
}

struct LaptopSheet: View {
    @ObservedObject private var laptop = Laptop.shared
    @Environment(\.dismiss) private var dismiss
    @State private var host = ""
    @State private var user = ""
    @State private var password = ""

    var body: some View {
        NavigationStack {
            Form {
                if let connected = laptop.host {
                    Section {
                        LabeledContent("Address", value: connected)
                        LabeledContent("User name", value: laptop.user)
                        LabeledContent("Videos", value: laptop.files.count.formatted())
                    } footer: { note("Everything in the folders this laptop shares is in your library.") }
                    Section {
                        Button { Task { await laptop.look() } } label: { working("Look for New Videos") }.disabled(laptop.isLooking)
                        Button("Remove Laptop", role: .destructive) { laptop.remove() }.disabled(laptop.isLooking)
                    }
                } else {
                    Section {
                        TextField("Address, such as 192.168.1.10", text: $host).keyboardType(.URL)
                        TextField("User name", text: $user).textContentType(.username)
                        SecureField("Password", text: $password).textContentType(.password)
                    } footer: { note("Plays the videos in the folders your laptop shares, without copying them. The password stays on this iPad.") }
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Section {
                        Button { connect() } label: { working("Connect") }.disabled(laptop.isLooking || host.isEmpty || user.isEmpty)
                    }
                }
            }
            .onSubmit { if !host.isEmpty, !user.isEmpty { connect() } }
            .navigationTitle("Laptop").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .tint(accent)
    }

    @ViewBuilder private func note(_ text: String) -> some View {
        if let problem = laptop.problem { Text(problem).foregroundStyle(.red) } else { Text(text) }
    }

    private func working(_ name: String) -> some View {
        HStack { Text(laptop.isLooking ? "Looking for videos…" : name); Spacer(); if laptop.isLooking { ProgressView() } }
    }

    private func connect() {
        Task {
            await laptop.connect(host: host, user: user, password: password)
            if laptop.host != nil { password = "" }
        }
    }
}

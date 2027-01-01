import Foundation
import SMBClient

// Reads the folders a computer shares on the home network. It only reads: nothing here can change a file.
// Needs nothing from the video engine, so Tests/Shares can check it against a real server.

public struct Login: Sendable {
    public let host: String, user: String, password: String
    public init(host: String, user: String, password: String) { self.host = host; self.user = user; self.password = password }
}

/// A film on the other computer. The address, "smb://host/share/folder/film.mkv", has no password in it.
public struct SharedFile: Codable, Hashable, Sendable {
    public let url: URL, size: Int, added: Date
}

public enum ShareError: LocalizedError {
    case unreachable, refused, noFolders, gone

    public var errorDescription: String? {
        switch self {
        case .unreachable: return "The laptop can't be reached. Check that it is on and awake, and on the same Wi-Fi as the iPad."
        case .refused: return "The laptop did not accept the user name or password."
        case .noFolders: return "The laptop was found, but it shares no folder with this user."
        case .gone: return "This video is no longer on the laptop."
        }
    }
}

public enum Shares {
    private static let videoTypes: Set = ["mkv", "mp4", "m4v", "mov", "ts", "m2ts", "mts", "avi", "webm", "mpg", "mpeg", "wmv", "flv"]

    /// Every video in every folder this user may open. Throws rather than return half of them.
    public static func videos(_ login: Login) async throws -> [SharedFile] {
        do {
            let link = try await Link(login)
            defer { link.end() }
            // By number: the library's own test for an ordinary folder is always true.
            let folders = try await link.limited(15) { try await link.client.listShares() }
                .filter { $0.type.rawValue & 0x0FFF_FFFF == 0 && !$0.name.hasSuffix("$") }.map(\.name)
            var found: [SharedFile] = []
            var isAnyOpen = false
            for folder in folders {
                do { try await link.limited(15) { try await link.client.connectShare(folder) } } catch is ErrorResponse { continue }
                isAnyOpen = true
                var waiting = [[String]()]
                while let path = waiting.popLast() {
                    let entries: [(name: String, isFolder: Bool, size: Int, added: Date)]
                    do {
                        entries = try await link.limited(30) { try await link.client.listDirectory(path: path.joined(separator: "/")) }
                            .filter { !$0.name.hasPrefix(".") && !$0.isHidden && !$0.isSystem }   // "." and ".." too
                            .map { ($0.name, $0.isDirectory, Int($0.size), $0.creationTime) }
                    } catch is ErrorResponse { continue }   // a folder this user may not open
                    for entry in entries {
                        let place = path + [entry.name]
                        // Not without end: a folder can contain a link back to itself.
                        if entry.isFolder { if place.count < 10 { waiting.append(place) } } else if videoTypes.contains((entry.name as NSString).pathExtension.lowercased()),
                            let url = address(login.host, [folder] + place) {
                            found.append(SharedFile(url: url, size: entry.size, added: entry.added))
                        }
                    }
                }
            }
            guard isAnyOpen else { throw ShareError.noFolders }
            return found
        } catch { throw plain(error) }
    }

    /// Through URLComponents, so that a "#" or "%" in a name survives.
    static func address(_ host: String, _ path: [String]) -> URL? {
        var parts = URLComponents()
        parts.scheme = "smb"
        parts.host = host
        parts.path = "/" + path.joined(separator: "/")
        return parts.url
    }

    static func plain(_ error: Error) -> Error {
        if error is ShareError || error is CancellationError { return error }
        guard let answer = error as? ErrorResponse else { return ShareError.unreachable }
        switch answer.header.status {
        // Wrong name or password, and the ways an account can be barred: restricted, hours, expired, disabled, type, must change, locked.
        case 0xC000006D, 0xC000006E, 0xC000006F, 0xC0000071, 0xC0000072, 0xC000015B, 0xC0000224, 0xC0000234, 0xC0000022: return ShareError.refused
        case 0xC00000CC, 0xC0000034, 0xC000003A: return ShareError.gone
        default: return error
        }
    }
}

/// One film, read piece by piece. Connects again by itself when the connection is lost, as it is whenever the iPad sleeps.
public actor SharedSource {
    public nonisolated let byteSize: Int64
    private let url: URL
    private let login: Login
    private var link: Link?
    private var isClosed = false
    private var last: Task<Data, Error>?
    private var bytesRead = 0
    private var timeReading = Duration.zero

    public init(_ url: URL, _ login: Login) async throws {
        do {
            let link = try await Link(login, file: url)
            self.url = url
            self.login = login
            self.link = link
            byteSize = link.size
        } catch { throw Shares.plain(error) }
    }

    /// In MB a second, while waiting for the laptop.
    public var speed: Double { timeReading > .zero ? Double(bytesRead) / 1e6 / (timeReading / .seconds(1)) : 0 }

    /// One at a time: the engine reads the picture and the subtitles from two places at once, and SMBClient numbers its
    /// questions without a lock.
    public func read(at offset: Int64, length: Int) async throws -> Data {
        guard length > 0, offset >= 0, offset < byteSize else { return Data() }
        let previous = last
        let task = Task {
            _ = await previous?.result
            return try await fetch(UInt64(offset), UInt32(min(Int64(length), byteSize - offset)))
        }
        last = task
        return try await task.value
    }

    private func fetch(_ offset: UInt64, _ length: UInt32) async throws -> Data {
        var tries = 0
        while true {
            guard !isClosed else { throw CancellationError() }
            do {
                if link == nil {
                    let new = try await Link(login, file: url)
                    guard !isClosed else { new.end(); throw CancellationError() }
                    link = new
                }
                guard let link, let file = link.file else { throw ShareError.gone }
                let start = ContinuousClock.now
                let data = try await link.limited(10) { try await file.read(offset: offset, length: length) }
                timeReading += .now - start
                bytesRead += data.count
                return data
            } catch {
                link?.end()
                link = nil
                tries += 1
                guard !isClosed, tries < 4 else { throw Shares.plain(error) }
                try await Task.sleep(for: .seconds(tries))
            }
        }
    }

    public nonisolated func close() { Task { await shut() } }

    private func shut() {
        isClosed = true
        link?.end()
        link = nil
    }
}

/// A connection, signed in, and with a film open if one is asked for.
private final class Link: @unchecked Sendable {
    let client: SMBClient
    private(set) var file: FileReader?
    private(set) var size: Int64 = 0

    init(_ login: Login, file url: URL? = nil) async throws {
        let start = ContinuousClock.now
        var client = SMBClient(host: login.host)
        while true {
            do {
                let trying = client
                try await Self.limited(8, trying) { try await trying.login(username: login.user, password: login.password) }
                break
            } catch {
                client.session.disconnect()
                // Fails at once while iPadOS still asks whether the app may use the network, and just after waking up.
                // A refusal is not tried again: too many wrong passwords lock a Windows account.
                guard !(error is ErrorResponse), start.duration(to: .now) < .seconds(6) else { throw error }
                try await Task.sleep(for: .seconds(1))
                client = SMBClient(host: login.host)
            }
        }
        self.client = client
        guard let url else { return }
        let path = url.path(percentEncoded: false).split(separator: "/").map(String.init)
        do {
            guard path.count > 1 else { throw ShareError.gone }
            try await limited(8) { try await client.connectShare(path[0]) }
            let file = client.fileReader(path: path.dropFirst().joined(separator: "/"))
            size = Int64(try await limited(8) { try await file.fileSize })
            self.file = file
        } catch { end(); throw error }
    }

    /// Cutting the connection is the only thing that ends a question the laptop never answers.
    @discardableResult
    func limited<T>(_ seconds: Double, _ work: () async throws -> T) async throws -> T { try await Self.limited(seconds, client, work) }

    @discardableResult
    private static func limited<T>(_ seconds: Double, _ client: SMBClient, _ work: () async throws -> T) async throws -> T {
        let alarm = Task { try await Task.sleep(for: .seconds(seconds)); client.session.disconnect() }
        defer { alarm.cancel() }
        return try await work()
    }

    /// No goodbye: it would wait behind a question that may never be answered. The laptop closes the file by itself.
    func end() { client.session.disconnect() }
}

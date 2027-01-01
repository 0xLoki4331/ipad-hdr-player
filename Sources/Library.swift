import CryptoKit
import Engine
import SwiftUI

/// One file in the app's folder, or on the laptop.
struct Video: Identifiable, Hashable {
    let url: URL
    let name: VideoName
    let added: Date
    var id: URL { url }
}

/// A film, or a show with all its episodes in order. A film has more than one video if it is there in several versions.
struct Title: Identifiable, Hashable {
    let id: String
    let name: String
    let year: String?
    let isShow: Bool
    var videos: [Video]

    var seasons: [Int] { Set(videos.compactMap(\.name.season)).sorted() }
    var added: Date { videos.map(\.added).max() ?? .distantPast }
}

/// What the file itself says. Kept, because reading it takes a moment.
struct FileInfo: Codable {
    /// In bytes. A file that has changed, such as one that was still being copied, is read again.
    var size: Int
    var duration: Double
    var width: Int
    var height: Int
    var format: String?
    /// Whether a picture could be taken from it.
    var hasStill: Bool

    /// By width too: a wide film in 4K is only 1600 lines high.
    var is4K: Bool { width >= 3000 || height >= 1600 }

    var resolution: String { is4K ? "4K" : width >= 1200 || height >= 700 ? "HD" : "SD" }
    /// "4K · Dolby Vision"
    var quality: String { [resolution, format].compactMap { $0 }.joined(separator: " · ") }
}

/// The films in the app's folder, what is known about them, and how far each has been watched.
@MainActor
final class Library: ObservableObject {
    static let shared = Library()

    @Published private(set) var titles: [Title] = []
    /// By file name.
    @Published private(set) var info: [String: FileInfo]
    /// By `Title.id`.
    @Published private(set) var online: [String: OnlineInfo]
    /// While a film plays, nothing is read from the other files: the film needs the decoder and the disk.
    @Published var isWatching = false

    private var loading: Task<Void, Never>?
    private var unreadable: Set<String> = []
    private var lookingUp: Set<String> = []

    private init() {
        info = Self.read("files.json") ?? [:]
        online = Self.read("online.json") ?? [:]
    }

    func refresh() {
        unreadable = []
        var found: [String: Title] = [:]
        for url in Player.libraryFiles() {
            let name = displayTitle(url.lastPathComponent)
            let added = Laptop.shared.files[url]?.added
                ?? (try? url.resourceValues(forKeys: [.addedToDirectoryDateKey]))?.addedToDirectoryDate ?? .distantPast
            let isShow = name.season != nil
            let id = (isShow ? "show " : "film ") + name.title.lowercased() + " " + (name.year ?? "")
            found[id, default: Title(id: id, name: name.title, year: name.year, isShow: isShow, videos: [])]
                .videos.append(Video(url: url, name: name, added: added))
        }
        titles = found.values.map { title in
            var title = title
            title.videos.sort { $0.name.isBefore($1.name) }
            return title
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func name(_ title: Title) -> String { online[title.id]?.name ?? title.name }

    func episode(_ video: Video, of title: Title) -> OnlineInfo.Episode? {
        online[title.id]?.episodes.first { $0.season == video.name.season && $0.number == video.name.episode }
    }

    /// An episode's show, and the episode after it.
    func episode(at url: URL) -> Playing? {
        for show in titles where show.isShow {
            guard let now = show.videos.first(where: { $0.url == url }) else { continue }
            return Playing(show: show, now: now, next: show.videos.first { now.name.isBefore($0.name) })
        }
        return nil
    }

    struct Playing {
        let show: Title
        let now: Video
        let next: Video?
    }

    // MARK: Watched

    // ponytail: keyed by file name, so two different files with the same name share a position.
    static func positionKey(_ url: URL) -> String { "position:" + url.lastPathComponent }
    static func playedKey(_ url: URL) -> String { "played:" + url.lastPathComponent }
    static func almostOverKey(_ url: URL) -> String { "almostOver:" + url.lastPathComponent }

    /// Left during the last scene or the credits.
    private func isAlmostOver(_ video: Video) -> Bool { position(video) > 0 && UserDefaults.standard.bool(forKey: Self.almostOverKey(video.url)) }

    /// Whoever goes on to the next episode has seen the one before.
    func finishOneBefore(_ playing: Playing) {
        if let before = playing.show.videos.last(where: { $0.name.isBefore(playing.now.name) }), isAlmostOver(before) { setWatched(true, before) }
    }

    /// Seconds into the film, 0 when not started or finished.
    func position(_ video: Video) -> Double { UserDefaults.standard.double(forKey: Self.positionKey(video.url)) }

    /// A finished film is stored as position 0, one never played not at all.
    func isWatched(_ video: Video) -> Bool {
        UserDefaults.standard.object(forKey: Self.positionKey(video.url)) != nil && position(video) == 0
    }

    func setWatched(_ watched: Bool, _ video: Video) {
        objectWillChange.send()
        if watched {
            UserDefaults.standard.set(0.0, forKey: Self.positionKey(video.url))
            UserDefaults.standard.set(Date.now, forKey: Self.playedKey(video.url))
        } else {
            UserDefaults.standard.removeObject(forKey: Self.positionKey(video.url))
            UserDefaults.standard.removeObject(forKey: Self.playedKey(video.url))
        }
    }

    private func played(_ video: Video) -> Date {
        UserDefaults.standard.object(forKey: Self.playedKey(video.url)) as? Date ?? .distantPast
    }

    /// 0 to 1, nil when not under way.
    func progress(_ video: Video) -> Double? {
        let position = self.position(video)
        guard position > 0, let duration = info[video.url.lastPathComponent]?.duration, duration > 0 else { return nil }
        return min(position / duration, 1)
    }

    /// "1 h 12 min left"
    func timeLeft(_ video: Video) -> String? {
        let position = self.position(video)
        guard position > 0, let duration = info[video.url.lastPathComponent]?.duration else { return nil }
        return Self.length(max(duration - position, 60)) + " left"
    }

    static func length(_ seconds: Double) -> String {
        let minutes = max(Int((seconds / 60).rounded()), 1)
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) min"
    }

    /// What was played last if it is still under way, or else the next episode not yet seen.
    func upNext(_ title: Title) -> Video? {
        // By place as well: films from before the dates were kept all have the same one.
        let last = title.videos.indices.filter { position(title.videos[$0]) > 0 || isWatched(title.videos[$0]) }
            .max { (played(title.videos[$0]), $0) < (played(title.videos[$1]), $1) }
        guard let last else { return nil }
        let video = title.videos[last]
        let next = title.isShow ? title.videos[(last + 1)...].first { video.name.isBefore($0.name) && !isWatched($0) } : nil
        if position(video) > 0 { return isAlmostOver(video) ? next ?? video : video }
        return next
    }

    struct Started: Identifiable {
        let title: Title
        let video: Video
        var id: String { title.id }
    }

    /// One entry per film or show, the last watched first.
    var continueWatching: [Started] {
        titles.compactMap { title in upNext(title).map { Started(title: title, video: $0) } }
            .sorted { lastPlayed($0.title) > lastPlayed($1.title) }
    }

    /// For the top of Home: what you were watching, or else the newest thing you have not seen.
    var featured: Started? {
        if let started = continueWatching.first { return started }
        let unseen = titles.filter { !$0.videos.allSatisfy { isWatched($0) } }
        return (unseen.isEmpty ? titles : unseen).max { $0.added < $1.added }.map { Started(title: $0, video: $0.videos[0]) }
    }

    private func lastPlayed(_ title: Title) -> Date { title.videos.map { played($0) }.max() ?? .distantPast }

    // MARK: From the files

    /// A picture from early in the film.
    func still(_ file: URL) -> URL? {
        let url = PictureStore.file(for: "still " + file.lastPathComponent)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// Reads a file's length and format and takes a picture from it, one file at a time.
    func load(_ file: URL, whileWatching: Bool = false) async {
        let key = file.lastPathComponent
        let shared = Laptop.shared.files[file]
        // While a film plays, the Wi-Fi is the film's.
        if shared != nil, whileWatching || !Laptop.shared.isThere { return }
        let size = shared?.size ?? (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int) ?? 0
        func isDone() -> Bool {
            if unreadable.contains(key) { return true }
            guard let known = info[key], known.size == size else { return false }
            return !known.hasStill || still(file) != nil
        }
        guard !isDone() else { return }
        let previous = loading
        let task = Task {
            await previous?.value
            guard !isDone(), whileWatching || !isWatching else { return }
            let source = shared == nil ? nil : try? await Laptop.shared.open(file)
            if shared != nil, source == nil { return }
            defer { source?.close() }
            let media = source.map { MediaSource.custom($0.reader()) } ?? .url(file)
            let probe = await Task.detached { try? AetherEngine.probe(source: media, detecting: .hdr10Plus) }.value
            guard let probe else { unreadable.insert(key); return }
            let frames = source.map { FrameExtractor(reader: $0.reader()) } ?? FrameExtractor(url: file)
            let image = await frames.thumbnail(at: probe.durationSeconds * 0.15, maxWidth: 960)
            await frames.shutdown()
            if let image { await PictureStore.save(UIImage(cgImage: image), to: PictureStore.file(for: "still " + key)) }
            info[key] = FileInfo(size: size, duration: probe.durationSeconds, width: Int(probe.videoWidth), height: Int(probe.videoHeight),
                                 format: Self.format(probe), hasStill: image != nil)
            Self.write(info, "files.json")
        }
        loading = task
        await task.value
    }

    private static func format(_ probe: SourceProbe) -> String? {
        switch probe.videoFormat {
        case .dolbyVision: return "Dolby Vision"
        case .hdr10Plus: return "HDR10+"
        case .hdr10: return probe.carriesHDR10PlusMetadata ? "HDR10+" : "HDR10"
        case .hlg: return "HLG"
        case .sdr: return nil
        }
    }

    // MARK: From the internet

    func lookUp(_ title: Title) async {
        // Something not found may have been added since, so it is tried again after a week.
        if let known = online[title.id], known.name == nil ? known.checked > .now.addingTimeInterval(-7 * 86_400) : known.id != nil { return }
        guard lookingUp.insert(title.id).inserted else { return }
        // A task of its own: the card's is cancelled when the card is tapped, just when the info is wanted most.
        await Task {
            // Found before the app knew of logos and trailers: asked again by number, so a film picked by hand stays.
            if let known = online[title.id], known.name != nil, let id = (known.poster ?? known.background)?.pathComponents.first(where: { $0.hasPrefix("tt") }) {
                if let info = try? await Cinemeta.info(id, isShow: title.isShow) { keep(info, for: title) }
            } else { await find(title) }
        }.value
        lookingUp.remove(title.id)
    }

    /// Only once a show is opened: the service allows a few questions at a time.
    func loadPeople(_ title: Title) async {
        guard title.isShow, let known = online[title.id], let id = known.id, known.people == nil,
              let people = try? await TVMaze.cast(id), online[title.id]?.id == id else { return }
        online[title.id]?.people = people
        Self.write(online, "online.json")
    }

    private func find(_ title: Title) async {
        do {
            var match = Cinemeta.best(try await Cinemeta.search(title.name, isShow: title.isShow), name: title.name, year: title.year, isShow: title.isShow)
            // "Some Show 2019": the year is still part of a show's name here. First as it is, for "Space 1999".
            if title.isShow, match.map({ !Cinemeta.isSame($0.name, title.name) }) ?? true,
               let parts = title.name.firstMatch(of: #/^(.+) \(?((?:19|20)\d\d)\)?$/#) {
                let name = String(parts.1)
                match = Cinemeta.best(try await Cinemeta.search(name, isShow: true), name: name, year: String(parts.2), isShow: true) ?? match
            }
            guard let match else { keep(OnlineInfo(), for: title); return }
            keep(try await Cinemeta.info(match.id, isShow: title.isShow), for: title)
        } catch {
            // Offline, or the service is down. Tried again the next time the title is on screen.
            Log.write("[app] no info: \(error.localizedDescription)")
        }
    }

    /// nil goes back to a picture from the file.
    func choose(_ result: Cinemeta.Result?, for title: Title) async -> Bool {
        guard let result else { keep(OnlineInfo(checked: .distantFuture), for: title); return true }
        guard let info = try? await Cinemeta.info(result.id, isShow: title.isShow) else { return false }
        keep(info, for: title)
        return true
    }

    private func keep(_ info: OnlineInfo, for title: Title) {
        online[title.id] = info
        Self.write(online, "online.json")
    }

    // MARK: Disk

    private static func url(_ name: String) -> URL { URL.applicationSupportDirectory.appending(path: name) }

    private static func read<T: Decodable>(_ name: String) -> T? {
        (try? Data(contentsOf: url(name))).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private static func write(_ value: some Encodable, _ name: String) {
        do {
            try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
            try JSONEncoder().encode(value).write(to: url(name), options: .atomic)
        } catch { Log.write("[app] could not save \(name): \(error)") }
    }
}

/// What the internet says. Everything empty when it knows nothing.
/// Whatever was added later is optional: without that, what earlier versions of the app saved could not be read.
struct OnlineInfo: Codable {
    struct Episode: Codable { var season: Int, number: Int, name: String?, story: String?, still: URL?, aired: String? }
    struct Person: Codable, Hashable { var name: String, role: String?, photo: URL? }
    /// Its number at IMDb, "tt0804503".
    var id: String?
    var name: String?
    var year: String?
    var story: String?
    var rating: String?
    var genres: [String] = []
    var cast: [String] = []
    var poster: URL?
    var background: URL?
    /// The name as it is drawn on the poster.
    var logo: URL?
    /// At YouTube.
    var trailer: String?
    var people: [Person]?
    var episodes: [Episode] = []
    var checked = Date.now

    /// A tiny version, there at once.
    var backgroundPreview: URL? { background.flatMap { URL(string: $0.absoluteString.replacingOccurrences(of: "/medium/", with: "/small/")) } }
}

/// Posters and descriptions, from the public database behind Stremio. It needs no account. Only titles are sent to it.
enum Cinemeta {
    struct Result: Identifiable, Hashable { let id: String, name: String, year: String?, poster: URL? }

    static func search(_ name: String, isShow: Bool) async throws -> [Result] {
        let query = name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        let json = try await get("catalog/\(isShow ? "series" : "movie")/top/search=\(query).json")
        return (json["metas"] as? [[String: Any]] ?? []).compactMap { meta in
            guard let id = meta["id"] as? String, let name = meta["name"] as? String else { return nil }
            return Result(id: id, name: name, year: (meta["releaseInfo"] as? String).map { String($0.prefix(4)) }, poster: picture(meta["poster"]))
        }
    }

    /// The right name and year if there is one, and no guess if the year speaks against all of them.
    static func best(_ results: [Result], name: String, year: String?, isShow: Bool) -> Result? {
        let sameName = results.filter { isSame($0.name, name) }
        guard let year = year.flatMap(Int.init) else { return sameName.first ?? (isShow ? results.first : nil) }   // a film without a year may be a home video
        func isNear(_ result: Result) -> Bool { result.year.flatMap(Int.init).map { abs($0 - year) <= 1 } ?? false }
        return sameName.first { $0.year == String(year) } ?? sameName.first(where: isNear) ?? results.first { isNear($0) && isClose($0.name, name) }
            ?? (isShow ? sameName.first : nil)   // the year in a show's file name can be that of the season
    }

    static func info(_ id: String, isShow: Bool) async throws -> OnlineInfo {
        let json = try await get("meta/\(isShow ? "series" : "movie")/\(id).json")
        guard let meta = json["meta"] as? [String: Any], let name = meta["name"] as? String else { throw URLError(.cannotParseResponse) }
        let episodes = (meta["videos"] as? [[String: Any]] ?? []).compactMap { video -> OnlineInfo.Episode? in
            guard let season = video["season"] as? Int, let number = (video["episode"] ?? video["number"]) as? Int else { return nil }
            return .init(season: season, number: number, name: text(video["name"]), story: text(video["overview"]),
                         still: picture(video["thumbnail"]), aired: text(video["released"]).map { String($0.prefix(10)) })
        }
        return OnlineInfo(id: id, name: name, year: text(meta["releaseInfo"]) ?? text(meta["year"]),
                          story: text(meta["description"]), rating: text(meta["imdbRating"]),
                          genres: meta["genres"] as? [String] ?? meta["genre"] as? [String] ?? [], cast: meta["cast"] as? [String] ?? [],
                          poster: picture(meta["poster"]), background: picture(meta["background"]), logo: picture(meta["logo"]),
                          trailer: (meta["trailerStreams"] as? [[String: Any]])?.first.flatMap { text($0["ytId"]) },
                          episodes: isShow ? episodes : [])
    }

    private static func text(_ value: Any?) -> String? { (value as? String).flatMap { $0.isEmpty ? nil : $0 } }

    /// "Spider-Man: No Way Home" and "Spider Man No Way Home" are the same.
    static func isSame(_ one: String, _ other: String) -> Bool { plain(one) == plain(other) }

    /// "Se7en" is "Seven", and "Borat" the film with the long name, but "My Holiday Video" is not "My Norwegian Holiday".
    private static func isClose(_ one: String, _ other: String) -> Bool {
        let (one, other) = (plain(one), plain(other))
        return one.contains(other) || other.contains(one) || one.difference(from: other).count <= other.count / 2
    }

    private static func plain(_ name: String) -> String {
        name.replacingOccurrences(of: "&", with: "and").folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .filter { $0.isLetter || $0.isNumber }
    }

    /// The small posters are too soft for this screen.
    private static func picture(_ value: Any?) -> URL? {
        text(value).flatMap { URL(string: $0.replacingOccurrences(of: "/poster/small/", with: "/poster/medium/")) }
    }

    private static func get(_ path: String) async throws -> [String: Any] {
        guard let url = URL(string: "https://v3-cinemeta.strem.io/" + path) else { throw URLError(.badURL) }
        let (data, response) = try await URLSession.shared.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw URLError(.badServerResponse) }
        return json
    }
}

/// Who plays whom in a show, with photos. Free to use without an account if it is named. It gets the show's IMDb number only.
enum TVMaze {
    static func cast(_ id: String) async throws -> [OnlineInfo.Person] {
        guard let show = try await get("lookup/shows?imdb=\(id)") as? [String: Any], let number = show["id"] as? Int else { return [] }
        return (try await get("shows/\(number)/cast") as? [[String: Any]] ?? []).prefix(20).compactMap { entry -> OnlineInfo.Person? in
            guard let person = entry["person"] as? [String: Any], let name = person["name"] as? String else { return nil }
            let photo = ((person["image"] as? [String: Any])?["medium"] as? String).flatMap { URL(string: $0) }
            return .init(name: name, role: (entry["character"] as? [String: Any])?["name"] as? String, photo: photo)
        }
    }

    /// nil when it does not know the show.
    private static func get(_ path: String) async throws -> Any? {
        guard let url = URL(string: "https://api.tvmaze.com/" + path) else { throw URLError(.badURL) }
        let (data, response) = try await URLSession.shared.data(from: url)
        let status = (response as? HTTPURLResponse)?.statusCode
        if status == 404 { return nil }
        guard status == 200 else { throw URLError(.badServerResponse) }
        return try JSONSerialization.jsonObject(with: data)
    }
}

/// When the recap, the intro and the credits of an episode are, as timed by other viewers. No account.
/// It gets the show's IMDb number and the number of the episode.
enum IntroDB {
    static func parts(_ id: String, _ video: VideoName) async throws -> [Marks.Part] {
        guard let season = video.season, let episode = video.episode,
              let url = URL(string: "https://api.introdb.app/segments?imdb_id=\(id)&season=\(season)&episode=\(episode)") else { return [] }
        let (data, response) = try await URLSession.shared.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw URLError(.badServerResponse) }
        // With a scene after the credits, they are not the end.
        let hasMore = json["post_credits"] is [String: Any]
        return [("recap", "Recap"), ("intro", "Intro"), ("outro", "Credits")].compactMap { key, name in
            guard !(hasMore && name == "Credits"), let part = json[key] as? [String: Any],
                  let start = part["start_sec"] as? Double, let end = part["end_sec"] as? Double else { return nil }
            return .init(name: name, start: start, end: end)
        }
    }
}

/// Pictures kept on disk, so the library looks the same without internet. iPadOS may clear them when space runs out.
enum PictureStore {
    private static let memory = NSCache<NSURL, UIImage>()

    static func file(for key: String) -> URL {
        let folder = URL.cachesDirectory.appending(path: "pictures")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appending(path: SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined())
    }

    static func save(_ image: UIImage, to file: URL) async {
        await Task.detached { try? image.jpegData(compressionQuality: 0.8)?.write(to: file, options: .atomic) }.value
    }

    /// From a file, or from the internet the first time.
    static func picture(_ url: URL) async -> UIImage? {
        if let known = memory.object(forKey: url as NSURL) { return known }
        let image = await Task.detached { () -> UIImage? in
            let place = url.isFileURL ? url : file(for: url.absoluteString)
            if let data = try? Data(contentsOf: place) { return UIImage(data: data)?.preparingForDisplay() }
            guard !url.isFileURL, let (data, response) = try? await URLSession.shared.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode == 200, let image = UIImage(data: data) else { return nil }
            try? data.write(to: place, options: .atomic)
            return image.preparingForDisplay()
        }.value
        if let image { memory.setObject(image, forKey: url as NSURL) }
        return image
    }
}

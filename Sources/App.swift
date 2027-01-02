import Combine
import AVFoundation
import Engine
import Photos
import SwiftUI

@main
struct HDRPlayerApp: App {
    @StateObject private var player = Player()

    var body: some Scene {
        WindowGroup {
            LibraryView(player: player)
                .preferredColorScheme(.dark)
                .onOpenURL { player.open($0) }
        }
    }
}

/// Engine diagnostics, readable in the Files app. There is no Mac to attach a debugger from,
/// so this file is the only way to see why something failed to play.
enum Log {
    static let url = URL.documentsDirectory.appending(path: "player-log.txt")
    private static let queue = DispatchQueue(label: "log")
    private static let handle: FileHandle? = {
        // Keep the last run too: after a crash, that is the interesting one.
        let previous = URL.documentsDirectory.appending(path: "player-log-previous.txt")
        try? FileManager.default.removeItem(at: previous)
        try? FileManager.default.moveItem(at: url, to: previous)
        FileManager.default.createFile(atPath: url.path, contents: nil)
        return try? FileHandle(forWritingTo: url)
    }()

    static func write(_ line: String) {
        let stamped = "\(Date().formatted(.iso8601)) \(line)\n"
        queue.async { try? handle?.write(contentsOf: Data(stamped.utf8)) }
    }
}

/// What happens when a film ends.
enum PlayMode: String, CaseIterable {
    case nextEpisode = "Next Episode", playlist = "Playlist", repeatOne = "Repeat", once = "Play Once"
    static let key = "playMode"

    var label: String {
        switch self {
        case .nextEpisode: return "Next episode"
        case .playlist: return "Next in the list"
        case .repeatOne: return "Repeat"
        case .once: return "Stop"
        }
    }
}

@MainActor
final class Player: ObservableObject {
    let engine: AetherEngine
    let levels = Levels()
    /// The film playing and the ones around it in the app's folder.
    @Published private(set) var playlist: [URL] = []
    /// Kept from film to film, for watching a season at 1.25×.
    @Published private(set) var speed = 1.0
    /// Seconds the subtitles come later than the file says; negative is earlier.
    @Published var subtitleDelay = 0.0
    /// "Off" in the audio list. Lasts until a track is picked or the film is closed.
    @Published private(set) var isMuted = false
    static let spatialAudioKey = "spatialAudio"
    static let headphoneSurroundKey = "headphoneSurround"
    /// Speakers or headphones, which decides how surround gets to the ears.
    @Published private(set) var output = Player.currentOutput()
    @Published private(set) var url: URL?
    @Published private(set) var failure: String?
    @Published private(set) var usesDolbyVision = true
    /// Where the seek in progress is going, so quick repeated skips add up.
    private var seekTarget: Double?
    /// The film is cropped to cover the whole screen. Kept from episode to episode.
    @Published var fillsScreen = false
    /// When the film is an episode of a show in the library.
    @Published private(set) var episode: Library.Playing?
    @Published private(set) var marks = Marks()
    /// The next episode was turned down.
    @Published private(set) var staysHere = false
    private var online: [Marks.Part] = []
    /// For the picture over the time bar.
    private var frames: FrameExtractor?
    private var holdsScope = false
    /// The film playing, if it is on the laptop.
    private var source: SharedSource?
    @Published private(set) var isConnecting = false
    private var wasBackgrounded = false
    private var subscriptions = Set<AnyCancellable>()

    init() {
        EngineLog.handler = Log.write   // called on any thread; set before the engine, so its FFmpeg version line is kept
        engine = AetherEngine()
        engine.nativeAudioSessionActivationEnabled = true
        engine.backgroundPlaybackEnabled = false   // leaving the app pauses the film

        levels.fallbackVolume = { [engine] in engine.volume = $0 }

        engine.$state.removeDuplicates().sink { state in
            Log.write("[app] state \(state)")
            UIApplication.shared.isIdleTimerDisabled = state == .playing
        }.store(in: &subscriptions)
        // After the current change is published, since both of these load again.
        engine.$state.removeDuplicates().filter { $0 == .ended }.receive(on: DispatchQueue.main).sink { [weak self] _ in
            self?.filmEnded()
        }.store(in: &subscriptions)
        // The chapters and the length come in separately, some time into the load.
        engine.$mediaChapters.combineLatest(engine.$duration).receive(on: DispatchQueue.main).sink { [weak self] _ in
            self?.findMarks()
        }.store(in: &subscriptions)
        // Headphones put on or taken off during a film.
        NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                // Headphones taken off: iOS pauses, but the engine still means to play, and the reload below would
                // start the film aloud on the speakers. So tell it.
                let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
                if reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue { self?.engine.pause() }
                self?.outputChanged()
            }.store(in: &subscriptions)
        engine.$activeAudioDecoder.removeDuplicates().compactMap { $0 }.sink { Log.write("[app] sound: \($0), to \(Player.currentOutput())") }
            .store(in: &subscriptions)
        // Every load and audio change makes a new item, which starts with the system's own setting.
        engine.$currentAVPlayerItem.sink { Self.applySpatialAudio(to: $0) }.store(in: &subscriptions)
        engine.$hasFirstFrameReadyForDisplay.removeDuplicates().filter { $0 }.sink { [engine] _ in
            Log.write("[app] first frame: source \(engine.sourceVideoFormat), showing \(engine.videoFormat), route \(engine.videoRoute), DV profile \(engine.sourceDVProfile.map(String.init) ?? "none")")
        }.store(in: &subscriptions)
    }

    func open(_ newURL: URL, fromStart: Bool = false) {
        let fills = fillsScreen
        close()
        fillsScreen = fills
        // Held until close(), not just for the load: the engine can reopen the file mid-session.
        holdsScope = newURL.startAccessingSecurityScopedResource()
        url = newURL
        subtitleDelay = 0
        let library = Self.libraryFiles()
        playlist = library.contains(newURL) ? library : [newURL]
        let saved = UserDefaults.standard.double(forKey: Library.positionKey(newURL))
        load(from: saved > 0 && !fromStart ? saved : nil)
        episode = Library.shared.episode(at: newURL)
        if let episode { Library.shared.finishOneBefore(episode) }
        if let episode, let id = Library.shared.online[episode.show.id]?.id {
            Task {
                // Without an answer there is just no button.
                guard let found = try? await IntroDB.parts(id, episode.now.name), url == newURL else { return }
                online = found
                findMarks()
            }
        }
    }

    private func findMarks() {
        let duration = engine.duration
        let chapters = engine.mediaChapters.map { Marks.Part(name: $0.name, start: $0.startSeconds, end: $0.startSeconds + $0.durationSeconds) }
        let usual = creditsKey.flatMap { UserDefaults.standard.object(forKey: $0) as? Double }
        let found = episode == nil || duration <= 0 ? Marks() : Marks(chapters: chapters, online: online, usual: usual, duration: duration)
        guard found != marks else { return }
        marks = found
        func place(_ time: Double?) -> String { time.map { String(Int($0)) } ?? "unknown" }
        Log.write("[app] credits at \(place(found.credits)), early \(place(found.early)), of \(Int(duration)) s, chapters \(chapters.suffix(3).map(\.name))")
    }

    /// How long before the end the credits of this show begin, when its files mark them too late.
    private var creditsKey: String? { episode.map { "credits:" + $0.show.id } }

    /// The next episode, asked for with the button. Near the end that tells when the credits begin,
    /// and the show's other episodes offer theirs as early.
    func goToNext() {
        guard let next = episode?.next else { return }
        let time = engine.clock.currentTime, left = engine.duration - time
        guard engine.duration > 0, left < 300 || marks.isAlmostOver(at: time, duration: engine.duration) else { return open(next.url) }   // keeps its place
        if let creditsKey, left > 30, time < marks.nextEpisode(duration: engine.duration) { UserDefaults.standard.set(left, forKey: creditsKey) }
        playNext()
    }

    /// Turns the next episode down. If it was offered early, that was too early for this show.
    func stay() {
        staysHere = true
        if let creditsKey, engine.clock.currentTime < marks.credits ?? engine.duration - 30 { UserDefaults.standard.removeObject(forKey: creditsKey) }
    }

    func playNext() {
        guard let episode, let next = episode.next else { return }
        open(next.url)
        Library.shared.setWatched(true, episode.now)   // after open(), which stores how far it was watched
    }

    func close() {
        guard let url else { return }
        savePosition()
        setMuted(false)
        engine.stop()
        if holdsScope { url.stopAccessingSecurityScopedResource() }
        holdsScope = false
        if let source {
            Task { Log.write("[app] laptop: read at \(Int(await source.speed)) MB/s"); source.close() }
        }
        source = nil
        if let frames { Task { await frames.shutdown() } }
        frames = nil
        episode = nil
        online = []
        marks = Marks()
        staysHere = false
        fillsScreen = false
        self.url = nil
        failure = nil
    }

    private static func currentOutput() -> SoundOutput {
        guard let port = AVAudioSession.sharedInstance().currentRoute.outputs.first else { return .other }
        switch port.portType {
        case .builtInSpeaker: return .speakers
        // ponytail: a Bluetooth speaker counts as headphones too, the port does not tell them apart.
        case .headphones, .bluetoothA2DP, .bluetoothLE, .bluetoothHFP, .usbAudio:
            return port.isSpatialAudioEnabled ? .spatialHeadphones : .headphones
        default: return .other
        }
    }

    /// Headphones without Spatial Audio of their own can get surround made for two ears. Off until asked for: it takes
    /// only the 5.1 part of Dolby Digital Plus Atmos, which is otherwise left for Apple to play.
    private var headphoneShaping: AudioShaping {
        AudioShaping(binaural: UserDefaults.standard.bool(forKey: Self.headphoneSurroundKey) && output == .headphones)
    }

    /// Also for the switch. The engine reloads at the same place if this changes anything.
    func applyHeadphoneSurround() {
        if url != nil { engine.setAudioShaping(headphoneShaping) }
    }

    private func outputChanged() {
        let now = Self.currentOutput()
        guard now != output else { return }
        output = now
        Log.write("[app] sound goes to \(now)")
        applyHeadphoneSurround()
    }

    /// The picture at a place in the film, or just before it.
    func preview(at seconds: Double) async -> CGImage? {
        if frames == nil, let url { frames = url.isFileURL ? FrameExtractor(url: url) : engine.makeFrameExtractor() }
        // Some files do not start at 0.
        return await frames?.thumbnail(at: max(seconds + engine.clock.sourceTime - engine.clock.currentTime, 0), maxWidth: 880)
    }

    func togglePlay() {
        // `.ended` is terminal in the engine, so replaying means loading again.
        if engine.state == .ended { load(from: nil) } else { engine.togglePlayPause() }
    }

    /// The language is remembered, so the next episode starts with the same subtitles. nil is off.
    func selectSubtitle(_ track: TrackInfo?) {
        if let track { engine.selectSubtitleTrack(index: track.id) } else { engine.clearSubtitle() }
        UserDefaults.standard.set(track.map { Self.language($0) ?? "und" }, forKey: Self.subtitleLanguageKey)
        UserDefaults.standard.set(track?.isHearingImpaired, forKey: Self.subtitleSDHKey)
        UserDefaults.standard.set(track?.isForced, forKey: Self.subtitleForcedKey)
    }

    /// The engine finds the language again. This finds the same kind of track in it, and a track that does not say its language.
    private func restoreSubtitle() {
        let defaults = UserDefaults.standard
        guard defaults.string(forKey: Self.subtitleLanguageKey) != nil else { return }
        func isSameKind(_ track: TrackInfo) -> Bool {
            track.isHearingImpaired == defaults.bool(forKey: Self.subtitleSDHKey) && track.isForced == defaults.bool(forKey: Self.subtitleForcedKey)
        }
        let active = engine.subtitleTracks.first { $0.id == engine.activeSubtitleTrackIndex }
        if let active, isSameKind(active) { return }
        let wanted = engine.subtitleTracks.first { Self.language($0) == active.flatMap(Self.language) && isSameKind($0) && !$0.isCommentary }
        if let wanted { engine.selectSubtitleTrack(index: wanted.id) }
    }

    /// Remembered like that of the subtitles.
    func selectAudio(_ track: TrackInfo) {
        setMuted(false)
        if track.id != engine.activeAudioTrackIndex { engine.selectAudioTrack(index: track.id) }
        if let language = Self.language(track) { UserDefaults.standard.set(language, forKey: Self.audioLanguageKey) }
    }

    nonisolated private static func language(_ track: TrackInfo) -> String? { track.language.flatMap { ["", "und"].contains($0) ? nil : $0 } }

    func setMuted(_ muted: Bool) {
        isMuted = muted
        engine.volume = muted ? 0 : 1
    }

    /// Whether surround sound may be spread around you on headphones and the iPad's speakers.
    static func applySpatialAudio(to item: AVPlayerItem?) {
        let on = UserDefaults.standard.object(forKey: spatialAudioKey) as? Bool ?? true
        item?.allowedAudioSpatializationFormats = on ? .multichannel : []
    }

    func setSpeed(_ newSpeed: Double) {
        speed = min(max(newSpeed, 0.5), Double(engine.maxSupportedRate))
        engine.setRate(Float(speed))
    }

    /// Saves the picture on screen to Photos.
    func takeScreenshot() async -> Bool {
        guard let frame = await engine.captureDisplayedFrame() else { return false }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: UIImage(cgImage: frame.image))
            }
            return true
        } catch {
            Log.write("[app] screenshot not saved: \(error)")
            return false
        }
    }

    private func filmEnded() {
        // The next episode may have been started since.
        guard engine.state == .ended else { return }
        switch UserDefaults.standard.string(forKey: PlayMode.key).flatMap(PlayMode.init) ?? .nextEpisode {
        case .once: break
        case .repeatOne: load(from: nil)
        case .nextEpisode: if !staysHere { playNext() }
        case .playlist:
            if staysHere { return }
            if episode?.next != nil { playNext(); return }
            guard let url, let index = playlist.firstIndex(of: url), index + 1 < playlist.count else { return }
            open(playlist[index + 1])
        }
    }

    /// In the app's folder and on the laptop. A film that is in both plays from the iPad.
    static func libraryFiles() -> [URL] {
        let all = FileManager.default.enumerator(
            at: .documentsDirectory, includingPropertiesForKeys: [.isRegularFileKey], options: .skipsHiddenFiles)
        let here = (all?.allObjects as? [URL] ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
            .filter { !["txt", "srt", "nfo", "jpg", "png"].contains($0.pathExtension.lowercased()) }
        let names = Set(here.map(\.lastPathComponent))
        return (here + Laptop.shared.files.keys.filter { !names.contains($0.lastPathComponent) })
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    func skip(_ seconds: Double) {
        guard engine.duration > 0 else { return }
        let target = min(max((seekTarget ?? engine.clock.currentTime) + seconds, 0), engine.duration)
        seekTarget = target
        Task { await seek(to: target) }
    }

    func seek(to target: Double) async {
        seekTarget = target
        await engine.seek(to: target)
        if seekTarget == target { seekTarget = nil }
    }

    /// Off plays the ordinary HDR10 picture inside the same file, for comparing the two.
    func setDolbyVision(_ on: Bool) {
        guard on != usesDolbyVision else { return }
        usesDolbyVision = on
        Task {
            do {
                try await engine.reloadAtCurrentPosition { $0.dolbyVisionHandling = on ? .automatic : .baseLayerOnly }
                Log.write("[app] Dolby Vision \(on ? "on" : "off"), showing \(engine.videoFormat)")
            } catch is CancellationError {} catch {
                Log.write("[app] could not switch Dolby Vision: \(error)")
                usesDolbyVision = !on
            }
        }
    }

    func scenePhaseChanged(_ phase: ScenePhase) {
        if phase == .background {
            wasBackgrounded = true
            savePosition()
        } else if phase == .active, wasBackgrounded {
            wasBackgrounded = false
            // The engine drops a long-paused video pipeline in the background and leaves the
            // rebuild to the app; without this you come back to a dead black screen.
            guard url != nil, engine.playbackBackend == .none, engine.state == .paused else { return }
            Task {
                do { try await engine.reloadAtCurrentPosition() } catch is CancellationError {} catch {
                    failure = error.localizedDescription
                }
            }
        }
    }

    private func load(from start: Double?) {
        guard let target = url else { return }
        failure = nil
        seekTarget = nil
        usesDolbyVision = true
        Task {
            do {
                var options = LoadOptions()
                options.generatesBackgroundScrubPreviews = false   // preview(at:) makes its own
                output = Self.currentOutput()
                // HDMI and AirPlay keep the engine's usual sound: it is not known what gets through them in full.
                if output != .other {
                    options.audioBridgeMode = .lossless   // 7.1 stays 7.1
                    options.objectAudioRendering = .render(.l714)   // TrueHD Atmos and DTS:X keep their heights
                }
                options.audioShaping = headphoneShaping
                if let language = UserDefaults.standard.string(forKey: Self.subtitleLanguageKey) {
                    options.preferredSubtitleLanguages = [language]
                }
                if let language = UserDefaults.standard.string(forKey: Self.audioLanguageKey) {
                    options.preferredAudioLanguages = [language]
                }
                if target.scheme == "smb", source == nil {
                    isConnecting = true
                    defer { isConnecting = false }
                    let opened = try await Laptop.shared.open(target)
                    guard url == target, source == nil else { opened.close(); return }   // closed in the meantime
                    source = opened
                }
                let media = source.map { MediaSource.custom($0.reader()) } ?? .url(target)
                try await engine.load(source: media, startPosition: start, options: options)
                guard url == target else { return }
                if speed != 1 { engine.setRate(Float(speed)) }
                restoreSubtitle()
            } catch is CancellationError {
                // A newer load replaced this one.
            } catch {
                Log.write("[app] load failed: \(error)")
                if url == target { failure = error.localizedDescription }
            }
        }
    }

    private func savePosition() {
        let time = engine.clock.currentTime
        guard let url, engine.duration > 0 else { return }
        let finished = engine.state == .ended || time > engine.duration * 0.95 || time >= marks.credits ?? .infinity
        // Time is still 0 while loading, and a brief look should not undo what is stored.
        guard finished || time > 60 else { return }
        UserDefaults.standard.set(finished ? 0 : time, forKey: Library.positionKey(url))
        UserDefaults.standard.set(marks.isAlmostOver(at: time, duration: engine.duration), forKey: Library.almostOverKey(url))
        UserDefaults.standard.set(Date.now, forKey: Library.playedKey(url))
    }

    private static let subtitleLanguageKey = "subtitleLanguage"
    private static let subtitleSDHKey = "subtitleSDH"
    private static let subtitleForcedKey = "subtitleForced"
    private static let audioLanguageKey = "audioLanguage"
}

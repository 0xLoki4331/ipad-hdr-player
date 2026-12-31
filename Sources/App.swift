import Combine
import AVFoundation
import Engine
import Photos
import SwiftUI
import UniformTypeIdentifiers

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
    case once = "Play Once", playlist = "Playlist", repeatOne = "Repeat"
    static let key = "playMode"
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
    @Published private(set) var url: URL?
    @Published private(set) var failure: String?
    @Published private(set) var usesDolbyVision = true
    /// Where the seek in progress is going, so quick repeated skips add up.
    private var seekTarget: Double?
    private var holdsScope = false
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
        // Every load and audio change makes a new item, which starts with the system's own setting.
        engine.$currentAVPlayerItem.sink { Self.applySpatialAudio(to: $0) }.store(in: &subscriptions)
        engine.$hasFirstFrameReadyForDisplay.removeDuplicates().filter { $0 }.sink { [engine] _ in
            Log.write("[app] first frame: source \(engine.sourceVideoFormat), showing \(engine.videoFormat), route \(engine.videoRoute), DV profile \(engine.sourceDVProfile.map(String.init) ?? "none")")
        }.store(in: &subscriptions)
    }

    func open(_ newURL: URL) {
        close()
        // Held until close(), not just for the load: the engine can reopen the file mid-session.
        holdsScope = newURL.startAccessingSecurityScopedResource()
        url = newURL
        subtitleDelay = 0
        let library = Self.libraryFiles()
        playlist = library.contains(newURL) ? library : [newURL]
        let saved = UserDefaults.standard.double(forKey: Self.positionKey(newURL))
        load(from: saved > 0 ? saved : nil)
    }

    func close() {
        guard let url else { return }
        savePosition()
        setMuted(false)
        engine.stop()
        if holdsScope { url.stopAccessingSecurityScopedResource() }
        holdsScope = false
        self.url = nil
        failure = nil
    }

    func togglePlay() {
        // `.ended` is terminal in the engine, so replaying means loading again.
        if engine.state == .ended { load(from: nil) } else { engine.togglePlayPause() }
    }

    /// The language is remembered, so the next episode starts with the same subtitles. nil is off.
    func selectSubtitle(_ track: TrackInfo?) {
        if let track { engine.selectSubtitleTrack(index: track.id) } else { engine.clearSubtitle() }
        UserDefaults.standard.set(track?.language, forKey: Self.subtitleLanguageKey)
    }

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
        switch UserDefaults.standard.string(forKey: PlayMode.key).flatMap(PlayMode.init) ?? .once {
        case .once: break
        case .repeatOne: load(from: nil)
        case .playlist:
            guard let url, let index = playlist.firstIndex(of: url), index + 1 < playlist.count else { return }
            open(playlist[index + 1])
        }
    }

    static func libraryFiles() -> [URL] {
        let all = FileManager.default.enumerator(
            at: .documentsDirectory, includingPropertiesForKeys: [.isRegularFileKey], options: .skipsHiddenFiles)
        return (all?.allObjects as? [URL] ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
            .filter { !["txt", "srt", "nfo", "jpg", "png"].contains($0.pathExtension.lowercased()) }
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
                if let language = UserDefaults.standard.string(forKey: Self.subtitleLanguageKey) {
                    options.preferredSubtitleLanguages = [language]
                }
                try await engine.load(url: target, startPosition: start, options: options)
                if speed != 1 { engine.setRate(Float(speed)) }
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
        // time is still 0 while loading; saving then would wipe the stored position
        guard let url, engine.duration > 0, time > 1 else { return }
        let finished = engine.state == .ended || time > engine.duration * 0.95
        UserDefaults.standard.set(finished ? 0 : time, forKey: Self.positionKey(url))
    }

    private static let subtitleLanguageKey = "subtitleLanguage"

    // ponytail: keyed by file name, so two different files with the same name share a position.
    private static func positionKey(_ url: URL) -> String { "position:" + url.lastPathComponent }
}

struct LibraryView: View {
    @ObservedObject var player: Player
    @Environment(\.scenePhase) private var scenePhase
    @State private var files: [URL] = []
    @State private var importing = false
    @State private var askingURL = false
    @State private var urlText = ""

    var body: some View {
        NavigationStack {
            List(files, id: \.self) { file in
                let name = displayTitle(file.lastPathComponent)
                Button { player.open(file) } label: {
                    Label {
                        Text(name.title)
                        if let detail = name.detail { Text(detail) }
                    } icon: { Image(systemName: "film") }
                }
            }
            .overlay {
                if files.isEmpty {
                    ContentUnavailableView("No videos yet", systemImage: "film.stack", description: Text(
                        "Copy videos into On My iPad › HDR Player in the Files app, or tap Open File."))
                }
            }
            .navigationTitle("HDR Player")
            .refreshable { refresh() }
            .toolbar {
                // Pushed, not another cover: a film opened from the Files app could not cover a cover.
                NavigationLink { LookPage(player: player) } label: { Label("Look and Animations", systemImage: "wand.and.stars") }
                Button("Open URL", systemImage: "link") { askingURL = true }
                Button("Open File", systemImage: "folder") { importing = true }
            }
        }
        // .item rather than .movie: iPadOS greys out containers it does not recognise.
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item]) { result in
            if case .success(let url) = result { player.open(url) }
        }
        .alert("Open URL", isPresented: $askingURL) {
            TextField("http://192.168.1.10:8000/movie.mkv", text: $urlText)
                .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Play") {
                if let url = URL(string: urlText.trimmingCharacters(in: .whitespaces)),
                   ["http", "https"].contains(url.scheme?.lowercased()) { player.open(url) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .fullScreenCover(isPresented: Binding(get: { player.url != nil }, set: { if !$0 { player.close() } })) {
            PlayerScreen(player: player, engine: player.engine)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            player.scenePhaseChanged(phase)
            if phase == .active { refresh() }
        }
        .onAppear {
            // Used by Tests/UITests.swift; a simulator app can read the Mac's files.
            if let path = UserDefaults.standard.string(forKey: "autoplay") {
                player.open(URL(filePath: path))
            }
        }
    }

    private func refresh() { files = Player.libraryFiles() }
}

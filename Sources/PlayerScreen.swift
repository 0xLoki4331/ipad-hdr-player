import Engine
import SwiftUI

extension Glass {
    /// For the controls on the film. The regular glass puts a white haze on a dark picture, which is glaring in HDR.
    static let film = Glass.clear.tint(.black.opacity(0.3))
    /// With text to read on it.
    static let panel = Glass.regular.tint(.black.opacity(0.3))
}

/// The panels that open in a corner over the player. Playback and subtitles are the two tabs of the settings.
enum Panel { case tracks, playback, subtitles, queue }

struct PlayerScreen: View {
    @ObservedObject var player: Player
    @ObservedObject var engine: AetherEngine
    @State private var showControls = true
    /// Changes on every interaction, which restarts the auto-hide countdown.
    @State private var lastTouch = Date()
    @State private var panel: Panel?
    @State private var isScrubbing = false
    @State private var pinch = 1.0
    @State private var screen = CGSize.zero
    @AppStorage(skipIntervalKey) private var interval = 10
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isStyling: Bool { panel == .subtitles }

    var body: some View {
        ZStack {
            Color.black.onGeometryChange(for: CGSize.self) { $0.size } action: { screen = $0 }
            AetherPlayerSurface(engine: engine).scaleEffect(zoom).animation(.smooth(duration: 0.3), value: zoom)
            SubtitleLayer(engine: engine, clock: engine.clock, delay: player.subtitleDelay,
                          lifted: controlsVisible && !isStyling, showsSample: isStyling)
            // Off the screen, because even at 2% its knob shows over a dark film. Not hidden or at zero
            // opacity: the system would then bring up its own volume bar.
            SystemVolumeView(view: player.levels.volumeView).frame(width: 1, height: 1).opacity(0.02).offset(x: -3000)
                .allowsHitTesting(false).accessibilityHidden(true)
            // Barely dims the picture behind the controls, but not while styling subtitles: their brightness has
            // to be judged against the real picture.
            Color.black.opacity(controlsVisible && !isStyling ? 0.12 : 0).allowsHitTesting(false)
            TouchSurface(player: player, showsSkipBadge: !controlsVisible, pinch: $pinch) { showControls = !controlsVisible; lastTouch = .now }
            if let message = player.failure ?? engineError {
                ContentUnavailableView("Can't play this", systemImage: "exclamationmark.triangle",
                                       description: Text(message)).allowsHitTesting(false)
            } else if isWaiting || player.isConnecting {
                ProgressView().controlSize(.large).tint(.white).allowsHitTesting(false)
                    // A skip lands well before this, and should not flash a spinner.
                    .transition(.asymmetric(insertion: .opacity.animation(.easeIn(duration: 0.2).delay(0.6)), removal: .identity))
            }
            controls.allowsHitTesting(controlsVisible)
            if panel == nil, !isScrubbing {
                Prompts(player: player, engine: engine, clock: engine.clock)
                    .padding(.trailing, 65).padding(.bottom, controlsVisible ? 100 : 44)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }
            if let panel {
                panelLayer(panel).transition(grow(from: panel == .queue ? .topTrailing : .bottomTrailing))
            }
            FormatBadge(player: player, engine: engine)
            LevelBar(levels: player.levels)
                .padding(.top, 39).padding(.trailing, controlsVisible ? 80 : 20)   // clear of the round button
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        }
        .foregroundStyle(.white)
        .animation(.smooth(duration: 0.35), value: controlsVisible)
        .animation(.bouncy(duration: 0.4), value: panel)
        .ignoresSafeArea()
        .statusBarHidden(!controlsVisible)
        .persistentSystemOverlays(controlsVisible ? .automatic : .hidden)
        .defersSystemGestures(on: .vertical)   // so a brightness swipe does not pull down Control Center
        .task(id: lastTouch) {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled, engine.state == .playing, !isScrubbing { showControls = false }
        }
        .onChange(of: isScrubbing) { lastTouch = .now }
        .onChange(of: panel) { showControls = true; lastTouch = .now }
        .onChange(of: engine.state) { lastTouch = .now }
        .onChange(of: player.url) { panel = nil }
    }

    /// Can be hidden while a film plays or is paused. Otherwise always there, so Close is never out of reach.
    private var controlsVisible: Bool {
        if showControls || panel != nil { return true }
        switch engine.state {
        case .playing, .paused, .seeking: return false
        default: return true
        }
    }

    /// 1 shows the whole picture. The most crops just enough of it to leave no black bars.
    /// ponytail: bars that are part of the picture itself stay; the engine can find those if it matters.
    private var zoom: Double {
        let width = Double(engine.sourceVideoWidth), height = Double(engine.sourceVideoHeight)
        guard width > 0, height > 0, screen.width > 0, screen.height > 0 else { return 1 }
        let ratio = (width / height) / (screen.width / screen.height)
        let most = max(ratio, 1 / ratio)
        return min(max((player.fillsScreen ? most : 1) * pinch, 1), most)
    }

    private var engineError: String? {
        if case .error(let message) = engine.state { return message }
        return nil
    }

    private var isWaiting: Bool {
        switch engine.playbackPhase {
        case .loading, .seeking, .rebuffering, .stalled: return true
        default: return false
        }
    }

    // MARK: Controls

    private var controls: some View {
        GlassEffectContainer(spacing: 0) {
            VStack {
                if controlsVisible {
                    HStack {
                        round { icon("Close", "xmark") { player.close() } }
                        Spacer()
                        round { icon("Now playing", "play.square.stack") { panel = .queue } }
                    }
                    .padding(.horizontal, 20)
                    .transition(slide(-40))
                }
                Spacer()
                if controlsVisible {
                    if let url = player.url {
                        NowPlaying(url: url).id(url)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 87).padding(.bottom, 6)
                            .opacity(isStyling || isScrubbing ? 0 : 1)   // the preview picture comes up there
                            .animation(.smooth(duration: 0.2), value: isScrubbing)
                            .transition(slide(40))
                    }
                    HStack(spacing: 16) {
                        pill {
                            icon("Back \(interval) seconds", "gobackward.\(interval)", motion: .back) { player.skip(-Double(interval)) }
                            icon(engine.state == .playing ? "Pause" : "Play",
                                 engine.state == .playing ? "pause.fill" : "play.fill", size: 24, motion: .replace) { player.togglePlay() }
                            icon("Forward \(interval) seconds", "goforward.\(interval)", motion: .forward) { player.skip(Double(interval)) }
                            if player.episode?.next != nil { icon("Next episode", "forward.end.fill") { player.goToNext() } }
                        }
                        Scrubber(player: player, engine: engine, clock: engine.clock, isScrubbing: $isScrubbing)
                            .id(player.url)   // a drag does not go on into the next episode
                        pill {
                            icon("Settings", "switch.2") { panel = .playback }
                            icon("Audio and subtitles", "list.bullet") { panel = .tracks }
                        }
                    }
                    .padding(.horizontal, 65)
                    .opacity(isStyling ? 0 : 1)   // the text being moved may sit right there
                    .transition(slide(40))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)   // the same size with the rows gone
        }
        .padding(.top, 37).padding(.bottom, 38)
    }

    private func pill(@ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 0, content: content).glassEffect(.film.interactive(), in: .capsule)
    }

    private func round(@ViewBuilder _ content: () -> some View) -> some View {
        content().frame(width: 45, height: 45).glassEffect(.film.interactive(), in: .circle)
    }

    private func icon(_ title: String, _ symbol: String, size: Double = 18, motion: IconButton.Motion = .bounce,
                      action: @escaping () -> Void) -> some View {
        IconButton(title: title, symbol: symbol, size: size, motion: motion) { action(); lastTouch = .now }
    }

    /// Controls glide in from the edge they sit at.
    private func slide(_ distance: Double) -> AnyTransition {
        reduceMotion ? AnyTransition.opacity : AnyTransition.offset(y: distance).combined(with: .opacity)
    }

    /// Panels grow out of the corner their button is in.
    private func grow(from corner: UnitPoint) -> AnyTransition {
        reduceMotion ? AnyTransition.opacity : AnyTransition.scale(scale: 0.8, anchor: corner).combined(with: .opacity)
    }

    // MARK: Panels

    private func panelLayer(_ open: Panel) -> some View {
        ZStack(alignment: open == .queue ? .topTrailing : .bottomTrailing) {
            Color.clear.contentShape(Rectangle()).onTapGesture { panel = nil }
                .accessibilityLabel("Close panel").accessibilityAddTraits(.isButton)
            Group {
                switch open {
                case .tracks: TracksPanel(player: player, engine: engine)
                case .queue: QueuePanel(player: player, engine: engine)
                case .playback, .subtitles: SettingsPanel(player: player, engine: engine, page: $panel)
                }
            }
            .frame(width: open == .tracks ? 348 : 369)
            .clipShape(.rect(cornerRadius: 36))
            .glassEffect(.panel, in: .rect(cornerRadius: 36))
            .padding(.horizontal, 10).padding(.top, 37).padding(.bottom, 38)
        }
    }
}

/// What is playing, over the time bar: the episode or the year, and the name.
private struct NowPlaying: View {
    let url: URL
    @ObservedObject private var library = Library.shared

    var body: some View {
        let online = library.titles.first { $0.videos.contains { $0.url == url } }.flatMap { library.online[$0.id] }
        let file = displayTitle(url.lastPathComponent)
        VStack(alignment: .leading, spacing: 2) {
            if let season = file.season, let episode = file.episode {
                let name = online?.episodes.first { $0.season == season && $0.number == episode }?.name
                Text(["S\(season) E\(episode)", name].compactMap { $0 }.joined(separator: " · ")).font(.subheadline.weight(.medium))
            } else if let year = online?.year ?? file.year {
                Text(year).font(.subheadline.weight(.medium))
            }
            Text(online?.name ?? file.title).font(.title2.bold())
        }
        .lineLimit(1).shadow(color: .black.opacity(0.6), radius: 5)
        .allowsHitTesting(false)   // a tap hides the controls, like everywhere on the film
        .accessibilityElement(children: .combine)
    }
}

/// Moves when tapped: the skip arrows turn their own way, play and pause change into each other, the rest bounce.
private struct IconButton: View {
    enum Motion { case bounce, forward, back, replace }
    let title: String
    let symbol: String
    let size: Double
    let motion: Motion
    let action: () -> Void
    @State private var taps = 0

    var body: some View {
        Button { taps += 1; action() } label: {
            Image(systemName: symbol).font(.system(size: size, weight: .medium)).shadow(color: .black.opacity(0.35), radius: 4)
                .contentTransition(.symbolEffect(.replace))
                .animation(.snappy, value: symbol)
                .symbolEffect(.bounce, value: motion == .bounce ? taps : 0)
                .symbolEffect(.rotate.clockwise.byLayer, value: motion == .forward ? taps : 0)
                .symbolEffect(.rotate.counterClockwise.byLayer, value: motion == .back ? taps : 0)
                .frame(width: 50, height: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(title)
    }
}

/// Separate view so the 10 Hz clock redraws only this, not the whole player.
private struct Scrubber: View {
    let player: Player
    @ObservedObject var engine: AetherEngine
    @ObservedObject var clock: PlaybackClock
    @Binding var isScrubbing: Bool
    @State private var target: Double?
    @GestureState private var dragging = false
    /// The film at the finger.
    @State private var picture: CGImage?
    @State private var width = 0.0
    @State private var line = CGRect.zero

    var body: some View {
        let time = min(target ?? clock.currentTime, end)
        HStack(spacing: 14) {
            Text(timecode(time))
            GeometryReader { geo in
                Capsule().fill(.white.opacity(0.25))
                    .overlay(alignment: .leading) { Rectangle().fill(.white).frame(width: geo.size.width * time / end) }
                    .clipShape(Capsule())
                    .frame(height: dragging ? 12 : 6)
                    .frame(maxHeight: .infinity).contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .updating($dragging) { _, state, _ in state = true }
                        .onChanged { target = min(max($0.location.x / geo.size.width, 0), 1) * end })
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("scrubber")) } action: { line = $0 }
            Text("-" + timecode(end - time))
        }
        .font(.body.monospacedDigit())
        .padding(.horizontal, 28).frame(height: 44)
        .glassEffect(.film.interactive(), in: .capsule)
        .coordinateSpace(.named("scrubber"))
        .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
        .overlay(alignment: .bottomLeading) {
            if dragging {
                preview(time).offset(x: previewPlace(time), y: -58)
                    .transition(.scale(scale: 0.85, anchor: .bottom).combined(with: .opacity))
            }
        }
        .animation(.bouncy(duration: 0.3), value: dragging)
        .task(id: dragging) {
            guard dragging else { return }
            picture = nil
            var shown = -1.0
            // One at a time, always for where the finger is by then.
            while !Task.isCancelled {
                if let target, abs(target - shown) >= 1 {
                    shown = target
                    if let found = await player.preview(at: target), !Task.isCancelled { picture = found }
                }
                try? await Task.sleep(for: .seconds(0.03))
            }
        }
        // Not onEnded: that is never called when the system cancels a drag, which would leave the bar stuck.
        .onChange(of: dragging) {
            isScrubbing = dragging
            guard !dragging, let chosen = target else { return }
            Task {
                await player.seek(to: chosen)
                if target == chosen { target = nil }   // after the seek, so the bar does not jump back meanwhile
            }
        }
        .onDisappear { isScrubbing = false }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Position")
        .accessibilityValue(timecode(time))
        .accessibilityAdjustableAction { player.skip($0 == .increment ? 10 : -10) }
    }

    private static let previewWidth = 440.0

    /// Over the finger, but not past the ends of the bar.
    private func previewPlace(_ time: Double) -> Double {
        let middle = Double(line.minX) + Double(line.width) * time / end
        return min(max(middle - Self.previewWidth / 2, 0), max(width - Self.previewWidth, 0))
    }

    private func preview(_ time: Double) -> some View {
        VStack(spacing: 8) {
            if let picture {
                Image(decorative: picture, scale: 1).resizable().scaledToFit()
                    .clipShape(.rect(cornerRadius: 14))
                    .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.25)) }
                    .shadow(color: .black.opacity(0.5), radius: 14)
                    // Fixed, not max: an overlay only offers the height of the bar, which shrank the picture to a sliver.
                    .frame(width: Self.previewWidth, height: 300, alignment: .bottom)
            }
            Text(timecode(time)).font(.title3.bold().monospacedDigit()).shadow(color: .black.opacity(0.8), radius: 4)
        }
        .frame(width: Self.previewWidth).allowsHitTesting(false)
    }

    private var end: Double { max(engine.duration, 1) }
}

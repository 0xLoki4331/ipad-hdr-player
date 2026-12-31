import Engine
import SwiftUI

/// The panels that open in a corner over the player. Position and appearance are pages of the settings.
enum Panel { case tracks, settings, position, appearance, queue }

struct PlayerScreen: View {
    @ObservedObject var player: Player
    @ObservedObject var engine: AetherEngine
    @State private var showControls = true
    /// Changes on every interaction, which restarts the auto-hide countdown.
    @State private var lastTouch = Date()
    @State private var panel: Panel?
    @AppStorage(skipIntervalKey) private var interval = 10
    var look = Look()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isStyling: Bool { [.settings, .position, .appearance].contains(panel) }

    var body: some View {
        ZStack {
            Color.black
            AetherPlayerSurface(engine: engine)
            SubtitleLayer(engine: engine, clock: engine.clock, delay: player.subtitleDelay,
                          lifted: controlsVisible && panel != .position, showsSample: isStyling)
            // Off the screen, because even at 2% its knob shows over a dark film. Not hidden or at zero
            // opacity: the system would then bring up its own volume bar.
            SystemVolumeView(view: player.levels.volumeView).frame(width: 1, height: 1).opacity(0.02).offset(x: -3000)
                .allowsHitTesting(false).accessibilityHidden(true)
            // Barely dims the picture behind the controls, but not while styling subtitles: their brightness has
            // to be judged against the real picture.
            Color.black.opacity(controlsVisible && !isStyling ? 0.12 : 0).allowsHitTesting(false)
            TouchSurface(player: player, showsSkipBadge: !controlsVisible) { showControls = !controlsVisible; lastTouch = .now }
            if let message = player.failure ?? engineError {
                ContentUnavailableView("Can't play this", systemImage: "exclamationmark.triangle",
                                       description: Text(message)).allowsHitTesting(false)
            } else if isWaiting {
                ProgressView().controlSize(.large).tint(.white).allowsHitTesting(false)
                    // A skip lands well before this, and should not flash a spinner.
                    .transition(.asymmetric(insertion: .opacity.animation(.easeIn(duration: 0.2).delay(0.6)), removal: .identity))
            }
            controls.allowsHitTesting(controlsVisible)
            if let panel {
                panelLayer(panel).arrives(look.panelEntrance, from: CGSize(width: 390, height: 0),
                                          corner: panel == .queue ? .topTrailing : .bottomTrailing, reduceMotion: reduceMotion)
            }
            FormatBadge(player: player, engine: engine)
            LevelBar(levels: player.levels)
                .padding(.top, 39).padding(.trailing, controlsVisible ? 80 : 20)   // clear of the round button
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        }
        .foregroundStyle(.white)
        .animation(look.controlsFeel.animation(look.controlsDuration), value: controlsVisible)
        .animation(look.panelFeel.animation(look.panelDuration), value: panel)
        .ignoresSafeArea()
        .statusBarHidden(!controlsVisible)
        .persistentSystemOverlays(controlsVisible ? .automatic : .hidden)
        .defersSystemGestures(on: .vertical)   // so a brightness swipe does not pull down Control Center
        .task(id: lastTouch) {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled, engine.state == .playing { showControls = false }
        }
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
                    .arrives(look.controlsEntrance, from: CGSize(width: 0, height: -40), corner: .top, reduceMotion: reduceMotion)
                }
                Spacer()
                if controlsVisible {
                    HStack(spacing: 16) {
                        pill {
                            icon("Back \(interval) seconds", "gobackward.\(interval)", motion: .back) { player.skip(-Double(interval)) }
                            icon(engine.state == .playing ? "Pause" : "Play",
                                 engine.state == .playing ? "pause.fill" : "play.fill", size: 24, motion: .replace) { player.togglePlay() }
                            icon("Forward \(interval) seconds", "goforward.\(interval)", motion: .forward) { player.skip(Double(interval)) }
                        }
                        Scrubber(player: player, engine: engine, clock: engine.clock) { lastTouch = .now }
                            .padding(.horizontal, 28).frame(height: 44)
                            .glassEffect(.regular.interactive(), in: .capsule)
                        pill {
                            icon("Settings", "switch.2") { panel = .settings }
                            icon("Audio and subtitles", "list.bullet") { panel = .tracks }
                        }
                    }
                    .padding(.horizontal, 65)
                    .opacity(panel == .position ? 0 : 1)   // the text being moved may sit right there
                    .arrives(look.controlsEntrance, from: CGSize(width: 0, height: 40), corner: .bottom, reduceMotion: reduceMotion)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)   // the same size with the rows gone
        }
        .padding(.top, 37).padding(.bottom, 38)
    }

    private func pill(@ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 0, content: content).glassEffect(.regular.interactive(), in: .capsule)
    }

    private func round(@ViewBuilder _ content: () -> some View) -> some View {
        content().frame(width: 45, height: 45).glassEffect(.regular.interactive(), in: .circle)
    }

    private func icon(_ title: String, _ symbol: String, size: Double = 18, motion: IconButton.Motion = .tap,
                      action: @escaping () -> Void) -> some View {
        IconButton(title: title, symbol: symbol, size: size, motion: motion) { action(); lastTouch = .now }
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
                case .settings, .position, .appearance: SettingsPanel(player: player, engine: engine, page: $panel)
                }
            }
            .frame(width: open == .tracks ? 348 : 369)
            .clipShape(.rect(cornerRadius: 36))
            .glassEffect(.regular, in: .rect(cornerRadius: 36))
            .padding(.horizontal, 10).padding(.top, 37).padding(.bottom, 38)
        }
    }
}

/// Moves when tapped: the skip arrows turn their own way, play and pause change into each other, the rest
/// do what was chosen on the preview page.
struct IconButton: View {
    enum Motion { case tap, forward, back, replace }
    let title: String
    let symbol: String
    var size = 18.0
    var motion = Motion.tap
    let action: () -> Void
    var look = Look()
    @State private var taps = 0
    /// Counted per effect, so that choosing another does not set any off.
    @State private var effects: [TapEffect: Int] = [:]

    var body: some View {
        Button {
            taps += 1
            if motion == .tap { effects[look.tapEffect, default: 0] += 1 }
            action()
        } label: {
            Image(systemName: symbol).font(.system(size: size, weight: .medium))
                .contentTransition(look.playSwap.transition)
                .animation(.snappy, value: symbol)
                .symbolEffect(.bounce, value: effects[.bounce])
                .symbolEffect(.wiggle, value: effects[.wiggle])
                .symbolEffect(.rotate, value: effects[.rotate])
                .symbolEffect(.breathe, value: effects[.breathe])
                .symbolEffect(.pulse, value: effects[.pulse])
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
    let touched: () -> Void
    @State private var target: Double?
    @GestureState private var dragging = false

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
                        .onChanged { target = min(max($0.location.x / geo.size.width, 0), 1) * end; touched() })
            }
            Text("-" + timecode(end - time))
        }
        .font(.body.monospacedDigit())
        .animation(.bouncy(duration: 0.3), value: dragging)
        // Not onEnded: that is never called when the system cancels a drag, which would leave the bar stuck.
        .onChange(of: dragging) {
            guard !dragging, let chosen = target else { return }
            Task {
                await player.seek(to: chosen)
                if target == chosen { target = nil }   // after the seek, so the bar does not jump back meanwhile
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Position")
        .accessibilityValue(timecode(time))
        .accessibilityAdjustableAction { player.skip($0 == .increment ? 10 : -10) }
    }

    private var end: Double { max(engine.duration, 1) }
}

import Engine
import SwiftUI

struct PlayerScreen: View {
    private enum Panel { case audio, subtitles, style, picture }

    @ObservedObject var player: Player
    @ObservedObject var engine: AetherEngine
    @State private var showControls = true
    /// Changes on every interaction, which restarts the auto-hide countdown.
    @State private var lastTouch = Date()
    @State private var panel: Panel?

    var body: some View {
        ZStack {
            Color.black
            AetherPlayerSurface(engine: engine)
            SubtitleLayer(engine: engine, clock: engine.clock,
                          lifted: controlsVisible && panel != .style, showsSample: panel == .style)
            SystemVolumeView(view: player.levels.volumeView).frame(width: 1, height: 1).opacity(0.02)
                .allowsHitTesting(false).accessibilityHidden(true)
            TouchSurface(player: player) { showControls.toggle(); lastTouch = .now }
            if let message = player.failure ?? engineError {
                ContentUnavailableView("Can't play this", systemImage: "exclamationmark.triangle",
                                       description: Text(message)).allowsHitTesting(false)
            }
            if controlsVisible {
                controls.transition(.opacity)
            } else if isWaiting {
                ProgressView().controlSize(.large).tint(.white).allowsHitTesting(false)
            }
            LevelBars(levels: player.levels, showBoth: controlsVisible) { lastTouch = .now }
                .padding(.top, 32).frame(maxHeight: .infinity, alignment: .top)
        }
        .foregroundStyle(.white)
        .animation(.easeInOut(duration: 0.25), value: controlsVisible)
        .ignoresSafeArea()
        .statusBarHidden()
        .persistentSystemOverlays(controlsVisible ? .automatic : .hidden)
        .defersSystemGestures(on: .vertical)   // so a brightness swipe does not pull down Control Center
        .task(id: lastTouch) {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { showControls = false }
        }
        .onChange(of: panel == nil) { showControls = true; lastTouch = .now }
    }

    /// Always visible unless a film is actually running, so Close can never be out of reach.
    private var controlsVisible: Bool { showControls || panel != nil || engine.state != .playing }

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
        ZStack {
            // Clear glass needs something dark behind it to stay readable over a bright picture.
            LinearGradient(stops: [.init(color: .black.opacity(0.5), location: 0), .init(color: .black.opacity(0.2), location: 0.25),
                                   .init(color: .black.opacity(0.2), location: 0.6), .init(color: .black.opacity(0.7), location: 1)],
                           startPoint: .top, endPoint: .bottom).allowsHitTesting(false)
            HStack(spacing: 72) {
                transport("Back 10 seconds", "gobackward.10", size: 34) { player.skip(-10) }
                if isWaiting {
                    ProgressView().controlSize(.large).tint(.white).frame(width: 80, height: 80)
                } else {
                    transport(engine.state == .playing ? "Pause" : "Play",
                              engine.state == .playing ? "pause.fill" : "play.fill", size: 54) { player.togglePlay() }
                }
                transport("Forward 10 seconds", "goforward.10", size: 34) { player.skip(10) }
            }
            GlassEffectContainer {
                VStack(spacing: 10) {
                    HStack {
                        icon("Close", "xmark") { player.close() }.glassEffect(.clear.interactive(), in: .circle)
                        Spacer()
                    }
                    Spacer()
                    HStack(alignment: .bottom) {
                        titles
                        Spacer()
                        panelButtons
                    }
                    Scrubber(player: player, engine: engine, clock: engine.clock) { lastTouch = .now }
                }
            }
            .padding(.horizontal, 36).padding(.vertical, 24)
        }
    }

    private var titles: some View {
        let name = player.url.map { displayTitle($0.lastPathComponent) }
        return VStack(alignment: .leading, spacing: 4) {
            Text(name?.title ?? "").font(.title2.bold()).lineLimit(1)
            Text([name?.detail, badge].compactMap { $0 }.joined(separator: "  ·  "))
                .font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
        }.shadow(color: .black.opacity(0.5), radius: 6)
    }

    private var panelButtons: some View {
        HStack(spacing: 0) {
            // Profile 5 has no ordinary HDR picture underneath to compare with.
            if let profile = engine.sourceDVProfile, profile != 5 {
                panelButton("Picture", "circle.lefthalf.filled", .picture) { picturePanel }
            }
            panelButton("Audio", "waveform", .audio) {
                TrackList(title: "Audio", tracks: engine.audioTracks, selected: engine.activeAudioTrackIndex, canTurnOff: false) {
                    if let track = $0 { engine.selectAudioTrack(index: track.id) }
                    panel = nil
                }
            }
            panelButton("Subtitles", "captions.bubble", .subtitles) {
                TrackList(title: "Subtitles", tracks: engine.subtitleTracks, selected: engine.activeSubtitleTrackIndex, canTurnOff: true) {
                    player.selectSubtitle($0)
                    panel = nil
                }
            }
            panelButton("Subtitle style", "textformat.size", .style) { SubtitleStylePanel() }
        }
        .padding(.horizontal, 6)
        .glassEffect(.clear.interactive(), in: .capsule)
    }

    private var picturePanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Picture").font(.headline)
            Picker("Picture", selection: Binding(get: { player.usesDolbyVision }, set: { player.setDolbyVision($0) })) {
                Text("Dolby Vision").tag(true)
                Text("HDR10").tag(false)
            }.pickerStyle(.segmented)
            Text("HDR10 shows the same film without its Dolby Vision data, to compare the two. The next film starts in Dolby Vision again.")
                .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.padding(24).frame(width: 340)
    }

    private func transport(_ title: String, _ symbol: String, size: Double, action: @escaping () -> Void) -> some View {
        Button { action(); lastTouch = .now } label: {
            Image(systemName: symbol).font(.system(size: size, weight: .medium))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 80, height: 80).contentShape(Rectangle())
        }
        .buttonStyle(.plain).shadow(color: .black.opacity(0.4), radius: 8).accessibilityLabel(title)
    }

    private func icon(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 18, weight: .semibold))
                .frame(width: 48, height: 48).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(title)
    }

    private func panelButton(_ title: String, _ symbol: String, _ which: Panel,
                             @ViewBuilder content: @escaping () -> some View) -> some View {
        icon(title, symbol) { panel = which }
            .popover(isPresented: Binding(get: { panel == which }, set: { if !$0, panel == which { panel = nil } }),
                     content: content)
    }

    /// What the file is and, when it differs, what the screen is getting.
    private var badge: String? {
        guard engine.videoRoute != .none else { return nil }
        var source = name(engine.sourceVideoFormat)
        let shown = name(engine.videoFormat)
        let matches = source == shown
        if let profile = engine.sourceDVProfile { source += " P\(profile)" }
        return [matches ? source : "\(source) → \(shown)", "\(engine.sourceVideoWidth)×\(engine.sourceVideoHeight)",
                engine.videoRoute == .software ? "software" : nil].compactMap { $0 }.joined(separator: "  ·  ")
    }

    private func name(_ format: VideoFormat) -> String {
        switch format {
        case .sdr: return "SDR"
        case .hdr10: return "HDR10"
        case .hdr10Plus: return "HDR10+"
        case .dolbyVision: return "Dolby Vision"
        case .hlg: return "HLG"
        }
    }
}

private struct TrackList: View {
    let title: String
    let tracks: [TrackInfo]
    let selected: Int?
    let canTurnOff: Bool
    let pick: (TrackInfo?) -> Void

    var body: some View {
        List {
            Section(title) {
                if canTurnOff { row("Off", nil, isSelected: selected == nil) { pick(nil) } }
                ForEach(tracks) { track in
                    let language = track.language.flatMap { Locale.current.localizedString(forLanguageCode: $0) }
                    let format = track.channels > 0 ? "\(track.codec.uppercased()) \(track.channels) ch" : nil
                    let detail = [language == nil || track.name == language ? nil : track.name, format]
                    row(language ?? track.name, detail.compactMap { $0 }.joined(separator: " · "),
                        isSelected: track.id == selected) { pick(track) }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .frame(width: 340, height: min(Double(tracks.count) * 60 + 150, 520))
    }

    private func row(_ title: String, _ detail: String?, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    if let detail, !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                if isSelected { Image(systemName: "checkmark").fontWeight(.semibold) }
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.white.opacity(isSelected ? 0.15 : 0.05))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Separate view so the 10 Hz clock redraws only this, not the whole player. No glass here: it
/// makes a thin line harder to read, and Apple's own player leaves it off too.
private struct Scrubber: View {
    let player: Player
    @ObservedObject var engine: AetherEngine
    @ObservedObject var clock: PlaybackClock
    let touched: () -> Void
    @State private var target: Double?
    @GestureState private var dragging = false

    var body: some View {
        let time = min(target ?? clock.currentTime, end)
        VStack(spacing: 2) {
            GeometryReader { geo in
                Capsule().fill(.white.opacity(0.3))
                    .overlay(alignment: .leading) { Rectangle().fill(.white).frame(width: geo.size.width * time / end) }
                    .clipShape(Capsule())
                    .frame(height: dragging ? 12 : 6)
                    .frame(maxHeight: .infinity).contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .updating($dragging) { _, state, _ in state = true }
                        .onChanged { target = min(max($0.location.x / geo.size.width, 0), 1) * end; touched() })
            }.frame(height: 32)
            HStack {
                Text(timecode(time))
                Spacer()
                Text("-" + timecode(end - time))
            }.font(.footnote.weight(.medium).monospacedDigit()).foregroundStyle(.white.opacity(0.75))
        }
        .animation(.easeOut(duration: 0.15), value: dragging)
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

    private func timecode(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "--:--" }
        return Duration.seconds(seconds).formatted(.time(pattern: .hourMinuteSecond))
    }
}

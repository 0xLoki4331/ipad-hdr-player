import Engine
import SwiftUI

/// Subtitle brightness, 1 being the iPad's normal white. HDR and SDR are separate because a white
/// that is comfortable over SDR glares over a dark HDR scene.
enum SubtitleBrightness {
    static let hdrKey = "subtitleBrightnessHDR", sdrKey = "subtitleBrightnessSDR", picturesKey = "dimPictureSubtitles"
    /// 0.7 on screen is a bit under half the light of full white: about 100 nits where white is 203.
    static let hdrDefault = 0.7, sdrDefault = 1.0
}

struct PlayerScreen: View {
    @ObservedObject var player: Player
    @ObservedObject var engine: AetherEngine
    @State private var showControls = true
    /// Changes on every interaction, which restarts the auto-hide countdown.
    @State private var lastTouch = Date()
    @State private var adjustingBrightness = false

    var body: some View {
        ZStack {
            Color.black
            AetherPlayerSurface(engine: engine)
            SubtitleLayer(engine: engine, clock: engine.clock)
            Color.clear.contentShape(Rectangle())
                .onTapGesture { showControls.toggle(); lastTouch = .now }
                .accessibilityLabel("Show or hide controls")
                .accessibilityAddTraits(.isButton)
            if let message = player.failure ?? engineError {
                ContentUnavailableView("Can't play this", systemImage: "exclamationmark.triangle",
                                       description: Text(message)).allowsHitTesting(false)
            } else if isWaiting {
                ProgressView().controlSize(.large).allowsHitTesting(false)
            }
            // Faded, not removed: removing it would dismiss an open track menu.
            controls.opacity(controlsVisible ? 1 : 0)
                .allowsHitTesting(controlsVisible).accessibilityHidden(!controlsVisible)
        }
        .ignoresSafeArea()
        .statusBarHidden(!controlsVisible)
        .persistentSystemOverlays(controlsVisible ? .automatic : .hidden)
        .task(id: lastTouch) {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { showControls = false }
        }
    }

    /// Always visible unless a film is actually running, so Close can never be out of reach.
    private var controlsVisible: Bool { showControls || engine.state != .playing }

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

    private var controls: some View {
        VStack {
            HStack(spacing: 20) {
                Button("Close", systemImage: "xmark") { player.close() }
                Text(player.url?.lastPathComponent ?? "").font(.headline).lineLimit(1)
                Spacer()
                Text(badge).font(.caption.monospaced())
                trackMenus
            }
            .padding().background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
            Spacer()
            VStack {
                HStack(spacing: 48) {
                    Button("Back 10 seconds", systemImage: "gobackward.10") { player.skip(-10); lastTouch = .now }
                    Button(engine.state == .playing ? "Pause" : "Play",
                           systemImage: engine.state == .playing ? "pause.fill" : "play.fill") {
                        player.togglePlay(); lastTouch = .now
                    }.font(.largeTitle)
                    Button("Forward 10 seconds", systemImage: "goforward.10") { player.skip(10); lastTouch = .now }
                }.font(.title)
                Scrubber(engine: engine, clock: engine.clock) { lastTouch = .now }
            }
            .padding().background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
        }
        .labelStyle(.iconOnly)
        .tint(.white)
        .padding(32)
    }

    /// What the file is, what the screen is getting, and which decoder path it took.
    private var badge: String {
        guard engine.videoRoute != .none else { return "" }
        var source = name(engine.sourceVideoFormat)
        let shown = name(engine.videoFormat)
        let matches = source == shown
        if let profile = engine.sourceDVProfile { source += " P\(profile)" }
        let range = matches ? source : "\(source) → \(shown)"
        return "\(range) · \(engine.sourceVideoWidth)×\(engine.sourceVideoHeight) · "
            + (engine.videoRoute == .software ? "software" : "hardware")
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

    @ViewBuilder private var trackMenus: some View {
        Menu("Audio", systemImage: "waveform") {
            ForEach(engine.audioTracks) { track in
                Button { engine.selectAudioTrack(index: track.id) } label: {
                    row(track, selected: track.id == engine.activeAudioTrackIndex)
                }
            }
        }
        Menu("Subtitles", systemImage: "captions.bubble") {
            Button("Brightness…", systemImage: "sun.max") { adjustingBrightness = true }
            Button("Off") { player.selectSubtitle(nil) }
            ForEach(engine.subtitleTracks) { track in
                Button { player.selectSubtitle(track) } label: {
                    row(track, selected: track.id == engine.activeSubtitleTrackIndex)
                }
            }
        }
        .popover(isPresented: $adjustingBrightness) { SubtitleBrightnessPanel() }
    }

    @ViewBuilder private func row(_ track: TrackInfo, selected: Bool) -> some View {
        let title = [track.language?.uppercased(), track.name].compactMap { $0 }.joined(separator: " · ")
        if selected { Label(title, systemImage: "checkmark").labelStyle(.titleAndIcon) } else { Text(title) }
    }
}

private struct SubtitleBrightnessPanel: View {
    @AppStorage(SubtitleBrightness.hdrKey) private var hdr = SubtitleBrightness.hdrDefault
    @AppStorage(SubtitleBrightness.sdrKey) private var sdr = SubtitleBrightness.sdrDefault
    @AppStorage(SubtitleBrightness.picturesKey) private var dimPictures = true

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Subtitle brightness").font(.headline)
            slider("HDR and Dolby Vision", value: $hdr)
            slider("SDR", value: $sdr)
            Toggle("Also dim Blu-ray picture subtitles", isOn: $dimPictures)
            Button("Reset") {
                hdr = SubtitleBrightness.hdrDefault; sdr = SubtitleBrightness.sdrDefault; dimPictures = true
            }
        }
        .labelStyle(.titleAndIcon).padding(24).frame(width: 380)
    }

    private func slider(_ title: String, value: Binding<Double>) -> some View {
        VStack(alignment: .leading) {
            LabeledContent(title, value: value.wrappedValue, format: .percent.precision(.fractionLength(0)))
            Slider(value: value, in: 0.1...1, step: 0.05).accessibilityLabel(title)
        }
    }
}

/// Separate view so the 10 Hz clock redraws only this, not the whole player.
private struct Scrubber: View {
    @ObservedObject var engine: AetherEngine
    @ObservedObject var clock: PlaybackClock
    let touched: () -> Void
    @State private var dragging: Double?

    var body: some View {
        HStack {
            Text(timecode(dragging ?? clock.currentTime))
            Slider(value: Binding(get: { min(dragging ?? clock.currentTime, end) }, set: { dragging = $0; touched() }),
                   in: 0...end) { editing in
                guard !editing, let target = dragging else { return }
                Task {
                    await engine.seek(to: target)
                    dragging = nil   // after the seek, so the knob does not jump back meanwhile
                }
            }
            .accessibilityLabel("Position")
            Text(timecode(engine.duration))
        }.font(.callout.monospacedDigit())
    }

    private var end: Double { max(engine.duration, 1) }

    private func timecode(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "--:--" }
        return Duration.seconds(seconds).formatted(.time(pattern: .hourMinuteSecond))
    }
}

private struct SubtitleLayer: View {
    @ObservedObject var engine: AetherEngine
    @ObservedObject var clock: PlaybackClock
    @AppStorage(SubtitleBrightness.hdrKey) private var hdr = SubtitleBrightness.hdrDefault
    @AppStorage(SubtitleBrightness.sdrKey) private var sdr = SubtitleBrightness.sdrDefault
    @AppStorage(SubtitleBrightness.picturesKey) private var dimPictures = true

    var body: some View {
        // What the screen is showing now, not what the file claims to be.
        let level = Color(white: engine.dynamicRangeState.videoFormat == .sdr ? sdr : hdr)
        // Cues are stamped in source time, which can differ from currentTime.
        let now = clock.sourceTime
        let cues = engine.subtitleCues.filter { $0.startTime <= now && now < $0.endTime }
        GeometryReader { geo in
            ForEach(cues) { cue in
                if case .image(let image) = cue.body {
                    let frame = rect(for: image, in: geo.size)
                    Image(decorative: image.cgImage, scale: 1).resizable()
                        .colorMultiply(dimPictures ? level : .white)
                        .frame(width: frame.width, height: frame.height)
                        .position(x: frame.midX, y: frame.midY)
                }
            }
            VStack(spacing: 4) {
                ForEach(cues) { cue in
                    if let text = text(of: cue) {
                        text.font(.system(size: max(20, geo.size.height * 0.045), weight: .semibold))
                            .foregroundStyle(.white)
                            .shadow(color: .black, radius: 2).shadow(color: .black, radius: 2)
                            .multilineTextAlignment(.center)
                    }
                }
            }
            .colorMultiply(level)
            // ponytail: all text sits bottom-centre; ASS fonts and \pos are ignored. Render with
            // libass (swift-ass-renderer) if styled anime subtitles matter.
            .padding(.horizontal, 60).padding(.bottom, geo.size.height * 0.06)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
        }
        .allowsHitTesting(false)
    }

    private func text(of cue: SubtitleCue) -> Text? {
        switch cue.body {
        case .text(let string): return Text(string)
        case .richText(let runs):
            return Text(runs.reduce(into: AttributedString()) { result, run in
                var part = AttributedString(run.text)
                if run.isItalic { part.inlinePresentationIntent = .emphasized }
                if let c = run.color {
                    part.foregroundColor = Color(red: Double(c.r) / 255, green: Double(c.g) / 255, blue: Double(c.b) / 255)
                }
                result += part
            })
        case .image: return nil
        }
    }

    /// Blu-ray/DVD picture subtitles are placed on their own canvas (often 16:9 even when the film
    /// was cropped wider), centred on the picture and scaled to cover it.
    private func rect(for image: SubtitleImage, in size: CGSize) -> CGRect {
        let video = CGSize(width: Double(engine.sourceVideoWidth), height: Double(engine.sourceVideoHeight))
        guard video.width > 0, video.height > 0 else { return .zero }
        let canvas = image.canvasSize.width > 0 && image.canvasSize.height > 0 ? image.canvasSize : video
        let fit = min(size.width / video.width, size.height / video.height)
        let scale = max(video.width * fit / canvas.width, video.height * fit / canvas.height)
        let w = canvas.width * scale, h = canvas.height * scale
        return CGRect(x: (size.width - w) / 2 + image.position.minX * w,
                      y: (size.height - h) / 2 + image.position.minY * h,
                      width: image.position.width * w, height: image.position.height * h)
    }
}

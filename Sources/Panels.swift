import Engine
import SwiftUI

private let accent = Color(red: 0.35, green: 0.72, blue: 1)

/// "Audio ————————"
private struct SectionHeader: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        HStack(spacing: 12) {
            Text(title).font(.subheadline.bold()).accessibilityAddTraits(.isHeader)
            Rectangle().fill(.white.opacity(0.15)).frame(height: 1)
        }.padding(.top, 10)
    }
}

// MARK: Audio and subtitles

struct TracksPanel: View {
    @ObservedObject var player: Player
    @ObservedObject var engine: AetherEngine

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                SectionHeader("Video")
                video
                SectionHeader("Audio")
                row("Off", nil, spoken: "Audio off", isOn: player.isMuted) { player.setMuted(true) }
                ForEach(engine.audioTracks) { track in
                    row(name(track), audioDetail(track), isOn: !player.isMuted && track.id == engine.activeAudioTrackIndex) {
                        player.setMuted(false)
                        if track.id != engine.activeAudioTrackIndex { engine.selectAudioTrack(index: track.id) }
                    }
                }
                SectionHeader("Subtitles")
                row("Off", nil, spoken: "Subtitles off", isOn: engine.activeSubtitleTrackIndex == nil) { player.selectSubtitle(nil) }
                ForEach(engine.subtitleTracks) { track in
                    row(name(track), title(track), isOn: track.id == engine.activeSubtitleTrackIndex) { player.selectSubtitle(track) }
                }
            }.padding(24)
        }
        .frame(maxHeight: 440).scrollIndicators(.hidden)
    }

    /// A Dolby Vision film usually has an ordinary HDR picture inside too; Profile 5 does not.
    @ViewBuilder private var video: some View {
        let size = "\(engine.sourceVideoWidth) × \(engine.sourceVideoHeight)"
        let codec = engine.sourceVideoCodecName?.uppercased()
        let route = engine.videoRoute == .software ? "software" : nil
        if let profile = engine.sourceDVProfile {
            // Says so when the screen is not getting what the file offers.
            let shown = player.usesDolbyVision && engine.videoFormat != .dolbyVision ? "shown as \(formatName(engine.videoFormat))" : nil
            row("Dolby Vision", [size, codec, "Profile \(profile)", shown, route], isOn: player.usesDolbyVision) { player.setDolbyVision(true) }
            if profile != 5 {
                row("HDR10", ["The same film without its Dolby Vision data"], isOn: !player.usesDolbyVision) { player.setDolbyVision(false) }
            }
        } else {
            row(size, [codec, formatName(engine.sourceVideoFormat), route], isOn: true) {}
        }
    }

    private func row(_ title: String, _ detail: [String?]?, spoken: String? = nil, isOn: Bool, action: @escaping () -> Void) -> some View {
        let detail = (detail ?? []).compactMap { $0 }.joined(separator: " · ")
        return Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: "checkmark.circle.fill").symbolRenderingMode(.palette).foregroundStyle(.black, .white)
                    .opacity(isOn ? 1 : 0).scaleEffect(isOn ? 1 : 0.4).animation(.bouncy(duration: 0.35), value: isOn)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(spoken == nil ? 1 : 0.6))
                    if !detail.isEmpty { Text(detail).font(.caption2).foregroundStyle(.white.opacity(0.55)) }
                }
                Spacer(minLength: 0)
            }.frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(spoken ?? (detail.isEmpty ? title : "\(title), \(detail)"))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func name(_ track: TrackInfo) -> String {
        let language = track.language.flatMap { Locale.current.localizedString(forLanguageCode: $0) }
        return [language ?? track.name, track.isHearingImpaired ? "SDH" : nil, track.isForced ? "Forced" : nil,
                track.isCommentary ? "Commentary" : nil].compactMap { $0 }.joined(separator: " · ")
    }

    /// The file's own title for the track, e.g. "Latin America". The engine makes one up, such as
    /// "ENG (srt)", when there is none; that adds nothing.
    private func title(_ track: TrackInfo) -> [String?] {
        [track.language == nil || track.name.hasSuffix("(\(track.codec))") ? nil : track.name]
    }

    private func audioDetail(_ track: TrackInfo) -> [String?] {
        let layout = [1: "Mono", 2: "Stereo", 6: "5.1", 8: "7.1"][track.channels] ?? "\(track.channels) channels"
        return title(track) + [track.codec.uppercased(), layout]
    }

    private func formatName(_ format: VideoFormat) -> String {
        switch format {
        case .sdr: return "SDR"
        case .hdr10: return "HDR10"
        case .hdr10Plus: return "HDR10+"
        case .dolbyVision: return "Dolby Vision"
        case .hlg: return "HLG"
        }
    }
}

// MARK: Settings

struct SettingsPanel: View {
    @ObservedObject var player: Player
    @ObservedObject var engine: AetherEngine
    @Binding var page: Panel?
    @AppStorage(PlayMode.key) private var mode = PlayMode.once
    @AppStorage(skipIntervalKey) private var interval = 10
    @AppStorage(Player.spatialAudioKey) private var spatialAudio = true
    @AppStorage(SubtitleStyle.sizeKey) private var size = SubtitleStyle.sizeDefault
    @AppStorage(SubtitleStyle.fontKey) private var font = ""
    @AppStorage(SubtitleStyle.positionKey) private var position = SubtitleStyle.positionDefault
    @AppStorage(SubtitleStyle.hdrKey) private var hdr = SubtitleStyle.hdrDefault
    @AppStorage(SubtitleStyle.sdrKey) private var sdr = SubtitleStyle.sdrDefault
    @AppStorage(SubtitleStyle.picturesKey) private var dimPictures = true
    @Namespace private var selection

    var body: some View {
        switch page {
        case .position:
            subpage("Position") {
                slider("Position", "arrow.up.and.down", $position, in: 0...1, reset: SubtitleStyle.positionDefault)
                note("Left is the bottom of the screen, right is the top.")
            }
        case .appearance:
            subpage("Appearance") {
                if hasPictureSubtitles {
                    row("Dim these subtitles", "photo") { Toggle("Dim these subtitles", isOn: $dimPictures).labelsHidden().tint(accent) }
                } else { fonts }
                if !hasPictureSubtitles || dimPictures {
                    if engine.dynamicRangeState.videoFormat == .sdr {   // as in SubtitleLayer
                        slider("Brightness", "sun.max", $sdr, in: 0.1...1, reset: SubtitleStyle.sdrDefault)
                        note("For SDR films. HDR films have their own setting.")
                    } else {
                        slider("Brightness", "sun.max", $hdr, in: 0.1...1, reset: SubtitleStyle.hdrDefault)
                        note("For HDR and Dolby Vision films. SDR films have their own setting.")
                    }
                }
            }
        default: main
        }
    }

    /// Blu-ray and DVD subtitles are pictures, with a size, font and place of their own.
    private var hasPictureSubtitles: Bool {
        let codec = engine.subtitleTracks.first { $0.id == engine.activeSubtitleTrackIndex }?.codec.lowercased() ?? ""
        return ["pgs", "dvb", "dvd", "vobsub", "xsub"].contains { codec.contains($0) }
    }

    /// The setting does nothing to stereo, and does not reach the engine's own decoder.
    private var hasSpatialAudio: Bool {
        engine.currentAVPlayerItem != nil
            && (engine.audioTracks.first { $0.id == engine.activeAudioTrackIndex }?.channels ?? 0) > 2
    }

    private var main: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader("Playback")
                row("Speed", "gauge.with.needle") {
                    stepper("Speed", "\(player.speed.formatted(.number.precision(.fractionLength(0...2)))) ×",
                            canGoDown: player.speed > 0.5, canGoUp: player.speed < Double(engine.maxSupportedRate),
                            down: { player.setSpeed(player.speed - 0.25) }, up: { player.setSpeed(player.speed + 0.25) })
                }
                row("Mode", "play.rectangle.on.rectangle") {
                    Picker("Mode", selection: $mode) { ForEach(PlayMode.allCases, id: \.self) { Text($0.rawValue) } }
                        .labelsHidden().tint(.white)
                }
                if hasSpatialAudio {
                    SectionHeader("Audio")
                    row("Spatial Audio", "person.spatialaudio.fill", note: "For multichannel audio") {
                        Picker("Spatial Audio", selection: $spatialAudio) { Text("Off").tag(false); Text("On").tag(true) }
                            .labelsHidden().tint(.white)
                            .onChange(of: spatialAudio) { Player.applySpatialAudio(to: engine.currentAVPlayerItem) }
                    }
                }
                SectionHeader("Interface")
                row("Skip Interval", "arrow.clockwise") { intervals }
                SectionHeader("Subtitles")
                if !hasPictureSubtitles {
                    slider("Size", "textformat.size", $size, in: 0.5...2, reset: SubtitleStyle.sizeDefault)
                    link("Position", "arrow.up.and.down.square", to: .position)
                }
                link("Appearance", "paintpalette", to: .appearance)
                row("Delay", "stopwatch") {
                    stepper("Delay", "\(player.subtitleDelay.formatted(.number.precision(.fractionLength(0...2)))) s",
                            down: { player.subtitleDelay -= 0.25 }, up: { player.subtitleDelay += 0.25 })
                }
            }.padding(24)
        }
        .frame(maxHeight: 440).scrollIndicators(.hidden)
    }

    private func subpage(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { page = .settings } label: {
                Label(title, systemImage: "chevron.left").font(.subheadline.bold()).frame(height: 36).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Back to settings")
            content()
        }.padding(24)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.white.opacity(0.55)).fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ title: String, _ symbol: String, note: String? = nil, @ViewBuilder control: () -> some View) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).frame(width: 26).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let note { Text(note).font(.caption2).foregroundStyle(.white.opacity(0.55)) }
            }
            Spacer(minLength: 8)
            control()
        }.font(.subheadline.weight(.medium)).frame(minHeight: 44)
    }

    private func link(_ title: String, _ symbol: String, to target: Panel) -> some View {
        Button { page = target } label: {
            row(title, symbol) { Image(systemName: "chevron.right").fontWeight(.bold) }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(title)
    }

    private func slider(_ title: String, _ symbol: String, _ value: Binding<Double>, in range: ClosedRange<Double>,
                        reset: Double) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).frame(width: 26).accessibilityHidden(true)
            Text(title).accessibilityHidden(true)
            Slider(value: value, in: range) { Text(title) }.tint(accent)
            Button { withAnimation(.bouncy) { value.wrappedValue = reset } } label: {
                Image(systemName: "arrow.counterclockwise").frame(width: 32, height: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Reset \(title)")
        }.font(.subheadline.weight(.medium))
    }

    private func stepper(_ title: String, _ value: String, canGoDown: Bool = true, canGoUp: Bool = true,
                         down: @escaping () -> Void, up: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            round("minus", "\(title) down", down).disabled(!canGoDown)
            Text(value).monospacedDigit().contentTransition(.numericText()).animation(.snappy, value: value).frame(width: 60)
            round("plus", "\(title) up", up).disabled(!canGoUp)
        }
    }

    private func round(_ symbol: String, _ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 36, height: 36).background(.white.opacity(0.15), in: .circle)
        }.buttonStyle(.plain).buttonRepeatBehavior(.enabled).accessibilityLabel(title)
    }

    private var intervals: some View {
        HStack(spacing: 0) {
            ForEach([5, 10, 15, 30], id: \.self) { seconds in
                Button { interval = seconds } label: {
                    Text("\(seconds)").font(.footnote.weight(.medium)).frame(width: 36, height: 36)
                        .background {
                            // One circle that slides to the new choice.
                            if interval == seconds { Circle().fill(accent).matchedGeometryEffect(id: "interval", in: selection) }
                        }
                }
                .buttonStyle(.plain).accessibilityLabel("\(seconds) seconds")
                .accessibilityAddTraits(interval == seconds ? .isSelected : [])
            }
        }.background(.white.opacity(0.12), in: .capsule).animation(.bouncy(duration: 0.35), value: interval)
    }

    private var fonts: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(SubtitleStyle.fonts, id: \.id) { choice in
                    Button { font = choice.id } label: {
                        VStack(spacing: 4) {
                            Text("Aa").font(SubtitleStyle.font(choice.id, size: 24))
                            Text(choice.name).font(.caption2)
                        }
                        .frame(width: 72, height: 64)
                        .background(font == choice.id ? accent.opacity(0.8) : .white.opacity(0.1), in: .rect(cornerRadius: 14))
                    }
                    .buttonStyle(.plain).accessibilityLabel(choice.name)
                    .accessibilityAddTraits(font == choice.id ? .isSelected : [])
                }
            }.animation(.smooth(duration: 0.25), value: font)
        }.scrollIndicators(.hidden)
    }
}

// MARK: Now playing

struct QueuePanel: View {
    @ObservedObject var player: Player
    @ObservedObject var engine: AetherEngine
    @State private var showsChapters = false
    @State private var screenshot = "Screenshot"

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("NOW PLAYING").font(.caption2.weight(.semibold)).kerning(1.5).foregroundStyle(.white.opacity(0.5))
            if let url = player.url {
                let name = displayTitle(url.lastPathComponent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name.title).font(.headline)
                    if let detail = name.detail { Text(detail).font(.subheadline).foregroundStyle(.white.opacity(0.7)) }
                }
            }
            HStack(spacing: 12) {
                Button {
                    Task {
                        screenshot = "Saving…"
                        screenshot = await player.takeScreenshot() ? "Saved" : "Not saved"
                        try? await Task.sleep(for: .seconds(2))
                        screenshot = "Screenshot"
                    }
                } label: {
                    HStack(spacing: 6) { Text(screenshot); Image(systemName: screenshot == "Saved" ? "checkmark" : "camera.viewfinder").contentTransition(.symbolEffect(.replace)) }
                        .animation(.snappy, value: screenshot)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 14).frame(height: 36).background(accent, in: .capsule)
                }.buttonStyle(.plain).disabled(screenshot != "Screenshot")
                if !engine.mediaChapters.isEmpty {
                    Picker("List", selection: $showsChapters) {
                        Text("Playlist").tag(false)
                        Text("Chapters").tag(true)
                    }.pickerStyle(.segmented).fixedSize()
                }
            }
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if showsChapters { chapters } else {
                        ForEach(player.playlist, id: \.self) { file in
                            Button { if file != player.url { player.open(file) } } label: {
                                QueueRow(file: file, isCurrent: file == player.url)
                            }.buttonStyle(.plain)
                        }
                    }
                }.padding(.vertical, 4)
            }.frame(height: listHeight).scrollIndicators(.hidden)
        }.padding(22)
    }

    private var listHeight: Double {
        min(showsChapters ? Double(engine.mediaChapters.count) * 50 : Double(player.playlist.count) * 66 + 8, 300)
    }

    @ViewBuilder private var chapters: some View {
        ForEach(engine.mediaChapters) { chapter in
            Button { Task { await player.seek(to: chapter.startSeconds) } } label: {
                HStack {
                    Text(chapter.name.isEmpty ? "Chapter \(chapter.id + 1)" : chapter.name).font(.subheadline.weight(.medium))
                    Spacer()
                    Text(timecode(chapter.startSeconds)).font(.footnote.monospacedDigit()).foregroundStyle(.white.opacity(0.55))
                }.frame(minHeight: 36).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
    }
}

private struct QueueRow: View {
    let file: URL
    let isCurrent: Bool
    @State private var still: Still?

    var body: some View {
        let name = displayTitle(file.lastPathComponent)
        HStack(spacing: 12) {
            Color.white.opacity(0.1).frame(width: 92, height: 52)
                .overlay { if let image = still?.image { Image(decorative: image, scale: 1).resizable().scaledToFill() } }
                .clipShape(.rect(cornerRadius: 10))
                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(accent, lineWidth: isCurrent ? 3 : 0) }
            VStack(alignment: .leading, spacing: 2) {
                Text([name.title, name.detail].compactMap { $0 }.joined(separator: " ")).font(.subheadline.weight(.medium)).lineLimit(2)
                Text(still.map { timecode($0.duration) } ?? " ").font(.caption2).foregroundStyle(.white.opacity(0.55))
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .task { still = await Still.of(file) }
    }
}

/// A picture from early in a film, and how long the film is.
@MainActor
private struct Still {
    let image: CGImage?
    let duration: Double
    private static var known: [URL: Still] = [:]

    static func of(_ file: URL) async -> Still? {
        if let still = known[file] { return still }
        let duration = await Task.detached { (try? AetherEngine.probe(url: file))?.durationSeconds }.value
        guard let duration, !Task.isCancelled else { return nil }
        let frames = FrameExtractor(url: file)
        let still = Still(image: await frames.thumbnail(at: duration * 0.15), duration: duration)
        await frames.shutdown()
        if still.image != nil { known[file] = still }
        return still
    }
}

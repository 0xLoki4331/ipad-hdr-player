import Engine
import SwiftUI

/// How subtitles look. Stored in UserDefaults, so every film uses the same style.
enum SubtitleStyle {
    static let hdrKey = "subtitleBrightnessHDR", sdrKey = "subtitleBrightnessSDR", picturesKey = "dimPictureSubtitles"
    static let sizeKey = "subtitleSize", fontKey = "subtitleFont", positionKey = "subtitlePosition"
    /// Brightness 1 is the iPad's normal white. HDR and SDR are separate because a white that is
    /// comfortable over SDR glares over a dark HDR scene. 0.7 is a bit under half the light of full
    /// white: about 100 nits where white is 203.
    static let hdrDefault = 0.7, sdrDefault = 1.0
    /// Position runs from 0, the bottom of the screen, to 1, the top.
    static let sizeDefault = 1.0, positionDefault = 0.03

    /// Unknown font names fall back silently, so any that this iPad lacks are left out.
    static let fonts: [(id: String, name: String)] = {
        let all: [(id: String, name: String)] = [
            ("", "System"), ("rounded", "Rounded"), ("serif", "Serif"), ("AvenirNext-DemiBold", "Avenir"),
            ("HelveticaNeue-Medium", "Helvetica"), ("Futura-Medium", "Futura"), ("GillSans-SemiBold", "Gill Sans"),
            ("Georgia-Bold", "Georgia"), ("Verdana-Bold", "Verdana"),
        ]
        return all.filter { ["", "rounded", "serif"].contains($0.id) || UIFont(name: $0.id, size: 12) != nil }
    }()

    static func font(_ id: String, size: Double) -> Font {
        switch id {
        case "": return .system(size: size, weight: .semibold)
        case "rounded": return .system(size: size, weight: .semibold, design: .rounded)
        case "serif": return .system(size: size, weight: .semibold, design: .serif)
        default: return .custom(id, fixedSize: size)
        }
    }
}

struct SubtitleStylePanel: View {
    @AppStorage(SubtitleStyle.sizeKey) private var size = SubtitleStyle.sizeDefault
    @AppStorage(SubtitleStyle.fontKey) private var font = ""
    @AppStorage(SubtitleStyle.positionKey) private var position = SubtitleStyle.positionDefault
    @AppStorage(SubtitleStyle.hdrKey) private var hdr = SubtitleStyle.hdrDefault
    @AppStorage(SubtitleStyle.sdrKey) private var sdr = SubtitleStyle.sdrDefault
    @AppStorage(SubtitleStyle.picturesKey) private var dimPictures = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Subtitle style").font(.headline)
                    Spacer()
                    Button("Reset") {
                        size = SubtitleStyle.sizeDefault; font = ""; position = SubtitleStyle.positionDefault
                        hdr = SubtitleStyle.hdrDefault; sdr = SubtitleStyle.sdrDefault; dimPictures = true
                    }
                }
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(SubtitleStyle.fonts, id: \.id) { choice in
                            Button { font = choice.id } label: {
                                VStack(spacing: 4) {
                                    Text("Aa").font(SubtitleStyle.font(choice.id, size: 24))
                                    Text(choice.name).font(.caption2)
                                }
                                .frame(width: 72, height: 64)
                                .background(.white.opacity(font == choice.id ? 0.25 : 0.08), in: .rect(cornerRadius: 14))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(choice.name)
                            .accessibilityAddTraits(font == choice.id ? .isSelected : [])
                        }
                    }
                }.scrollIndicators(.hidden)
                slider("Size", value: $size, in: 0.5...2, low: "textformat.size.smaller", high: "textformat.size.larger")
                slider("Position", value: $position, in: 0...1, low: "arrow.down", high: "arrow.up")
                Divider()
                slider("Brightness in HDR and Dolby Vision", value: $hdr, in: 0.1...1, low: "sun.min", high: "sun.max")
                slider("Brightness in SDR", value: $sdr, in: 0.1...1, low: "sun.min", high: "sun.max")
                Toggle("Also dim Blu-ray picture subtitles", isOn: $dimPictures)
                Text("Font, size and position apply to text subtitles. Blu-ray picture subtitles are images.")
                    .font(.footnote).foregroundStyle(.secondary)
            }.padding(24)
        }
        .frame(width: 380, height: 520)
    }

    private func slider(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>,
                        low: String, high: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent(title, value: value.wrappedValue, format: .percent.precision(.fractionLength(0)))
                .font(.subheadline)
            Slider(value: value, in: range) { Text(title) }
                minimumValueLabel: { Image(systemName: low) } maximumValueLabel: { Image(systemName: high) }
        }
    }
}

struct SubtitleLayer: View {
    @ObservedObject var engine: AetherEngine
    @ObservedObject var clock: PlaybackClock
    /// Keeps the text clear of the controls while they are up.
    let lifted: Bool
    /// Shows a sample when no line is on screen, so style changes are visible.
    let showsSample: Bool
    @AppStorage(SubtitleStyle.sizeKey) private var size = SubtitleStyle.sizeDefault
    @AppStorage(SubtitleStyle.fontKey) private var font = ""
    @AppStorage(SubtitleStyle.positionKey) private var position = SubtitleStyle.positionDefault
    @AppStorage(SubtitleStyle.hdrKey) private var hdr = SubtitleStyle.hdrDefault
    @AppStorage(SubtitleStyle.sdrKey) private var sdr = SubtitleStyle.sdrDefault
    @AppStorage(SubtitleStyle.picturesKey) private var dimPictures = true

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
                    if let text = text(of: cue) { styled(text, in: geo.size) }
                }
                if showsSample, cues.isEmpty { styled(Text("Subtitles will look like this"), in: geo.size) }
            }
            .colorMultiply(level)
            // ponytail: ASS fonts and \pos are ignored, all text uses this one style. Render with
            // libass (swift-ass-renderer) if styled anime subtitles matter.
            .padding(.horizontal, 60)
            .alignmentGuide(.bottom) { text in
                let margin = geo.size.height * 0.02
                let raised = margin + max(0, geo.size.height - 2 * margin - text.height) * position
                return text.height + (lifted ? max(raised, 150) : raised)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
            .animation(.easeInOut(duration: 0.25), value: lifted)
        }
        .allowsHitTesting(false)
    }

    private func styled(_ text: Text, in screen: CGSize) -> some View {
        text.font(SubtitleStyle.font(font, size: max(20, min(screen.width, screen.height) * 0.045) * size))
            .foregroundStyle(.white)
            .shadow(color: .black, radius: 2).shadow(color: .black, radius: 2)
            .multilineTextAlignment(.center)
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

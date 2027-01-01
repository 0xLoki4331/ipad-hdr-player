import Engine
import SwiftUI

/// The logo a TV shows when a film starts. It names what the screen is showing, not what the file
/// claims, and shows again when that changes, such as after switching Dolby Vision off.
struct FormatBadge: View {
    @ObservedObject var player: Player
    @ObservedObject var engine: AetherEngine
    @State private var isShown = false
    @State private var announced = ""

    var body: some View {
        let format = engine.dynamicRangeState.videoFormat
        let film = "\(player.url?.absoluteString ?? "") \(format)"
        GeometryReader { geo in
            if isShown, format != .sdr {
                FormatLogo(format: format)
                    .transition(.scale(scale: 0.9, anchor: .topLeading).combined(with: .opacity))
                    .padding(.leading, 20).padding(.top, top(in: geo.size))
            }
        }
        .animation(.easeInOut(duration: 0.4), value: isShown)
        .allowsHitTesting(false)
        .task(id: "\(film) \(engine.hasFirstFrameReadyForDisplay)") {
            // Also ends a badge whose own countdown a reload has just cancelled.
            guard engine.hasFirstFrameReadyForDisplay, film != announced else { isShown = false; return }
            // HDR10+ is only recognised a little into the film.
            try? await Task.sleep(for: .seconds(1))
            if Task.isCancelled { return }
            announced = film
            isShown = true
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { isShown = false }
        }
        .onChange(of: player.url) { isShown = false }
    }

    /// On the film, not on the black bar above it: glass over black is just a dark box.
    private func top(in size: CGSize) -> Double {
        let aspect = Double(engine.sourceVideoHeight) / max(Double(engine.sourceVideoWidth), 1)
        return max((size.height - size.width * aspect) / 2 + 16, 110)   // 110 clears Close and the skip card
    }
}

/// The two halves of the Dolby symbol slide together, other names come into focus, and a glint crosses the glass.
private struct FormatLogo: View {
    let format: VideoFormat
    @State private var landed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        logo
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.5), radius: 5)   // the glass is clear at the bottom
            .padding(.horizontal, 18).frame(height: 56)
            // Glass takes only a single tint colour, so the fade is a layer on top of it.
            .background(LinearGradient(colors: [.black.opacity(0.45), .clear], startPoint: .top, endPoint: .bottom), in: shape)
            .overlay {
                LinearGradient(colors: [.clear, .white.opacity(0.3), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 40, height: 110).rotationEffect(.degrees(20))
                    .offset(x: landed ? 170 : -170)
                    .animation(.easeInOut(duration: 1.1).delay(0.5), value: landed)
                    .opacity(reduceMotion ? 0 : 1)
            }
            .clipShape(shape)
            .glassEffect(.clear, in: shape)
            .onAppear { withAnimation(.bouncy(duration: 0.7).delay(0.15)) { landed = true } }
    }

    private var settled: Bool { landed || reduceMotion }

    @ViewBuilder private var logo: some View {
        switch format {
        case .dolbyVision:
            HStack(spacing: 10) {
                DoubleD(height: 25, apart: settled ? 0 : 12)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Dolby").font(.system(size: 20, weight: .bold))
                    Text("VISION").font(.system(size: 9.5, weight: .medium)).kerning(4)
                }
                .opacity(settled ? 1 : 0).offset(x: settled ? 0 : 10)
            }
            .accessibilityElement(children: .ignore).accessibilityLabel("Dolby Vision")
        case .hdr10: wordmark("HDR10")
        case .hdr10Plus: wordmark("HDR10+")
        case .hlg: wordmark("HLG")
        case .sdr: EmptyView()
        }
    }

    private func wordmark(_ text: String) -> some View {
        Text(text).font(.system(size: 24, weight: .heavy).width(.expanded))
            .scaleEffect(settled ? 1 : 0.8).blur(radius: settled ? 0 : 6)
    }
}

private struct DoubleD: View {
    let height: Double
    var apart = 0.0

    var body: some View {
        let round = height / 2
        HStack(spacing: height * 0.08) {
            UnevenRoundedRectangle(bottomTrailingRadius: round, topTrailingRadius: round).frame(width: height * 0.66, height: height).offset(x: -apart)
            UnevenRoundedRectangle(topLeadingRadius: round, bottomLeadingRadius: round).frame(width: height * 0.66, height: height).offset(x: apart)
        }
    }
}

/// The logo of a film's format, small, for the corner of its poster.
struct FormatTag: View {
    let info: FileInfo

    var body: some View {
        if info.is4K || info.format != nil {
            HStack(spacing: 7) {
                if info.is4K { Text("4K").font(.system(size: 12, weight: .heavy)) }
                switch info.format {
                case "Dolby Vision":
                    DoubleD(height: 13)
                    VStack(alignment: .leading, spacing: -1) {
                        Text("Dolby").font(.system(size: 11, weight: .bold))
                        Text("VISION").font(.system(size: 6.5, weight: .semibold)).kerning(1.7)
                    }.padding(.leading, -2)
                case "HDR10+":
                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        Fan().padding(.trailing, 2)
                        Text("HDR").font(.system(size: 12, weight: .heavy).width(.expanded))
                        Text("10").font(.system(size: 10, weight: .heavy))
                            .foregroundStyle(LinearGradient(colors: [Fan.colors[1], Fan.colors[2], Fan.colors[3], Fan.colors[4]], startPoint: .leading, endPoint: .trailing))
                        Text("+").font(.system(size: 11, weight: .heavy))
                    }
                case let other?:
                    Text(other).font(.system(size: 10.5, weight: .bold)).padding(.horizontal, 5).frame(height: 17)
                        .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(.white, lineWidth: 1.3) }
                case nil: EmptyView()
                }
            }
            .foregroundStyle(.white).lineLimit(1).fixedSize()
            .padding(.horizontal, 8).frame(height: 27)
            .background(.black.opacity(0.35), in: .rect(cornerRadius: 9)).background(.ultraThinMaterial, in: .rect(cornerRadius: 9))
            .accessibilityElement(children: .ignore).accessibilityLabel(info.quality)
        }
    }

    /// The coloured sheets on the left of the HDR10+ logo, each a little taller than the one before.
    private struct Fan: View {
        static let colors = [Color(red: 0.89, green: 0.26, blue: 0.2), Color(red: 0.95, green: 0.55, blue: 0.16), Color(red: 0.97, green: 0.8, blue: 0.25),
                             Color(red: 0.35, green: 0.68, blue: 0.4), Color(red: 0.2, green: 0.56, blue: 0.72)]

        var body: some View {
            Canvas { context, size in
                let step = size.width / 5
                for (index, color) in Self.colors.enumerated() {
                    let left = Double(index) * step, tall = size.height * (0.55 + 0.1125 * Double(index))
                    var sheet = Path()
                    sheet.move(to: CGPoint(x: left, y: (size.height - tall) / 2 + 1.2))
                    sheet.addLine(to: CGPoint(x: left + step * 1.15, y: (size.height - tall) / 2))
                    sheet.addLine(to: CGPoint(x: left + step * 1.15, y: (size.height + tall) / 2))
                    sheet.addLine(to: CGPoint(x: left, y: (size.height + tall) / 2 - 1.2))
                    sheet.closeSubpath()
                    context.fill(sheet, with: .color(color))
                }
            }
            .frame(width: 17, height: 14).alignmentGuide(.firstTextBaseline) { $0.height * 0.86 }
        }
    }
}

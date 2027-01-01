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
        Group {
            if let logo = officialLogo(text) { Image(uiImage: logo).resizable().scaledToFit().frame(height: 27).accessibilityLabel(text) } else {
                Text(text).font(.system(size: 24, weight: .heavy).width(.expanded))
            }
        }
        .scaleEffect(settled ? 1 : 0.8).blur(radius: settled ? 0 : 6)
    }
}

/// The real logos are trademarks and not part of this code. Whoever builds the app for themselves can put them in it as
/// "logo Dolby Vision.png", "logo HDR10+.png" and "logo HDR10.png". Without them they are drawn.
private func officialLogo(_ format: String) -> UIImage? { UIImage(named: "logo " + format) }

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

/// How sharp a film is, small, for the corner of its poster.
struct ResolutionTag: View {
    let info: FileInfo

    var body: some View {
        if info.resolution != "SD" {
            Text(info.resolution).font(.system(size: 10.5, weight: .bold)).foregroundStyle(.white)
                .padding(.horizontal, 6).frame(height: 19)
                .background(.ultraThinMaterial, in: .rect(cornerRadius: 6))
        }
    }
}

/// The logo of a film's format, to stand in a line of text.
struct FormatMark: View {
    let format: String

    var body: some View {
        Group {
            if let logo = officialLogo(format) {
                Image(uiImage: logo).resizable().scaledToFit().frame(height: format == "Dolby Vision" ? 25 : 18)
            } else if format == "Dolby Vision" {
                HStack(spacing: 5) {
                    DoubleD(height: 13)
                    Text("Dolby Vision").font(.footnote.weight(.semibold))
                }
            } else {
                Text(format).font(.system(size: 10.5, weight: .bold)).padding(.horizontal, 5).frame(height: 18)
                    .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(.white, lineWidth: 1.3) }
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(format)
    }
}

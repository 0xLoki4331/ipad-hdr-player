import Engine
import SwiftUI

/// The logo a TV shows when a film starts. It names what the screen is showing, not what the file
/// claims, and shows again when that changes, such as after switching Dolby Vision off.
struct FormatBadge: View {
    @ObservedObject var player: Player
    @ObservedObject var engine: AetherEngine
    var look = Look()
    @State private var isShown = false
    @State private var announced = ""

    var body: some View {
        let format = engine.dynamicRangeState.videoFormat
        let film = "\(player.url?.absoluteString ?? "") \(format)"
        PlacedLogo(format: isShown && format != .sdr ? format : nil,
                   aspect: Double(engine.sourceVideoHeight) / max(Double(engine.sourceVideoWidth), 1))
            .task(id: "\(film) \(engine.hasFirstFrameReadyForDisplay)") {
                // Also ends a badge whose own countdown a reload has just cancelled.
                guard engine.hasFirstFrameReadyForDisplay, film != announced else { isShown = false; return }
                // HDR10+ is only recognised a little into the film.
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                announced = film
                isShown = true
                try? await Task.sleep(for: .seconds(look.logoStay))
                if !Task.isCancelled { isShown = false }
            }
            .onChange(of: player.url) { isShown = false }
    }
}

/// The logo where the preview page put it, or nothing. Fills the screen.
struct PlacedLogo: View {
    let format: VideoFormat?
    /// The film's height for a width of 1.
    let aspect: Double
    var look = Look()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            // Starts on the film, not on the black bar above it: glass over black is just a dark box.
            let top: CGFloat = max((size.height - size.width * CGFloat(aspect)) / 2 + 16, 110)   // 110 clears Close and the skip card
            let across = CGFloat(look.logoAcross), down = CGFloat(look.logoDown)
            GlassEffectContainer {
                Color.clear.overlay(alignment: .topLeading) {
                    if let format {
                        FormatLogo(format: format)
                            .alignmentGuide(.leading) { -(20 + max(size.width - 40 - $0.width, 0) * across) }
                            .alignmentGuide(.top) { -(top + max(size.height - 110 - $0.height - top, 0) * down) }
                            .arrives(look.logoEntrance, from: CGSize(width: -200, height: 0), corner: .topLeading,
                                     reduceMotion: reduceMotion)
                    }
                }
            }
        }
        .animation(.easeInOut(duration: look.logoDuration * 0.6), value: format)
        .allowsHitTesting(false)
    }
}

/// The name appears in the chosen way, then a glint crosses the glass.
private struct FormatLogo: View {
    let format: VideoFormat
    var look = Look()
    @State private var landed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The size chosen on the preview page. Multiplied in, not scaled afterwards, so that the glass stays sharp.
    private var k: Double { look.logoSize }
    /// What still has to play; nil once the name is in place.
    private var pending: Lettering? { landed || reduceMotion ? nil : look.lettering }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18 * k, style: .continuous)
        lettering
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.5), radius: 5)   // the glass is clear at the bottom
            .padding(.horizontal, 18 * k).frame(height: 56 * k)
            // Glass takes only a single tint colour, so the fade is a layer on top of it.
            .background(LinearGradient(colors: [.black.opacity(look.logoFade), .clear], startPoint: .top, endPoint: .bottom), in: shape)
            .overlay { glint }
            .clipShape(shape)
            .glassEffect(look.logoGlass.glass, in: shape)
            .onAppear { withAnimation(.bouncy(duration: look.logoDuration).delay(0.15)) { landed = true } }
    }

    private var glint: some View {
        LinearGradient(colors: [.clear, .white.opacity(0.3), .clear], startPoint: .leading, endPoint: .trailing)
            .frame(width: 40 * k, height: 110 * k).rotationEffect(.degrees(20))
            .offset(x: landed ? 170 * k : -170 * k)
            .animation(.easeInOut(duration: 1.1).delay(0.5), value: landed)
            .opacity(reduceMotion ? 0 : 1)
    }

    private var lettering: some View {
        logo
            .blur(radius: pending == .focus ? 8 : 0)
            .scaleEffect(pending == .focus ? 0.8 : 1)
            .rotation3DEffect(.degrees(pending == .flip ? 90 : 0), axis: (x: 1, y: 0, z: 0))
            .offset(y: pending == .roll ? 56 * k : 0)
            .shadow(color: .white.opacity(pending == .light ? 1 : 0), radius: 14)
            .opacity(pending == .focus || pending == .light ? 0 : 1)
    }

    @ViewBuilder private var logo: some View {
        let apart = pending == .together
        switch format {
        case .dolbyVision:
            HStack(spacing: 10 * k) {
                HStack(spacing: 2 * k) {
                    UnevenRoundedRectangle(bottomTrailingRadius: 12.5 * k, topTrailingRadius: 12.5 * k)
                        .frame(width: 16.5 * k, height: 25 * k).offset(x: apart ? -12 * k : 0)
                    UnevenRoundedRectangle(topLeadingRadius: 12.5 * k, bottomLeadingRadius: 12.5 * k)
                        .frame(width: 16.5 * k, height: 25 * k).offset(x: apart ? 12 * k : 0)
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text("Dolby").font(.system(size: 20 * k, weight: .bold))
                    Text("VISION").font(.system(size: 9.5 * k, weight: .medium)).kerning(4 * k)
                }
                .opacity(apart ? 0 : 1).offset(x: apart ? 10 * k : 0)
            }
            .accessibilityElement(children: .ignore).accessibilityLabel("Dolby Vision")
        case .hdr10: wordmark("HDR", "10", apart)
        case .hdr10Plus: wordmark("HDR", "10+", apart)
        case .hlg: wordmark("HLG", "", apart)
        case .sdr: EmptyView()
        }
    }

    private func wordmark(_ first: String, _ second: String, _ apart: Bool) -> some View {
        HStack(spacing: 0) {
            Text(first).offset(x: apart ? -14 * k : 0)
            Text(second).offset(x: apart ? 14 * k : 0)
        }
        .font(.system(size: 24 * k, weight: .heavy).width(.expanded))
        .opacity(apart ? 0 : 1)
        .accessibilityElement(children: .ignore).accessibilityLabel(first + second)
    }
}

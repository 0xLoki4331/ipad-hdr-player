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
        ZStack {
            if isShown, format != .sdr {
                FormatLogo(format: format)
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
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
}

/// The two halves of the Dolby symbol slide together, other names come into focus, and a glint crosses the glass.
private struct FormatLogo: View {
    let format: VideoFormat
    @State private var landed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        logo
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.5), radius: 6)   // the glass is clear at the bottom
            .padding(.horizontal, 28).frame(height: 84)
            // Glass takes only a single tint colour, so the fade is a layer on top of it.
            .background(LinearGradient(colors: [.black.opacity(0.75), .clear], startPoint: .top, endPoint: .bottom), in: shape)
            .overlay {
                LinearGradient(colors: [.clear, .white.opacity(0.3), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 60, height: 160).rotationEffect(.degrees(20))
                    .offset(x: landed ? 240 : -240)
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
            HStack(spacing: 14) {
                HStack(spacing: 3) {
                    UnevenRoundedRectangle(bottomTrailingRadius: 19, topTrailingRadius: 19).frame(width: 25, height: 38)
                        .offset(x: settled ? 0 : -18)
                    UnevenRoundedRectangle(topLeadingRadius: 19, bottomLeadingRadius: 19).frame(width: 25, height: 38)
                        .offset(x: settled ? 0 : 18)
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text("Dolby").font(.system(size: 30, weight: .bold))
                    Text("VISION").font(.system(size: 14, weight: .medium)).kerning(6)
                }
                .opacity(settled ? 1 : 0).offset(x: settled ? 0 : 14)
            }
            .accessibilityElement(children: .ignore).accessibilityLabel("Dolby Vision")
        case .hdr10: wordmark("HDR10")
        case .hdr10Plus: wordmark("HDR10+")
        case .hlg: wordmark("HLG")
        case .sdr: EmptyView()
        }
    }

    private func wordmark(_ text: String) -> some View {
        Text(text).font(.system(size: 36, weight: .heavy).width(.expanded))
            .scaleEffect(settled ? 1 : 0.8).blur(radius: settled ? 0 : 6)
    }
}

import Engine
import SwiftUI

/// The player's logo, buttons and panels over a picture from one of your films, with everything about how they look and
/// move to choose from. The player uses the same settings, so what is chosen here is what films get.
struct LookPage: View {
    let player: Player
    var look = Look()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private enum Topic: String, CaseIterable { case logo = "Logo", buttons = "Buttons", controls = "Controls", panels = "Panels" }
    @State private var topic = Topic.logo
    @State private var format = VideoFormat.dolbyVision
    @State private var logoShown = false
    @State private var controlsShown = true
    @State private var panelShown = true
    @State private var isPlaying = false
    @State private var skipped = 0.0
    @State private var confirmsReset = false
    @State private var picture: CGImage?
    /// Counts the pictures asked for; changing it loads another.
    @State private var request = 0
    @State private var isLoading = false
    @State private var hasFilms = false

    var body: some View {
        ZStack {
            Color.black
            Backdrop(picture: picture, aspect: aspect).id(picture.map { ObjectIdentifier($0) })
            PlacedLogo(format: topic == .logo && logoShown ? format : nil, aspect: aspect)
            stage
            if skipped != 0 {
                SkipBadge(skipped: skipped, duration: 5400, clock: player.engine.clock)
                    .padding(.leading, 19).padding(.top, 25)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .transition(.scale(scale: 0.8, anchor: .topLeading).combined(with: .opacity))
            }
            if panelShown {
                editor
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .arrives(look.panelEntrance, from: CGSize(width: 390, height: 0), corner: .bottomTrailing, reduceMotion: reduceMotion)
            }
            LevelBar(levels: player.levels).padding(.top, 39).padding(.trailing, 20)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        }
        .foregroundStyle(.white)
        .animation(look.controlsFeel.animation(look.controlsDuration), value: controlsShown)
        .animation(look.panelFeel.animation(look.panelDuration), value: panelShown)
        .animation(.bouncy(duration: 0.35), value: skipped)
        .ignoresSafeArea()
        .toolbar(.hidden, for: .navigationBar)
        .statusBarHidden()
        .task(id: request) { await loadPicture() }
        .task {
            try? await Task.sleep(for: .seconds(0.6))   // after the page has slid in
            logoShown = true
        }
    }

    private var aspect: Double { picture.map { Double($0.height) / max(Double($0.width), 1) } ?? 0.5 }

    private func loadPicture() async {
        guard let file = Player.libraryFiles().randomElement() else { return }
        hasFilms = true
        isLoading = true
        defer { isLoading = false }
        let duration = await Task.detached { (try? AetherEngine.probe(url: file))?.durationSeconds }.value
        guard let duration, !Task.isCancelled else { return }
        let frames = FrameExtractor(url: file)
        let image = await frames.thumbnail(at: duration * .random(in: 0.1...0.9), maxWidth: 1920)
        await frames.shutdown()
        if let image, !Task.isCancelled { picture = image }
    }

    /// Takes it away and brings it back, as the player would.
    private func replay(_ shown: Binding<Bool>, after duration: Double) {
        Task {
            shown.wrappedValue = false
            try? await Task.sleep(for: .seconds(duration + 0.3))
            shown.wrappedValue = true
        }
    }

    private func replayLogo() { replay($logoShown, after: look.logoDuration * 0.6) }

    // MARK: The player's own controls

    private var stage: some View {
        GlassEffectContainer(spacing: 0) {
            VStack(alignment: .leading) {
                if controlsShown {
                    IconButton(title: "Close", symbol: "xmark") { dismiss() }
                        .frame(width: 45, height: 45).glassEffect(.regular.interactive(), in: .circle)
                        .padding(.horizontal, 20)
                        .arrives(look.controlsEntrance, from: CGSize(width: 0, height: -40), corner: .top, reduceMotion: reduceMotion)
                }
                Spacer()
                if controlsShown {
                    HStack(spacing: 16) {
                        HStack(spacing: 0) {
                            IconButton(title: "Back", symbol: "gobackward.10", motion: .back) {}
                            IconButton(title: isPlaying ? "Pause" : "Play", symbol: isPlaying ? "pause.fill" : "play.fill",
                                       size: 24, motion: .replace) { isPlaying.toggle() }
                            IconButton(title: "Forward", symbol: "goforward.10", motion: .forward) {}
                        }.glassEffect(.regular.interactive(), in: .capsule)
                        HStack(spacing: 0) {
                            IconButton(title: "Settings", symbol: "switch.2") {}
                            IconButton(title: "Audio and subtitles", symbol: "list.bullet") {}
                        }.glassEffect(.regular.interactive(), in: .capsule)
                    }
                    .padding(.horizontal, 65)
                    .arrives(look.controlsEntrance, from: CGSize(width: 0, height: 40), corner: .bottom, reduceMotion: reduceMotion)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .padding(.top, 37).padding(.bottom, 38)
    }

    // MARK: The choices

    private var editor: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Show", selection: $topic) { ForEach(Topic.allCases, id: \.self) { Text($0.rawValue) } }.pickerStyle(.segmented)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    warnings
                    switch topic {
                    case .logo: logoChoices
                    case .buttons: buttonChoices
                    case .controls: controlsChoices
                    case .panels: panelChoices
                    }
                    Divider()
                    HStack {
                        if hasFilms { Button(isLoading ? "Loading…" : "Another Picture") { request += 1 }.disabled(isLoading) }
                        Spacer()
                        Button("Reset All") { confirmsReset = true }
                            .confirmationDialog("Put everything back to how it was?", isPresented: $confirmsReset, titleVisibility: .visible) {
                                Button("Reset All", role: .destructive) { Look.reset(); replayLogo() }
                            }
                    }.buttonStyle(.bordered).font(.footnote.weight(.medium))
                }
            }.scrollIndicators(.hidden)
        }
        .padding(22)
        .frame(width: 369).frame(maxHeight: 560)
        .clipShape(.rect(cornerRadius: 36))
        .glassEffect(.regular, in: .rect(cornerRadius: 36))
        .padding(.horizontal, 10).padding(.top, 37).padding(.bottom, 38)
    }

    @ViewBuilder private var warnings: some View {
        if reduceTransparency { note("Reduce Transparency is on in the iPad's Accessibility settings. It makes all glass solid.") }
        if reduceMotion { note("Reduce Motion is on in the iPad's Accessibility settings, so things only fade here and in the player.") }
    }

    @ViewBuilder private var logoChoices: some View {
        Picker("Format", selection: $format) {
            Text("Dolby").tag(VideoFormat.dolbyVision)
            Text("HDR10+").tag(VideoFormat.hdr10Plus)
            Text("HDR10").tag(VideoFormat.hdr10)
            Text("HLG").tag(VideoFormat.hlg)
        }.pickerStyle(.segmented).onChange(of: format) { replayLogo() }
        LookSlider(title: "Size", value: look.$logoSize, range: 0.6...1.8)
        LookSlider(title: "Left to right", value: look.$logoAcross, range: 0...1)
        LookSlider(title: "Top to bottom", value: look.$logoDown, range: 0...1)
        LookSlider(title: "Black fade", value: look.$logoFade, range: 0...0.9)
        LookSlider(title: "Animation time", value: look.$logoDuration, range: 0.3...2, unit: "s", released: replayLogo)
        LookSlider(title: "Stays for", value: look.$logoStay, range: 2...10, unit: "s")
        Choices(title: "Glass", selection: look.$logoGlass) {}
        Choices(title: "Logo arrives", selection: look.$logoEntrance, chosen: replayLogo)
        Choices(title: "Name appears", selection: look.$lettering, chosen: replayLogo)
    }

    @ViewBuilder private var buttonChoices: some View {
        note("Choose one, then tap the buttons at the bottom left.")
        Choices(title: "Buttons when tapped", selection: look.$tapEffect) {}
        Choices(title: "Play and pause", selection: look.$playSwap) { isPlaying.toggle() }
        note("The skip arrows always turn the way they skip.")
    }

    @ViewBuilder private var controlsChoices: some View {
        let again = { replay($controlsShown, after: look.controlsDuration) }
        Choices(title: "Controls arrive", selection: look.$controlsEntrance, chosen: again)
        Choices(title: "Movement", selection: look.$controlsFeel, chosen: again)
        LookSlider(title: "Time", value: look.$controlsDuration, range: 0.15...1.2, unit: "s", released: again)
    }

    @ViewBuilder private var panelChoices: some View {
        let again = { replay($panelShown, after: look.panelDuration) }
        // Not .glass: the panels are not in a glass container.
        Choices(title: "Panels arrive", options: Entrance.allCases.filter { $0 != .glass }, selection: look.$panelEntrance, chosen: again)
        Choices(title: "Movement", selection: look.$panelFeel, chosen: again)
        LookSlider(title: "Time", value: look.$panelDuration, range: 0.15...1.2, unit: "s", released: again)
        Text("See also").font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
        HStack {
            Button("Skip card") {
                Task {
                    controlsShown = false   // the card takes the place of Close
                    skipped = 10
                    try? await Task.sleep(for: .seconds(0.8))
                    skipped = 20
                    try? await Task.sleep(for: .seconds(1))
                    skipped = 0
                    controlsShown = true
                }
            }.disabled(skipped != 0)
            Button("Brightness bar") {
                player.levels.read()
                player.levels.set(.brightness, to: player.levels.brightness)   // shows the bar, changes nothing
            }
        }.buttonStyle(.bordered).font(.footnote.weight(.medium))
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.white.opacity(0.6)).fixedSize(horizontal: false, vertical: true)
    }
}

/// A still from a film, or colours when there is none. Drifts, because glass shows best over something that moves.
private struct Backdrop: View {
    let picture: CGImage?
    let aspect: Double
    @State private var drifts = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if let picture {
                Image(decorative: picture, scale: 1).resizable()
            } else {
                LinearGradient(colors: [.orange, .pink, .purple, .blue, .teal, .yellow], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
        .scaleEffect(drifts ? 1.25 : 1)
        .animation(.easeInOut(duration: 8).repeatForever(autoreverses: true), value: drifts)
        .aspectRatio(1 / aspect, contentMode: .fit)
        .clipped()
        .onAppear { drifts = !reduceMotion }
        .accessibilityHidden(true)
    }
}

private struct LookSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var unit = "%"
    var released: @MainActor () -> Void = {}

    private var shown: String {
        unit == "%" ? value.formatted(.percent.precision(.fractionLength(0))) : value.formatted(.number.precision(.fractionLength(1...2))) + " s"
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(title).frame(width: 104, alignment: .leading).accessibilityHidden(true)
            Slider(value: $value, in: range) { Text(title) } onEditingChanged: { if !$0 { released() } }.accessibilityValue(shown)
            Text(shown).monospacedDigit().frame(width: 52, alignment: .trailing).accessibilityHidden(true)
        }.font(.footnote.weight(.medium))
    }
}

/// Every option as a button. Tapping the chosen one again plays it again.
private struct Choices<Option: RawRepresentable & CaseIterable & Hashable>: View where Option.RawValue == String {
    let title: String
    var options = Array(Option.allCases)
    @Binding var selection: Option
    let chosen: @MainActor () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 98), spacing: 8)], spacing: 8) {
                ForEach(options, id: \.self) { option in
                    Button { selection = option; chosen() } label: {
                        Text(option.rawValue).font(.footnote.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .background(option == selection ? accent : Color.white.opacity(0.12), in: .capsule)
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(option == selection ? .isSelected : [])
                }
            }
        }
    }
}

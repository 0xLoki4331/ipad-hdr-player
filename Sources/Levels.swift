import AVFAudio
import Engine
import MediaPlayer
import SwiftUI

/// Screen brightness and system volume, for the swipes and the bars at the top.
@MainActor
final class Levels: ObservableObject {
    enum Kind { case volume, brightness }

    @Published private(set) var volume = Double(AVAudioSession.sharedInstance().outputVolume)
    @Published private(set) var brightness = 0.5
    /// The level that just changed, shown for a moment even while the controls are hidden.
    @Published private(set) var flashing: Kind?

    /// iPadOS has no call to set the system volume. The slider inside Apple's volume view does set
    /// it, and having that view on screen also keeps the system's own volume bar away.
    let volumeView = MPVolumeView(frame: CGRect(x: 0, y: 0, width: 100, height: 20))
    /// Used only if that slider ever disappears from Apple's view.
    var fallbackVolume: (Float) -> Void = { _ in }

    private var volumeSetAt = Date.distantPast
    private var volumeObservation: NSKeyValueObservation?
    private var hiding: Task<Void, Never>?

    init() {
        // Catches the hardware buttons too.
        volumeObservation = AVAudioSession.sharedInstance().observe(\.outputVolume, options: .new) { [weak self] _, change in
            guard let new = change.newValue else { return }
            Task { @MainActor in
                // Our own change coming back, in the system's coarser steps, would make the bar jitter.
                guard let self, Date.now.timeIntervalSince(self.volumeSetAt) > 0.5 else { return }
                self.volume = Double(new)
                self.flash(.volume)
            }
        }
    }

    func value(_ kind: Kind) -> Double { kind == .volume ? volume : brightness }

    func set(_ kind: Kind, to newValue: Double) {
        let value = min(max(newValue, 0), 1)
        switch kind {
        case .brightness:
            brightness = value
            screen?.brightness = value
        case .volume:
            volume = value
            volumeSetAt = .now
            if let slider = volumeView.subviews.lazy.compactMap({ $0 as? UISlider }).first {
                slider.value = Float(value)
                slider.sendActions(for: .valueChanged)
            } else {
                Log.write("[app] no system volume slider, changing the player's own volume")
                fallbackVolume(Float(value))
            }
        }
        flash(kind)
    }

    /// Control Center and auto-brightness change it behind our back.
    func readBrightness() { if let screen { brightness = screen.brightness } }

    private var screen: UIScreen? {
        UIApplication.shared.connectedScenes.lazy.compactMap { ($0 as? UIWindowScene)?.screen }.first
    }

    private func flash(_ kind: Kind) {
        flashing = kind
        hiding?.cancel()
        hiding = Task {
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { flashing = nil }
        }
    }
}

struct SystemVolumeView: UIViewRepresentable {
    let view: MPVolumeView
    func makeUIView(context: Context) -> MPVolumeView { view }
    func updateUIView(_ uiView: MPVolumeView, context: Context) {}
}

/// Both bars with the controls; otherwise only the one being changed, small and dim.
struct LevelBars: View {
    @ObservedObject var levels: Levels
    let showBoth: Bool
    let touched: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            if showBoth || levels.flashing == .volume {
                LevelBar(title: "Volume", symbol: levels.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill",
                         value: levels.volume) { levels.set(.volume, to: $0); touched() }
            }
            if showBoth || levels.flashing == .brightness {
                LevelBar(title: "Brightness", symbol: "sun.max.fill",
                         value: levels.brightness) { levels.set(.brightness, to: $0); touched() }
            }
        }
        .opacity(showBoth ? 1 : 0.55)
        .animation(.easeInOut(duration: 0.25), value: levels.flashing)
        .onReceive(NotificationCenter.default.publisher(for: UIScreen.brightnessDidChangeNotification)) { _ in
            levels.readBrightness()
        }
        .onAppear { levels.readBrightness() }
    }
}

private struct LevelBar: View {
    let title: String
    let symbol: String
    let value: Double
    let set: (Double) -> Void
    @State private var start: Double?
    @GestureState private var dragging = false
    private let width = 96.0

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.caption2).frame(width: 18)
            Capsule().fill(.white.opacity(0.25)).frame(width: width, height: 4)
                .overlay(alignment: .leading) { Capsule().fill(.white).frame(width: width * value, height: 4) }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12).frame(height: 32)
        .glassEffect(.clear, in: .capsule)
        .contentShape(Rectangle().inset(by: -8))
        .gesture(DragGesture(minimumDistance: 2)
            .updating($dragging) { _, state, _ in state = true }
            .onChanged { drag in
                if start == nil { start = value }
                set((start ?? value) + drag.translation.width / width)
            })
        .onChange(of: dragging) { if !dragging { start = nil } }   // also when the system cancels the drag
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value.formatted(.percent.precision(.fractionLength(0))))
        .accessibilityAdjustableAction { set(value + ($0 == .increment ? 0.1 : -0.1)) }
    }
}

/// The picture itself: tap for the controls, double-tap a side to skip, swipe up or down on the
/// right for brightness and on the left for volume.
struct TouchSurface: View {
    let player: Player
    let toggleControls: () -> Void
    /// A drag keeps the level it began with; `kind` is nil when the drag is not ours to handle.
    @State private var drag: (kind: Levels.Kind?, start: Double)?
    @GestureState private var dragging = false
    @State private var skipped = 0.0

    var body: some View {
        GeometryReader { geo in
            Color.clear.contentShape(Rectangle())
                .gesture(
                    SpatialTapGesture(count: 2).onEnded { skip(right: $0.location.x > geo.size.width / 2) }
                        .exclusively(before: SpatialTapGesture().onEnded { tap in
                            // Tapping on after a double tap keeps skipping.
                            if skipped == 0 { toggleControls() } else { skip(right: tap.location.x > geo.size.width / 2) }
                        }))
                .simultaneousGesture(swipe(in: geo.size))
                .accessibilityLabel("Show or hide controls")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { toggleControls() }
            if skipped != 0 {
                Label("\(Int(abs(skipped))) s", systemImage: skipped > 0 ? "forward.fill" : "backward.fill")
                    .font(.headline.monospacedDigit()).foregroundStyle(.white)
                    .padding(.horizontal, 20).frame(height: 48)
                    .glassEffect(.clear, in: .capsule)
                    .position(x: geo.size.width * (skipped > 0 ? 0.82 : 0.18), y: geo.size.height / 2)
                    .allowsHitTesting(false).transition(.opacity)
            }
        }
        .onChange(of: dragging) { if !dragging { drag = nil } }
        .animation(.easeOut(duration: 0.2), value: skipped)
        .task(id: skipped) {
            try? await Task.sleep(for: .seconds(0.9))
            if !Task.isCancelled { skipped = 0 }
        }
    }

    private func skip(right: Bool) {
        let step = right ? 10.0 : -10.0
        skipped = skipped * step > 0 ? skipped + step : step
        player.skip(step)
    }

    private func swipe(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .updating($dragging) { _, state, _ in state = true }
            .onChanged { change in
                if drag == nil {
                    // Swipes from the edges belong to Control Center and the Home bar.
                    let ours = abs(change.translation.height) > abs(change.translation.width)
                        && change.startLocation.y > 40 && change.startLocation.y < size.height - 40
                    let kind: Levels.Kind = change.startLocation.x > size.width / 2 ? .brightness : .volume
                    if ours, kind == .brightness { player.levels.readBrightness() }
                    drag = (ours ? kind : nil, player.levels.value(kind))
                }
                guard let drag, let kind = drag.kind else { return }
                player.levels.set(kind, to: drag.start - change.translation.height / (size.height * 0.6))
            }
    }
}

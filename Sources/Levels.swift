import AVFAudio
import Engine
import MediaPlayer
import SwiftUI

let skipIntervalKey = "skipInterval"

/// "0:39", "1:43:28"
func timecode(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0 else { return "--:--" }
    return Duration.seconds(seconds.rounded(.down))
        .formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
}

/// Screen brightness and system volume, for the swipes and the bar at the top.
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

    /// Control Center, auto-brightness and the buttons change these behind our back.
    func read() {
        if let screen { brightness = screen.brightness }
        volume = Double(AVAudioSession.sharedInstance().outputVolume)
    }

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

/// The level being changed, small and dim at the top, gone a moment after the finger lifts.
struct LevelBar: View {
    @ObservedObject var levels: Levels
    private let width = 114.0

    var body: some View {
        ZStack {
            if let kind = levels.flashing {
                let value = levels.value(kind)
                let percent = value.formatted(.percent.precision(.fractionLength(0)))
                HStack(spacing: 10) {
                    Text(percent).font(.subheadline.monospacedDigit()).frame(width: 42, alignment: .leading)
                    Capsule().fill(.white.opacity(0.15)).frame(width: width, height: 6)
                        .overlay(alignment: .leading) { Capsule().fill(.white).frame(width: 10 + (width - 10) * value) }
                        .overlay(alignment: .leading) { Circle().frame(width: 10, height: 10).offset(x: (width - 10) * value) }
                    // The speaker's waves light up with the volume.
                    Image(systemName: kind == .brightness ? "sun.max.fill" : value == 0 ? "speaker.slash.fill" : "speaker.wave.3.fill",
                          variableValue: value)
                        .font(.subheadline).frame(width: 24)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10).frame(height: 40)
                .glassEffect(.film, in: .capsule)
                .opacity(0.75)
                .transition(.scale(scale: 0.8, anchor: .topTrailing).combined(with: .opacity))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(kind == .brightness ? "Brightness" : "Volume")
                .accessibilityValue(percent)
            }
        }
        .animation(.bouncy(duration: 0.35), value: levels.flashing)
        .allowsHitTesting(false)
    }
}

/// "0:10 →" with the new position, in the corner after a double tap.
private struct SkipBadge: View {
    let skipped: Double
    let duration: Double
    @ObservedObject var clock: PlaybackClock

    var body: some View {
        VStack(spacing: 7) {
            HStack(spacing: 8) {
                if skipped < 0 { Image(systemName: "arrow.left").symbolEffect(.bounce, value: skipped) }
                Text(timecode(abs(skipped))).contentTransition(.numericText(value: abs(skipped)))
                if skipped > 0 { Image(systemName: "arrow.right").symbolEffect(.bounce, value: skipped) }
                Spacer(minLength: 0)
            }.font(.system(size: 24, weight: .bold))
            GeometryReader { geo in
                Capsule().fill(.white.opacity(0.3)).overlay(alignment: .leading) {
                    Capsule().fill(.white).frame(width: geo.size.width * min(clock.currentTime / max(duration, 1), 1))
                }
            }.frame(height: 2)
            HStack {
                Text(timecode(clock.currentTime))
                Spacer()
                Text(timecode(duration)).foregroundStyle(.white.opacity(0.5))
            }.font(.subheadline)
        }
        .lineLimit(1).minimumScaleFactor(0.7)   // for films over an hour
        .monospacedDigit().foregroundStyle(.white)
        .padding(.horizontal, 13).frame(width: 131, height: 80)
        .glassEffect(.film, in: .rect(cornerRadius: 24))
        .accessibilityElement(children: .combine)
    }
}

/// The picture itself: tap the middle to pause, anywhere else for the controls, double-tap a side to skip, swipe up or down on the
/// right for brightness and on the left for volume, pinch to fill the screen.
struct TouchSurface: View {
    @ObservedObject var player: Player
    /// The controls show the time already, so the badge is only for when they are hidden.
    let showsSkipBadge: Bool
    /// How far two fingers have moved apart, 1 when there are none.
    @Binding var pinch: Double
    let toggleControls: () -> Void
    @GestureState private var magnification: Double? = nil
    /// A drag keeps the level it began with; `kind` is nil when the drag is not ours to handle.
    @State private var drag: (kind: Levels.Kind?, start: Double)?
    @GestureState private var dragging = false
    @State private var skipped = 0.0
    @AppStorage(skipIntervalKey) private var interval = 10

    var body: some View {
        GeometryReader { geo in
            Color.clear.contentShape(Rectangle())
                .gesture(
                    SpatialTapGesture(count: 2).onEnded { skip(right: $0.location.x > geo.size.width / 2) }
                        .exclusively(before: SpatialTapGesture().onEnded { tap in
                            // Tapping on after a double tap keeps skipping.
                            if skipped != 0 { skip(right: tap.location.x > geo.size.width / 2) } else { toggleControls() }
                        }))
                // Its own view, because the one under it first waits whether a second tap follows.
                .overlay {
                    Color.clear.frame(width: 180, height: 180).contentShape(Circle())
                        .onTapGesture { player.togglePlay() }.accessibilityHidden(true)
                }
                .simultaneousGesture(swipe(in: geo.size))
                .simultaneousGesture(
                    MagnifyGesture()
                        .updating($magnification) { change, state, _ in state = Double(change.magnification) }
                        .onEnded { if abs($0.magnification - 1) > 0.05 { player.fillsScreen = $0.magnification > 1 } })
                .accessibilityLabel("Show or hide controls")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { toggleControls() }
                .accessibilityAction(named: player.fillsScreen ? "Show the whole picture" : "Fill the screen") { player.fillsScreen.toggle() }
            if skipped != 0, showsSkipBadge {
                SkipBadge(skipped: skipped, duration: player.engine.duration, clock: player.engine.clock)
                    .padding(.leading, 19).padding(.top, 25).allowsHitTesting(false)
                    .transition(.scale(scale: 0.8, anchor: .topLeading).combined(with: .opacity))
            }
        }
        .onChange(of: dragging) { if !dragging { drag = nil } }
        .onChange(of: magnification) { pinch = magnification ?? 1 }
        .animation(.bouncy(duration: 0.35), value: skipped)
        .task(id: skipped) {
            try? await Task.sleep(for: .seconds(0.9))
            if !Task.isCancelled { skipped = 0 }
        }
    }


    private func skip(right: Bool) {
        let step = Double(right ? interval : -interval)
        skipped = skipped * step > 0 ? skipped + step : step
        player.skip(step)
    }

    private func swipe(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .updating($dragging) { _, state, _ in state = true }
            .onChanged { change in
                if magnification != nil {
                    // The first finger of a pinch may already have moved a level.
                    if let drag, let kind = drag.kind { player.levels.set(kind, to: drag.start) }
                    drag = (nil, 0)
                    return
                }
                if drag == nil {
                    // Swipes from the edges belong to Control Center and the Home bar.
                    let ours = abs(change.translation.height) > abs(change.translation.width)
                        && change.startLocation.y > 40 && change.startLocation.y < size.height - 40
                    let kind: Levels.Kind = change.startLocation.x > size.width / 2 ? .brightness : .volume
                    if ours { player.levels.read() }
                    drag = (ours ? kind : nil, player.levels.value(kind))
                }
                guard let drag, let kind = drag.kind else { return }
                player.levels.set(kind, to: drag.start - change.translation.height / (size.height * 0.6))
            }
    }
}

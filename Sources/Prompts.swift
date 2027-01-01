import Engine
import SwiftUI

/// What the film offers at the right moment: past the intro, and on to the next episode.
struct Prompts: View {
    @ObservedObject var player: Player
    @ObservedObject var engine: AetherEngine
    @ObservedObject var clock: PlaybackClock
    @ObservedObject private var library = Library.shared
    @AppStorage(PlayMode.key) private var mode = PlayMode.nextEpisode
    /// Seconds of film played since the card came up or the last jump. So the countdown stops while the film is paused,
    /// and looking ahead for a scene after the credits does not end it.
    @State private var waited = 0.0

    var body: some View {
        let time = clock.currentTime
        let skip = isOpen ? player.marks.skip(at: time) : nil
        let next = offered(at: time)
        // Without known credits the episode plays to its end, and the end itself starts the next one.
        let isCounting = mode != .once && time >= player.marks.credits ?? engine.duration - 30
        let left = player.marks.credits == nil ? engine.duration - time : min(10 - waited, engine.duration - time)
        let isOver = next != nil && player.marks.credits != nil && mode != .once && waited >= 10
        ZStack(alignment: .bottomTrailing) {
            if let next, let show = player.episode?.show {
                card(next, of: show, left: isCounting ? Int(max(left, 0).rounded(.up)) : nil)
                    .transition(.scale(scale: 0.85, anchor: .bottomTrailing).combined(with: .opacity))
            } else if let skip {
                Button { Task { await player.seek(to: skip.end) } } label: {
                    Label("Skip \(skip.name)", systemImage: "forward.fill").fontWeight(.semibold)
                        .padding(.horizontal, 22).frame(height: 50).contentShape(Capsule())
                }
                .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .capsule)
                .transition(.scale(scale: 0.85, anchor: .bottomTrailing).combined(with: .opacity))
            }
        }
        .animation(.bouncy(duration: 0.4), value: skip)
        .animation(.bouncy(duration: 0.4), value: next)
        .onChange(of: next) { waited = 0 }
        .onChange(of: time) { before, now in
            guard next != nil, now >= player.marks.credits ?? 0 else { return waited = 0 }
            waited = (0...2).contains(now - before) ? waited + now - before : 0
        }
        .onChange(of: isOver) { if isOver { player.playNext() } }
    }

    /// The engine still has the times of the last film while it loads another.
    private var isOpen: Bool {
        switch engine.state {
        case .playing, .paused, .seeking, .ended: return engine.duration > 0
        default: return false
        }
    }

    private func offered(at time: Double) -> Video? {
        guard isOpen, mode != .repeatOne, !player.staysHere, time >= player.marks.nextEpisode(duration: engine.duration) else { return nil }
        return player.episode?.next
    }

    private func card(_ video: Video, of show: Title, left: Int?) -> some View {
        let episode = library.episode(video, of: show)
        let place = "S\(video.name.season ?? 1) E\(video.name.episode ?? 1)"
        return HStack(spacing: 4) {
            Button { player.playNext() } label: {
                HStack(spacing: 14) {
                    Picture(episode?.still, library.still(video.url), library.online[show.id]?.background)
                        .frame(width: 128, height: 72)
                        .overlay { Image(systemName: "play.fill").font(.title3).shadow(color: .black.opacity(0.6), radius: 6) }
                        .clipShape(.rect(cornerRadius: 14))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(left.map { "Next episode in \($0)" } ?? "Next episode")
                            .font(.footnote.weight(.semibold)).monospacedDigit().foregroundStyle(.white.opacity(0.7))
                            .contentTransition(.numericText(countsDown: true)).animation(.snappy, value: left)
                        Text(episode?.name ?? library.name(show)).font(.headline).lineLimit(1)
                        Text(place).font(.subheadline).foregroundStyle(.white.opacity(0.7))
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.contentShape(Rectangle())
            }
            .buttonStyle(CardStyle()).accessibilityLabel("Play next episode, \(place)")
            Button { player.stay() } label: {
                Image(systemName: "xmark").font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.7)).frame(width: 44, height: 72).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Stay with this episode")
        }
        .padding(.leading, 12).padding(.vertical, 12).frame(width: 390)
        .glassEffect(.regular, in: .rect(cornerRadius: 26))
    }
}

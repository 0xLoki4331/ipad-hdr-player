import SwiftUI

/// Everything about one show or film: its picture behind, the chosen episode in front, the seasons and the cast below.
struct TitlePage: View {
    let player: Player
    /// As it was when tapped; the library may know more by now.
    let opened: Title
    @ObservedObject private var library = Library.shared
    @ObservedObject private var laptop = Laptop.shared
    @Environment(\.openURL) private var openURL
    /// The episode tapped. Until then, and after watching something, it is the one to watch next.
    @State private var chosen: Video?
    @State private var isStoryOpen = false
    @State private var isPastLogo = false
    @State private var choosing = false
    @Namespace private var ring

    private let margin = 32.0

    private var title: Title { library.titles.first { $0.id == opened.id } ?? opened }
    private var online: OnlineInfo? { library.online[title.id] }
    private var shown: Video { title.videos.first { $0.id == chosen?.id } ?? library.upNext(title) ?? title.videos[0] }

    var body: some View {
        GeometryReader { geo in
            let isWide = geo.size.width > geo.size.height
            let top = geo.safeAreaInsets.top
            let height = geo.size.height + top
            // The first episodes show below the text, without scrolling.
            let front: Double = height * (hasList ? (isWide ? 0.68 : 0.62) : 0.8)
            let back: Double = height * (isWide ? 0.84 : 0.62)
            let pastLogo: Double = height * (isWide ? 0.2 : 0.25)
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    about
                        .fixedSize(horizontal: false, vertical: true)   // or the story is cut short to fit the height below
                        .frame(maxWidth: isWide ? geo.size.width * 0.5 : .infinity, alignment: .leading)
                        .padding(.horizontal, margin).padding(.top, top + 8)
                        .frame(minHeight: front, alignment: .bottomLeading)
                    ForEach(rows) { row($0.name, $0.videos) }
                    cast
                    file
                }
                .frame(maxWidth: .infinity, alignment: .leading)   // a film has nothing else as wide as the screen
                .padding(.bottom, 40)
                .background(alignment: .top) { Backdrop(online: online, still: library.still(title.videos[0].url), height: back) }
            }
            .ignoresSafeArea(edges: .top)
            .scrollIndicators(.hidden)
            .scrollEdgeEffectStyle(.hard, for: .top).scrollEdgeEffectHidden(!isPastLogo, for: .top)
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > pastLogo } action: { _, isPast in
                withAnimation(.easeInOut(duration: 0.2)) { isPastLogo = isPast }
            }
        }
        .background(.black)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(library.name(title)).font(.headline).lineLimit(1).opacity(isPastLogo ? 1 : 0).accessibilityHidden(!isPastLogo)
            }.sharedBackgroundVisibility(.hidden)
            ToolbarItem(placement: .primaryAction) {
                Menu("More", systemImage: "ellipsis") {
                    if title.isShow {
                        let isDone = title.videos.allSatisfy { library.isWatched($0) }
                        Button(isDone ? "Mark All as Unwatched" : "Mark All as Watched", systemImage: isDone ? "eye.slash" : "eye") {
                            title.videos.forEach { library.setWatched(!isDone, $0) }
                        }
                    }
                    Button("Change Poster and Info", systemImage: "photo") { choosing = true }
                }.tint(.white)
            }
        }
        .toolbarVisibility(.hidden, for: .tabBar)
        .sheet(isPresented: $choosing) { MatchPicker(title: title) }
        .onChange(of: library.isWatching) { if !library.isWatching { chosen = nil } }
        .task(id: online?.id) { await library.loadPeople(title) }
        .modifier(Informed(title: title, file: shown.url))
    }

    // MARK: In front

    private var about: some View {
        let video = shown
        let info = library.info[video.url.lastPathComponent]
        let episode = library.episode(video, of: title)
        return VStack(alignment: .leading, spacing: 14) {
            Logo(url: online?.logo, name: library.name(title))
            ZStack(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 8) {
                    if title.isShow {
                        Text("S\(video.name.season ?? 1) • E\(video.name.episode ?? 1)" + (episode?.name.map { " - \($0)" } ?? "")).font(.title3.bold()).lineLimit(2)
                    }
                    HStack(spacing: 10) {
                        line([info.map { Library.length($0.duration) }, title.isShow ? episode?.aired.flatMap({ Self.day($0) }) ?? online?.year : online?.year ?? title.year,
                              info?.resolution])
                        if let format = info?.format { FormatMark(format: format) }
                    }
                    HStack(spacing: 14) {
                        if let rating = online?.rating {
                            Label(rating, systemImage: "star.fill").labelStyle(Rating()).accessibilityLabel("Rated \(rating) at IMDb")
                        }
                        line([online?.genres.prefix(3).joined(separator: ", ")])
                    }
                    if let story = episode?.story ?? online?.story {
                        Button { withAnimation(.smooth(duration: 0.3)) { isStoryOpen.toggle() } } label: {
                            Text(story).lineLimit(isStoryOpen ? nil : 3).multilineTextAlignment(.leading).foregroundStyle(.white.opacity(0.9))
                        }.buttonStyle(.plain).accessibilityHint(isStoryOpen ? "Shows less" : "Shows all of it")
                    }
                }
                .font(.callout).shadow(color: .black.opacity(0.35), radius: 6)
                .id(video.id).transition(.blurReplace)
            }
            buttons(video)
        }
    }

    private func buttons(_ video: Video) -> some View {
        let position = library.position(video)
        let isWatched = library.isWatched(video)
        return GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                PlayButton(player: player, video: video)
                if let trailer = online?.trailer, let url = URL(string: "https://www.youtube.com/watch?v=\(trailer)") {
                    Button { openURL(url) } label: { Text("Trailer").fontWeight(.medium).frame(width: 96, height: 46) }
                        .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .capsule)
                }
                round(isWatched ? "Mark as Unwatched" : "Mark as Watched", isWatched ? "eye.fill" : "eye") { library.setWatched(!isWatched, video) }
                if position > 0 {
                    round("Play from the Beginning", "arrow.counterclockwise") { player.open(video.url, fromStart: true) }
                }
            }
        }
        .animation(.bouncy(duration: 0.35), value: position > 0)
    }

    private func round(_ name: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).contentTransition(.symbolEffect(.replace)).frame(width: 46, height: 46).contentShape(Circle())
        }.buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle).accessibilityLabel(name)
    }

    /// What is known of these, with room between.
    @ViewBuilder private func line(_ parts: [String?]) -> some View {
        let text = parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "   ")
        if !text.isEmpty { Text(text).foregroundStyle(.white.opacity(0.7)) }
    }

    /// "2007-07-27" is "27 Jul 2007", or however the iPad writes it.
    private static func day(_ text: String) -> String? {
        (try? Date(text, strategy: Date.ISO8601FormatStyle().year().month().day()))?.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: .gmt))
    }

    // MARK: Below

    /// A film is listed only when there are several versions to choose from.
    private var hasList: Bool { title.isShow || title.videos.count > 1 }

    private struct Row: Identifiable {
        let name: String
        let videos: [Video]
        var id: String { name }
    }

    private var rows: [Row] {
        if title.isShow { return title.seasons.map { season in Row(name: "Season \(season)", videos: title.videos.filter { $0.name.season == season }) } }
        return hasList ? [Row(name: "Versions", videos: title.videos)] : []
    }

    private func header(_ name: String) -> some View {
        Text(name).font(.title3.bold()).accessibilityAddTraits(.isHeader).padding(.horizontal, margin)
    }

    private func row(_ name: String, _ videos: [Video]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            header(name)
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 10) { ForEach(videos) { card($0) } }.padding(.horizontal, margin - 6)
                }
                .scrollIndicators(.hidden).scrollClipDisabled()
                .onAppear { if videos.contains(shown) { proxy.scrollTo(shown.id, anchor: .center) } }
            }
        }
    }

    /// The first tap shows an episode above, the second plays it.
    private func card(_ video: Video) -> some View {
        let episode = library.episode(video, of: title)
        let number = video.name.episode ?? 1
        let name = title.isShow ? episode?.name.map { "\(number). \($0)" } ?? "Episode \(number)" : video.url.lastPathComponent
        let info = library.info[video.url.lastPathComponent]
        let isShown = video == shown
        let isWatched = library.isWatched(video)
        return Button {
            if isShown { player.open(video.url) } else { withAnimation(.smooth(duration: 0.35)) { chosen = video; isStoryOpen = false } }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Picture(episode?.still, library.still(video.url)).frame(width: 232, height: 130.5)
                    .overlay(alignment: .bottom) { if let progress = library.progress(video) { ProgressLine(value: progress) } }
                    .overlay(alignment: .topTrailing) { if isWatched { WatchedMark().padding(8) } }
                    .overlay { if isShown { PlayMark().transition(.scale(scale: 0.6).combined(with: .opacity)) } }
                    .clipShape(.rect(cornerRadius: 14))
                    .padding(6)
                    .overlay {
                        if isShown { RoundedRectangle(cornerRadius: 20).strokeBorder(.white, lineWidth: 2.5).matchedGeometryEffect(id: "ring", in: ring) }
                    }
                Group {
                    Text(name).font(.subheadline.weight(.medium))
                    Text(library.timeLeft(video) ?? info.map { title.isShow ? Library.length($0.duration) : $0.quality } ?? " ").font(.footnote).foregroundStyle(.secondary)
                }.lineLimit(1).padding(.horizontal, 6)
            }.frame(width: 244, alignment: .leading)
        }
        .buttonStyle(CardStyle())
        .accessibilityAddTraits(isShown ? .isSelected : []).accessibilityHint(isShown ? "Plays it" : "Shows its details")
        .contextMenu {
            Button("Play", systemImage: "play") { player.open(video.url) }
            Button(isWatched ? "Mark as Unwatched" : "Mark as Watched", systemImage: isWatched ? "eye.slash" : "eye") { library.setWatched(!isWatched, video) }
        }
        .task(id: [library.isWatching, laptop.isThere]) { if !library.isWatching { await library.load(video.url) } }
    }

    @ViewBuilder private var cast: some View {
        if let people = online?.people, !people.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                header("Cast")
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 16) {
                        // By place: one actor can play two parts.
                        ForEach(Array(people.enumerated()), id: \.offset) { _, person in
                            VStack(spacing: 2) {
                                Picture(person.photo)
                                    .overlay { if person.photo == nil { Image(systemName: "person.fill").font(.largeTitle).foregroundStyle(.tertiary) } }
                                    .frame(width: 104, height: 104).clipShape(.rect(cornerRadius: 20)).padding(.bottom, 6)
                                Text(person.name).font(.footnote.weight(.medium))
                                Text(person.role ?? " ").font(.caption).foregroundStyle(.secondary)
                            }.lineLimit(2).multilineTextAlignment(.center).frame(width: 112).accessibilityElement(children: .combine)
                        }
                    }.padding(.horizontal, margin)
                }.scrollIndicators(.hidden).scrollClipDisabled()
            }
        } else if let names = online?.cast, !names.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                header("Cast")
                Text(names.joined(separator: ", ")).foregroundStyle(.secondary).padding(.horizontal, margin)
            }
        }
    }

    private var file: some View {
        let info = library.info[shown.url.lastPathComponent]
        return VStack(alignment: .leading, spacing: 6) {
            Text(shown.url.lastPathComponent)
            line([info.map { Int64($0.size).formatted(.byteCount(style: .file)) }, info.map { "\($0.width) × \($0.height)" }, info?.format])
            if online?.people?.isEmpty == false { Text("Cast from TVmaze") }
        }.font(.footnote).foregroundStyle(.secondary).padding(.horizontal, margin)
    }
}

/// The artwork behind a page. Comes in blurred and sharpens, goes up slower than the page, and grows when the page is pulled down.
/// The fade belongs to the page and not to the picture, so the text stays on black wherever the picture is.
struct Backdrop: View {
    let online: OnlineInfo?
    let still: URL?
    let height: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let moves = !reduceMotion
        ZStack {
            if let preview = online?.backgroundPreview { Picture(preview).blur(radius: 24, opaque: true) }
            Picture(online?.background, still, empty: .clear)
        }
        .overlay {
            LinearGradient(stops: [.init(color: .black.opacity(0.75), location: 0), .init(color: .black.opacity(0.45), location: 0.35),
                                   .init(color: .clear, location: 0.7)], startPoint: .leading, endPoint: .trailing)
        }
        .frame(height: height).clipped()
        .visualEffect { content, geo in
            let y = geo.frame(in: .scrollView(axis: .vertical)).minY
            return content
                .scaleEffect(moves && y > 0 ? 1 + y / geo.size.height : 1, anchor: .bottom)
                .offset(y: moves && y < 0 ? -y * 0.5 : 0)
        }
        .mask {
            VStack(spacing: 0) {
                Color.black
                LinearGradient(stops: Self.fade, startPoint: .top, endPoint: .bottom).frame(height: height * 0.7)
            }.padding(.top, -1000)   // room for the picture to grow into
        }
    }

    /// Slow at both ends: a straight fade shows where it starts and where it stops.
    private static let fade: [Gradient.Stop] = (0...12).map { step -> Gradient.Stop in
        let x = Double(step) / 12
        return .init(color: .black.opacity(1 - x * x * (3 - 2 * x)), location: x)
    }
}

/// "Resume 12:30", white as far as it has been watched.
struct PlayButton: View {
    let player: Player
    let video: Video
    @ObservedObject private var library = Library.shared

    var body: some View {
        let position = library.position(video)
        Button { player.open(video.url) } label: {
            HStack(spacing: 6) {
                Image(systemName: "play.fill").font(.footnote)
                Text(position > 0 ? "Resume" : "Play").bold()
                if position > 0 { Text(timecode(position)).monospacedDigit() }
            }
            .foregroundStyle(.black).lineLimit(1).frame(width: 220, height: 46)
            .background {
                Color(white: 0.7).overlay {
                    Color.white.scaleEffect(x: library.progress(video) ?? 1, anchor: .leading).animation(.smooth, value: video)
                }
            }
            .clipShape(.capsule)
        }.buttonStyle(CardStyle())
    }
}

/// The name as on the poster, or in letters if there is no picture of it.
struct Logo: View {
    let url: URL?
    let name: String
    var size = CGSize(width: 320, height: 110)
    @State private var image: UIImage?
    @State private var isMissing = false

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if let image {
                Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: size.width, maxHeight: size.height, alignment: .bottomLeading).transition(.blurReplace)
            } else if url == nil || isMissing {
                Text(name).font(.system(size: size.height * 0.4, weight: .bold)).lineLimit(2).minimumScaleFactor(0.6)
            } else {
                Color.clear.frame(width: size.width, height: size.height)   // keeps its place while it loads
            }
        }
        .animation(.smooth(duration: 0.3), value: image)
        .accessibilityElement().accessibilityLabel(name).accessibilityAddTraits(.isHeader)
        .task(id: url) {
            image = nil; isMissing = false
            guard let url else { return }
            image = await PictureStore.picture(url)
            isMissing = image == nil
        }
    }
}

private struct Rating: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.icon.font(.footnote).foregroundStyle(.yellow); configuration.title.fontWeight(.semibold) }
    }
}

import SwiftUI

/// Everything about one show or film, and its episodes.
struct TitlePage: View {
    let player: Player
    /// As it was when tapped; the library may know more by now.
    let opened: Title
    @ObservedObject private var library = Library.shared
    @State private var season: Int?
    @State private var choosing = false

    private var title: Title { library.titles.first { $0.id == opened.id } ?? opened }
    private var online: OnlineInfo? { library.online[title.id] }
    private var next: Video { library.upNext(title) ?? title.videos[0] }
    private var shownSeason: Int? { season ?? next.name.season }
    /// A film is listed only when there are several versions to choose from.
    private var hasList: Bool { title.isShow || title.videos.count > 1 }

    var body: some View {
        GeometryReader { geo in
            if geo.size.width > geo.size.height {
                ZStack {
                    backdrop.ignoresSafeArea()
                    LinearGradient(stops: shade, startPoint: .leading, endPoint: .trailing).ignoresSafeArea()
                    LinearGradient(colors: [.clear, .black.opacity(0.9)], startPoint: .init(x: 0.5, y: 0.3), endPoint: .bottom).ignoresSafeArea()
                    HStack(alignment: .top, spacing: 40) {
                        // Short text sits at the bottom, long text scrolls.
                        ScrollView { about.padding(.bottom, 24) }.defaultScrollAnchor(.bottom).scrollIndicators(.hidden)
                            .frame(maxWidth: hasList ? geo.size.width * 0.4 : 620)
                        if hasList { ScrollView { list.padding(.bottom, 24) }.scrollIndicators(.hidden) } else { Spacer(minLength: 0) }
                    }.padding(.horizontal, 32)
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        about.padding(.top, geo.size.height * 0.3)
                        if hasList { list }
                    }.padding(.horizontal, 32).padding(.bottom, 24)
                }
                .background(alignment: .top) {
                    backdrop.frame(height: geo.size.height * 0.55)
                        .overlay(LinearGradient(colors: [.clear, .black], startPoint: .init(x: 0.5, y: 0.2), endPoint: .bottom)).ignoresSafeArea()
                }
            }
        }
        .background(.black)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Change Poster and Info", systemImage: "photo") { choosing = true } }
        .sheet(isPresented: $choosing) { MatchPicker(title: title) }
        .modifier(Informed(title: title, file: next.url))
    }

    /// Dark behind the episodes, or behind the text if there are none.
    private var shade: [Gradient.Stop] {
        if hasList {
            return [.init(color: .clear, location: 0.2), .init(color: .black.opacity(0.9), location: 0.47), .init(color: .black, location: 0.62)]
        }
        return [.init(color: .black.opacity(0.6), location: 0), .init(color: .clear, location: 0.7)]
    }

    private var backdrop: some View { Picture(online?.background, library.still(title.videos[0].url)) }

    private var about: some View {
        let under = library.timeLeft(next)
        return VStack(alignment: .leading, spacing: 10) {
            Text(library.name(title)).font(.system(size: 44, weight: .bold)).lineLimit(3).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
            line([online?.year ?? title.year, title.isShow ? count(title.seasons.count, "season") : duration(title.videos[0]),
                  title.isShow ? count(title.videos.count, "episode") : nil, online?.rating.map { "★ \($0)" }])
            line([library.info[next.url.lastPathComponent]?.quality])
            line([online?.genres.prefix(3).joined(separator: ", ")])
            if let story = online?.story { Text(story).font(.callout).foregroundStyle(.white.opacity(0.85)).lineLimit(6) }
            if let cast = online?.cast, !cast.isEmpty { line(["With " + cast.prefix(4).joined(separator: ", ")]).font(.footnote) }
            Button { player.open(next.url) } label: {
                Label((library.position(next) > 0 ? "Resume" : "Play") + (title.isShow ? " Episode \(next.name.episode ?? 1)" : ""), systemImage: "play.fill")
                    .font(.headline).foregroundStyle(.black).padding(.horizontal, 24).frame(height: 50).background(.white, in: .capsule)
            }.buttonStyle(CardStyle()).padding(.top, 10)
            line([title.seasons.count > 1 ? next.name.season.map { "Season \($0)" } : nil, under]).font(.footnote)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// What is known of these, with dots between.
    @ViewBuilder private func line(_ parts: [String?]) -> some View {
        let text = parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        if !text.isEmpty { Text(text).foregroundStyle(.white.opacity(0.75)) }
    }

    private func count(_ number: Int, _ noun: String) -> String { "\(number) \(noun)\(number == 1 ? "" : "s")" }

    private func duration(_ video: Video) -> String? { library.info[video.url.lastPathComponent].map { Library.length($0.duration) } }

    private var list: some View {
        VStack(alignment: .leading, spacing: 8) {
            if title.seasons.count > 1 {
                let picker = Picker("Season", selection: Binding(get: { shownSeason }, set: { season = $0 })) {
                    ForEach(title.seasons, id: \.self) { Text("Season \($0)").tag(Int?.some($0)) }
                }
                if title.seasons.count <= 4 { picker.pickerStyle(.segmented).fixedSize() } else { picker.pickerStyle(.menu).tint(.white) }
            }
            LazyVStack(spacing: 0) {
                ForEach(title.isShow ? title.videos.filter { $0.name.season == shownSeason } : title.videos) { video in
                    row(video)
                    Divider()
                }
            }
        }
    }

    private func row(_ video: Video) -> some View {
        let episode = library.episode(video, of: title)
        let number = video.name.episode ?? 1
        let name = title.isShow ? episode?.name.map { "\(number). \($0)" } ?? "Episode \(number)" : video.url.lastPathComponent
        let isWatched = library.isWatched(video)
        return Button { player.open(video.url) } label: {
            HStack(spacing: 16) {
                Picture(library.still(video.url)).frame(width: 176, height: 99)
                    .overlay(alignment: .bottom) { if let progress = library.progress(video) { ProgressLine(value: progress) } }
                    .clipShape(.rect(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 4) {
                    Text(name).font(.headline).lineLimit(2)
                    line([duration(video), library.timeLeft(video), title.isShow ? nil : library.info[video.url.lastPathComponent]?.quality]).font(.footnote)
                    if let story = episode?.story { Text(story).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                }
                Spacer(minLength: 0)
                if isWatched { WatchedMark() }
            }.multilineTextAlignment(.leading).padding(.vertical, 10).contentShape(Rectangle())
        }
        .buttonStyle(CardStyle())
        .contextMenu {
            Button(isWatched ? "Mark as Unwatched" : "Mark as Watched", systemImage: isWatched ? "circle" : "checkmark.circle") {
                library.setWatched(!isWatched, video)
            }
        }
        .task(id: library.isWatching) { if !library.isWatching { await library.load(video.url) } }
    }
}

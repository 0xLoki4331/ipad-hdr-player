import SwiftUI
import UniformTypeIdentifiers

/// The library, in four tabs. Home has one title large at the top, then what else you were watching, the shows and the films.
struct LibraryView: View {
    @ObservedObject var player: Player
    @ObservedObject private var library = Library.shared
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("librarySort") private var sort = LibrarySort.name
    @State private var place = Place.home
    @State private var query = ""
    @State private var importing = false
    @State private var askingURL = false
    @State private var showsLaptop = false
    @State private var urlText = ""
    @State private var isPastBanner = false

    var body: some View {
        TabView(selection: $place) {
            Tab("Home", systemImage: "play", value: Place.home) { Pages(player: player) { home } }
            ForEach([Place.shows, .films], id: \.self) { shelf in
                Tab(shelf.rawValue, systemImage: shelf == .shows ? "tv" : "film", value: shelf) {
                    let found = titles(on: shelf)
                    Pages(player: player) { page(shelf.rawValue, isEmpty: found.isEmpty) { PosterGrid(titles: found) } }
                }
            }
            Tab("Search", systemImage: "magnifyingglass", value: Place.search) {
                let found = library.titles.filter {
                    query.isEmpty || $0.name.localizedStandardContains(query) || library.name($0).localizedStandardContains(query)
                }
                Pages(player: player) {
                    ScrollView { PosterGrid(titles: found) }
                        .overlay { if found.isEmpty && !query.isEmpty { ContentUnavailableView.search(text: query) } }
                        .background(.black)
                        .navigationTitle("Search")
                        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Shows and movies")
                }
            }
        }
        // iPadOS puts the glass bar at the bottom only in a narrow window, so the bar is told it is in one. The pages are not.
        .environment(\.horizontalSizeClass, .compact)
        .tint(accent)
        // .item rather than .movie: iPadOS greys out containers it does not recognise.
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item]) { result in
            if case .success(let url) = result { player.open(url) }
        }
        .sheet(isPresented: $showsLaptop) { LaptopSheet() }
        .alert("Open URL", isPresented: $askingURL) {
            TextField("http://192.168.1.10:8000/movie.mkv", text: $urlText)
                .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Play") {
                if let url = URL(string: urlText.trimmingCharacters(in: .whitespaces)),
                   ["http", "https"].contains(url.scheme?.lowercased()) { player.open(url) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .fullScreenCover(isPresented: Binding(get: { player.url != nil }, set: { if !$0 { player.close() } })) {
            PlayerScreen(player: player, engine: player.engine)
        }
        .onChange(of: player.url) {
            library.isWatching = player.url != nil
            if player.url == nil { library.refresh() }   // what was watched has changed
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            player.scenePhaseChanged(phase)
            if phase == .active {
                library.refresh()
                if player.url == nil { Task { await Laptop.shared.look() } }
            }
        }
        .onAppear {
            #if DEBUG
            // The glass pictures: films copied into the app's folder, so one is an episode with a next one.
            if let folder = UserDefaults.standard.string(forKey: "demoFolder"), let name = UserDefaults.standard.string(forKey: "demoFilm") {
                for file in (try? FileManager.default.contentsOfDirectory(at: URL(filePath: folder), includingPropertiesForKeys: nil)) ?? [] {
                    try? FileManager.default.copyItem(at: file, to: .documentsDirectory.appending(path: file.lastPathComponent))
                }
                library.refresh()
                if let film = Player.libraryFiles().first(where: { $0.lastPathComponent == name }) { player.open(film) }
            }
            #endif
            // Used by Tests/UITests.swift; a simulator app can read the Mac's files.
            if let path = UserDefaults.standard.string(forKey: "autoplay") {
                player.open(URL(filePath: path))
            }
        }
    }

    private func page(_ name: String, isEmpty: Bool, @ViewBuilder _ content: () -> some View) -> some View {
        ScrollView(content: content)
            .overlay {
                if isEmpty {
                    ContentUnavailableView("No videos yet", systemImage: "film.stack", description: Text(
                        "Copy videos into On My iPad › HDR Player in the Files app, or play them from your laptop with the laptop button."))
                }
            }
            .background(.black)
            .navigationTitle(name)
            .refreshable { library.refresh(); await Laptop.shared.look() }
            .toolbar {
                Menu("Sort", systemImage: "line.3.horizontal.decrease") {
                    Picker("Sort", selection: $sort) { ForEach(LibrarySort.allCases, id: \.self) { Text($0.rawValue) } }
                }
                Button("Laptop", systemImage: "laptopcomputer") { showsLaptop = true }
                Button("Open URL", systemImage: "link") { askingURL = true }
                Button("Open File", systemImage: "folder") { importing = true }
            }
    }

    private var home: some View {
        let featured = library.featured
        return GeometryReader { geo in
            page("Home", isEmpty: featured == nil) {
                VStack(spacing: 0) {
                    if let featured {
                        Banner(player: player, title: featured.title, video: featured.video, height: (geo.size.height + geo.safeAreaInsets.top) * 0.62)
                    }
                    shelves
                }
            }
            .scrollEdgeEffectHidden(featured != nil && !isPastBanner, for: .top)   // no dark strip across the artwork
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > 200 } action: { _, isPast in
                withAnimation(.easeInOut(duration: 0.2)) { isPastBanner = isPast }
            }
            .ignoresSafeArea(edges: featured == nil ? [] : .top)   // the artwork goes up to the edge, behind the buttons
        }
        .background(.black)
        .navigationBarTitleDisplayMode(featured == nil ? .automatic : .inline)
        .toolbar(removing: featured == nil ? nil : .title)
    }

    private var shelves: some View {
        LazyVStack(alignment: .leading, spacing: 30) {
            let started = library.continueWatching.dropFirst()   // that one is the banner
            if !started.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Continue Watching").font(.title3.bold()).accessibilityAddTraits(.isHeader).padding(.horizontal, 32)
                    row { ForEach(started) { ContinueCard(player: player, title: $0.title, video: $0.video) } }
                }
            }
            ForEach([Place.shows, .films], id: \.self) { shelf in
                let found = titles(on: shelf)
                if !found.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(shelf.rawValue).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                            Spacer()
                            Button { place = shelf } label: { Text("See All").font(.subheadline).frame(minHeight: 44).contentShape(Rectangle()) }
                                .buttonStyle(.plain).foregroundStyle(accent).accessibilityLabel("See all \(shelf.rawValue)")
                        }.padding(.horizontal, 32).padding(.vertical, -10)
                        row { ForEach(found) { PosterCard(title: $0).frame(width: 150) } }
                    }
                }
            }
        }
        .padding(.vertical, 12)
        .animation(.smooth, value: library.titles)
    }

    private func row(@ViewBuilder _ content: () -> some View) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 18, content: content).padding(.horizontal, 32)
        }.scrollIndicators(.hidden).scrollClipDisabled()
    }

    private func titles(on shelf: Place) -> [Title] {
        let titles = library.titles.filter { $0.isShow == (shelf == .shows) }
        return sort == .name ? titles : titles.sorted { $0.added > $1.added }
    }
}

enum LibrarySort: String, CaseIterable { case name = "Name", added = "Recently Added" }

private enum Place: String { case home = "Home", shows = "TV Shows", films = "Movies", search = "Search" }

/// What a tab shows, and the pages that open from it. A poster grows into its page and shrinks back.
private struct Pages<Content: View>: View {
    let player: Player
    @ViewBuilder let content: Content
    /// One for each tab, since a poster can be in several of them.
    @Namespace private var posters

    var body: some View {
        NavigationStack {
            content
                .navigationDestination(for: Title.self) { title in
                    TitlePage(player: player, opened: title).navigationTransition(.zoom(sourceID: title.id, in: posters))
                }
                .navigationDestination(for: Banner.Details.self) { TitlePage(player: player, opened: $0.title) }
        }
        .environment(\.posters, posters)
        .environment(\.horizontalSizeClass, .regular)
    }
}

private extension EnvironmentValues { @Entry var posters: Namespace.ID? = nil }

private struct PosterSource: ViewModifier {
    let title: Title
    @Environment(\.posters) private var posters

    func body(content: Content) -> some View {
        if let posters {
            content.matchedTransitionSource(id: title.id, in: posters) { $0.clipShape(RoundedRectangle(cornerRadius: 14)) }
        } else { content }
    }
}

/// One title across the top of Home, with its artwork fading into the page.
private struct Banner: View {
    /// Opens the page without a poster to grow from.
    struct Details: Hashable { let title: Title }
    let player: Player
    let title: Title
    let video: Video
    let height: Double
    @ObservedObject private var library = Library.shared

    var body: some View {
        let online = library.online[title.id]
        let isStarted = library.upNext(title) != nil
        VStack(alignment: .leading, spacing: 12) {
            Group {
                Text(isStarted ? "Continue Watching" : "Recently Added").font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.7))
                Logo(url: online?.logo, name: library.name(title))
                Text(line(online)).font(.callout).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
            }.shadow(color: .black.opacity(0.35), radius: 6)
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    PlayButton(player: player, video: video)
                    NavigationLink(value: Details(title: title)) {
                        Text("Details").fontWeight(.medium).frame(width: 96, height: 46).contentShape(Capsule())
                    }.buttonStyle(.plain).glassEffect(.regular.interactive(), in: .capsule)
                }
            }.padding(.top, 4)
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, minHeight: height, alignment: .bottomLeading)
        .background(alignment: .top) { Backdrop(online: online, still: library.still(video.url), height: height * 1.2) }
        .padding(.bottom, 16)
        .modifier(Informed(title: title, file: video.url))
    }

    private func line(_ online: OnlineInfo?) -> String {
        let place = title.isShow ? "S\(video.name.season ?? 1) E\(video.name.episode ?? 1)" : online?.year ?? title.year
        let what = title.isShow ? library.episode(video, of: title)?.name : online?.genres.prefix(3).joined(separator: ", ")
        return [place, what, library.timeLeft(video)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "   ")
    }
}

private struct PosterGrid: View {
    let titles: [Title]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140, maximum: 200), spacing: 18, alignment: .top)], spacing: 24) {
            ForEach(titles) { PosterCard(title: $0) }
        }.padding(.horizontal, 32).padding(.vertical, 12)
    }
}

/// Gives a little under the finger.
struct CardStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.95 : 1).animation(.bouncy(duration: 0.3), value: configuration.isPressed)
    }
}

/// The first of these pictures that can be had, filling its frame.
struct Picture: View {
    let urls: [URL]
    let empty: Color
    @State private var image: UIImage?

    init(_ urls: URL?..., empty: Color = Color(white: 0.11)) { self.urls = urls.compactMap { $0 }; self.empty = empty }

    var body: some View {
        empty
            .overlay {
                if let image { Image(uiImage: image).resizable().scaledToFill().transition(.opacity).allowsHitTesting(false) }
            }
            .clipped()
            .animation(.easeOut(duration: 0.25), value: image)
            .task(id: urls) {
                for url in urls {
                    if let found = await PictureStore.picture(url) { image = found; return }
                }
            }
            .accessibilityHidden(true)
    }
}

/// How far a film has been watched, along the bottom of its picture.
struct ProgressLine: View {
    let value: Double

    var body: some View {
        GeometryReader { geo in
            Capsule().fill(.white.opacity(0.35)).overlay(alignment: .leading) {
                Capsule().fill(.white).frame(width: max(geo.size.width * value, 4))
            }
        }
        .frame(height: 4).padding(.horizontal, 12).padding(.bottom, 11).padding(.top, 40)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom))
    }
}

/// On a picture that plays when tapped.
struct PlayMark: View {
    var body: some View {
        Image(systemName: "play.fill").font(.title3).foregroundStyle(.white).frame(width: 52, height: 52)
            .glassEffect(.clear, in: .circle).accessibilityHidden(true)
    }
}

struct WatchedMark: View {
    var body: some View {
        Image(systemName: "checkmark.circle.fill").symbolRenderingMode(.palette).foregroundStyle(.black, .white)
            .font(.title3).accessibilityLabel("Watched")
    }
}

/// The artwork of the show or film with its name on it, and below it where you were.
private struct ContinueCard: View {
    let player: Player
    let title: Title
    let video: Video
    @ObservedObject private var library = Library.shared

    var body: some View {
        let online = library.online[title.id]
        let place = title.isShow ? "S\(video.name.season ?? 1) E\(video.name.episode ?? 1)" : library.name(title)
        let left = library.position(video) > 0 ? library.timeLeft(video) ?? "Resume" : nil
        Button { player.open(video.url) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Picture(online?.background, library.still(video.url))
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay { LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .leading, endPoint: .init(x: 0.65, y: 0.5)) }
                    .overlay { LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .init(x: 0.5, y: 0.6), endPoint: .bottom) }
                    .overlay(alignment: .leading) {
                        Logo(url: online?.logo, name: library.name(title), size: CGSize(width: 140, height: 60)).frame(maxWidth: 190, alignment: .leading).padding(.leading, 18)
                    }
                    .overlay(alignment: .bottomLeading) { Image(systemName: "play.fill").font(.title3).padding(.leading, 18).padding(.bottom, 16) }
                    .overlay(alignment: .bottomLeading) {
                        if let progress = library.progress(video) {
                            Color.white.opacity(0.3).overlay { accent.scaleEffect(x: progress, anchor: .leading) }.frame(height: 4)
                        }
                    }
                    .clipShape(.rect(cornerRadius: 14))
                    .padding(.bottom, 7)
                Group {
                    Text(place).font(.headline)
                    Text(left ?? "Next Episode").font(.subheadline).foregroundStyle(left == nil ? AnyShapeStyle(accent) : AnyShapeStyle(.secondary))
                }.padding(.leading, 6)
            }.lineLimit(1).frame(width: 320, alignment: .leading)
        }
        .buttonStyle(CardStyle())
        .accessibilityLabel("\(library.name(title)), \(title.isShow ? place + ", " : "")\(left ?? "Next Episode")")
        .contextMenu { Button("Mark as Watched", systemImage: "checkmark.circle") { library.setWatched(true, video) } }
        .modifier(Informed(title: title, file: video.url))
    }
}

struct PosterCard: View {
    let title: Title
    @ObservedObject private var library = Library.shared
    @State private var choosing = false

    var body: some View {
        let first = title.videos[0]
        let isWatched = title.videos.allSatisfy { library.isWatched($0) }
        let detail = title.isShow ? "\(title.videos.count) episode\(title.videos.count == 1 ? "" : "s")" : library.online[title.id]?.year ?? title.year ?? " "
        NavigationLink(value: title) {
            VStack(alignment: .leading, spacing: 2) {
                Picture(library.online[title.id]?.poster, library.still(first.url))
                    .aspectRatio(2 / 3, contentMode: .fit)
                    .overlay(alignment: .topTrailing) { if isWatched { WatchedMark().padding(8) } }
                    .overlay(alignment: .bottomLeading) { if let info = library.info[first.url.lastPathComponent] { ResolutionTag(info: info).padding(8) } }
                    .clipShape(.rect(cornerRadius: 14))
                    .modifier(PosterSource(title: title))
                    .padding(.bottom, 7)
                Text(library.name(title)).font(.subheadline.weight(.semibold))
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }.lineLimit(1)
        }
        .buttonStyle(CardStyle())
        .contextMenu {
            Button(isWatched ? "Mark as Unwatched" : "Mark as Watched", systemImage: isWatched ? "circle" : "checkmark.circle") {
                title.videos.forEach { library.setWatched(!isWatched, $0) }
            }
            Button("Change Poster and Info…", systemImage: "photo") { choosing = true }
        }
        .sheet(isPresented: $choosing) { MatchPicker(title: title) }
        .modifier(Informed(title: title, file: first.url))
    }
}

/// Finds out about a title once it comes on screen.
struct Informed: ViewModifier {
    let title: Title
    let file: URL
    @ObservedObject private var library = Library.shared
    @ObservedObject private var laptop = Laptop.shared

    func body(content: Content) -> some View {
        content
            .task(id: title.id) { await library.lookUp(title) }
            .task(id: [library.isWatching, laptop.isThere]) { if !library.isWatching { await library.load(file) } }
    }
}

/// For when the wrong film was found, or none.
struct MatchPicker: View {
    let title: Title
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [Cinemeta.Result] = []
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            List(results) { result in
                Button { choose(result) } label: {
                    HStack(spacing: 14) {
                        Picture(result.poster).frame(width: 52, height: 78).clipShape(.rect(cornerRadius: 8))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(result.name).font(.headline)
                            if let year = result.year { Text(year).foregroundStyle(.secondary) }
                        }
                    }
                }.buttonStyle(.plain)
            }
            .overlay { if let problem { ContentUnavailableView(problem, systemImage: "magnifyingglass") } }
            .navigationTitle("Poster and Info").navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: title.isShow ? "Name of the show" : "Name of the movie")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { Button("No Poster") { choose(nil) } }
            }
        }
        .onAppear { query = title.name }
        .task(id: query) {
            guard !query.isEmpty else { return }
            try? await Task.sleep(for: .seconds(0.4))   // until the typing pauses
            if Task.isCancelled { return }
            do {
                results = try await Cinemeta.search(query, isShow: title.isShow)
                problem = results.isEmpty ? "Nothing found" : nil
            } catch {
                if !Task.isCancelled { results = []; problem = "No connection" }
            }
        }
    }

    private func choose(_ result: Cinemeta.Result?) {
        Task { if await Library.shared.choose(result, for: title) { dismiss() } else { results = []; problem = "No connection" } }
    }
}

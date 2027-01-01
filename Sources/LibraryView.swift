import SwiftUI
import UniformTypeIdentifiers

/// The first screen: what you were watching, then the shows and the films.
struct LibraryView: View {
    @ObservedObject var player: Player
    @ObservedObject private var library = Library.shared
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("librarySort") private var sort = LibrarySort.name
    @State private var query = ""
    @State private var importing = false
    @State private var askingURL = false
    @State private var urlText = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                if query.isEmpty { shelves } else {
                    PosterGrid(titles: library.titles.filter {
                        $0.name.localizedStandardContains(query) || library.name($0).localizedStandardContains(query)
                    })
                }
            }
            .overlay {
                if library.titles.isEmpty {
                    ContentUnavailableView("No videos yet", systemImage: "film.stack", description: Text(
                        "Copy videos into On My iPad › HDR Player in the Files app, or tap Open File."))
                }
            }
            .background(.black)
            .navigationTitle("Library")
            .navigationDestination(for: Title.self) { TitlePage(player: player, opened: $0) }
            .navigationDestination(for: Shelf.self) { shelf in
                ScrollView { PosterGrid(titles: titles(on: shelf)) }.background(.black).navigationTitle(shelf.rawValue)
            }
            .refreshable { library.refresh() }
            .searchable(text: $query, prompt: "Shows and movies").searchToolbarBehavior(.minimize)
            .toolbar {
                Menu("Sort", systemImage: "line.3.horizontal.decrease") {
                    Picker("Sort", selection: $sort) { ForEach(LibrarySort.allCases, id: \.self) { Text($0.rawValue) } }
                }
                Button("Open URL", systemImage: "link") { askingURL = true }
                Button("Open File", systemImage: "folder") { importing = true }
            }
        }
        .tint(accent)
        // .item rather than .movie: iPadOS greys out containers it does not recognise.
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item]) { result in
            if case .success(let url) = result { player.open(url) }
        }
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
            if phase == .active { library.refresh() }
        }
        .onAppear {
            // Used by Tests/UITests.swift; a simulator app can read the Mac's files.
            if let path = UserDefaults.standard.string(forKey: "autoplay") {
                player.open(URL(filePath: path))
            }
        }
    }

    private var shelves: some View {
        LazyVStack(alignment: .leading, spacing: 30) {
            let started = library.continueWatching
            if !started.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Continue Watching").font(.title3.bold()).accessibilityAddTraits(.isHeader).padding(.horizontal, 32)
                    row { ForEach(started) { ContinueCard(player: player, title: $0.title, video: $0.video) } }
                }
            }
            ForEach(Shelf.allCases, id: \.self) { shelf in
                let found = titles(on: shelf)
                if !found.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        NavigationLink(value: shelf) {
                            HStack(spacing: 6) {
                                Text(shelf.rawValue).font(.title3.bold())
                                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.secondary)
                            }.frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(.isHeader).padding(.horizontal, 32).padding(.vertical, -10)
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

    private func titles(on shelf: Shelf) -> [Title] {
        let titles = library.titles.filter { $0.isShow == (shelf == .shows) }
        return sort == .name ? titles : titles.sorted { $0.added > $1.added }
    }
}

enum LibrarySort: String, CaseIterable { case name = "Name", added = "Recently Added" }

private enum Shelf: String, CaseIterable { case shows = "TV Shows", films = "Movies" }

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
    @State private var image: UIImage?

    init(_ urls: URL?...) { self.urls = urls.compactMap { $0 } }

    var body: some View {
        Color(white: 0.11)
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

struct WatchedMark: View {
    var body: some View {
        Image(systemName: "checkmark.circle.fill").symbolRenderingMode(.palette).foregroundStyle(.black, .white)
            .font(.title3).accessibilityLabel("Watched")
    }
}

private struct ContinueCard: View {
    let player: Player
    let title: Title
    let video: Video
    @ObservedObject private var library = Library.shared

    var body: some View {
        let online = library.online[title.id]
        let detail = [title.isShow ? video.name.detail : nil, library.position(video) > 0 ? library.timeLeft(video) : "Next episode"]
        Button { player.open(video.url) } label: {
            VStack(alignment: .leading, spacing: 2) {
                // An episode shows itself; a film has a better picture online.
                Picture(title.isShow ? nil : online?.background, library.still(video.url), online?.background)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay(alignment: .bottom) { if let progress = library.progress(video) { ProgressLine(value: progress) } }
                    .clipShape(.rect(cornerRadius: 14))
                    .padding(.bottom, 7)
                Text(library.name(title)).font(.subheadline.weight(.semibold))
                Text(detail.compactMap { $0 }.joined(separator: " · ")).font(.footnote).foregroundStyle(.secondary)
            }.lineLimit(1).frame(width: 320, alignment: .leading)
        }
        .buttonStyle(CardStyle())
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
        let detail = title.isShow ? "\(title.videos.count) episode\(title.videos.count == 1 ? "" : "s")"
            : library.info[first.url.lastPathComponent]?.quality ?? title.year ?? " "
        NavigationLink(value: title) {
            VStack(alignment: .leading, spacing: 2) {
                Picture(library.online[title.id]?.poster, library.still(first.url))
                    .aspectRatio(2 / 3, contentMode: .fit)
                    .overlay(alignment: .topTrailing) { if isWatched { WatchedMark().padding(8) } }
                    .clipShape(.rect(cornerRadius: 14))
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

    func body(content: Content) -> some View {
        content
            .task(id: title.id) { await library.lookUp(title) }
            .task(id: library.isWatching) { if !library.isWatching { await library.load(file) } }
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

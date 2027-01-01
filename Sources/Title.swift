import Foundation

/// What a file name says about the film.
struct VideoName: Hashable {
    var title: String
    var season: Int?
    var episode: Int?
    var year: String?

    var detail: String? {
        if let season, let episode { return "Season \(season) · Episode \(episode)" }
        return year
    }

    /// Whether the other is a later episode. Two versions of the same one are not.
    func isBefore(_ other: VideoName) -> Bool { (season ?? 0, episode ?? 0) < (other.season ?? 0, other.episode ?? 0) }
}

/// Turns a release file name into something readable:
/// "Some.Show.S01E02.2160p.WEB-DL.mkv" becomes "Some Show", "Season 1 · Episode 2".
/// ponytail: covers the usual naming patterns; anything else keeps its file name, minus the dots.
func displayTitle(_ fileName: String) -> VideoName {
    var name = (fileName as NSString).deletingPathExtension
    for (pattern, replacement) in [(#"^(www\.\S+|\[[^\]]*\])[\s-]*"#, ""), (#"[._\s]+"#, " ")] {
        name = name.replacingOccurrences(of: pattern, with: replacement, options: [.regularExpression, .caseInsensitive])
    }
    func groups(_ pattern: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)) else { return nil }
        return (1..<match.numberOfRanges).map { Range(match.range(at: $0), in: name).map { String(name[$0]) } ?? "" }
    }
    func tidy(_ text: String) -> String { text.trimmingCharacters(in: CharacterSet(charactersIn: " -([")) }

    if let found = groups(#"^(.+?)[ -]+S(\d{1,2}) ?E(\d{1,3})\b"#), let season = Int(found[1]), let episode = Int(found[2]) {
        return VideoName(title: tidy(found[0]), season: season, episode: episode)
    }
    if let found = groups(#"^(.+?)[ (\[]+(?:2160p|1080p|720p|480p|BluRay)\b"#) { name = found[0] }
    // Greedy, so a film named after a year keeps it: "2012 2009" is the film 2012 from 2009.
    if let found = groups(#"^(.+)[ (\[]+((?:19|20)\d{2})\b"#) { return VideoName(title: tidy(found[0]), year: found[1]) }
    let title = tidy(name)
    return VideoName(title: title.isEmpty ? fileName : title)
}

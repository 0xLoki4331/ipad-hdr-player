import Foundation

/// What of an episode can be passed over: the recap, the intro and the closing credits.
struct Marks: Equatable {
    struct Part: Equatable { var name: String, start: Double, end: Double }
    /// "Recap" and "Intro".
    var skips: [Part] = []
    var credits: Double?

    /// The file's own chapters come first. What the internet knows was timed on a copy that may have been cut differently.
    init(chapters: [Part] = [], online: [Part] = [], duration: Double = 0) {
        func isNamed(_ part: Part, _ pattern: String) -> Bool {
            part.name.trimmingCharacters(in: .whitespaces).range(of: "^(\(pattern))$", options: [.regularExpression, .caseInsensitive]) != nil
        }
        for part in chapters where part.start < duration / 2 && (5...300).contains(part.end - part.start) {
            if isNamed(part, "recap|previously.*") { skips.append(Part(name: "Recap", start: part.start, end: part.end)) }
            if isNamed(part, "intro|introduction|op|opening( credits| titles)?|(main )?titles?|title sequence|theme( song)?") {
                skips.append(Part(name: "Intro", start: part.start, end: part.end))
            }
        }
        // Only the last chapter: a scene may follow the credits.
        if let last = chapters.last, last.start > duration * 0.75, isNamed(last, "((end|closing) )?(credits?|titles?)|outro|ending|ed") {
            credits = last.start
        }
        let sound = online.filter { $0.start >= 0 && $0.start < $0.end && $0.end <= duration + 5 }
        if skips.isEmpty { skips = sound.filter { $0.name != "Credits" && $0.start < duration / 2 && $0.end - $0.start <= 300 } }
        // These start the next episode, so they have to end where this file does.
        if credits == nil, let part = sound.first(where: { $0.name == "Credits" }), part.start > duration * 0.75, duration - part.end < 10 {
            credits = part.start
        }
    }

    /// The one under way. A recap can run into the intro, so the one that ends last.
    func skip(at time: Double) -> Part? {
        skips.filter { $0.start <= time && time < $0.end - 1 }.max { $0.end < $1.end }
    }

    /// From when the next episode is offered.
    func nextEpisode(duration: Double) -> Double { credits ?? max(duration - 30, duration * 0.9) }
}

// swiftc Sources/Marks.swift Sources/Title.swift Tests/Marks/main.swift && ./main
func check(_ isRight: Bool, line: Int = #line) { if !isRight { fatalError("line \(line)") } }
typealias Part = Marks.Part

let hour = 3600.0
var marks = Marks(chapters: [Part(name: "Part 01", start: 0, end: 3400), Part(name: "Credits", start: 3400, end: hour)], duration: hour)
check(marks.credits == 3400 && marks.skips.isEmpty)
marks = Marks(chapters: [Part(name: "Opening Credits", start: 60, end: 120), Part(name: "Chapter 02", start: 120, end: hour)], duration: hour)
check(marks.credits == nil && marks.skip(at: 60)?.end == 120 && marks.skip(at: 59) == nil && marks.skip(at: 120) == nil)
check(marks.nextEpisode(duration: hour) == hour - 30)
// A scene after the credits, and a whole act called "Opening".
marks = Marks(chapters: [Part(name: "Opening", start: 0, end: 900), Part(name: "Credits", start: 3300, end: 3500), Part(name: "Scene", start: 3500, end: hour)], duration: hour)
check(marks == Marks())
// A recap that runs into the intro, as IntroDB has them.
let online = [Part(name: "Recap", start: 0, end: 58), Part(name: "Intro", start: 0, end: 37), Part(name: "Credits", start: 3450, end: 3598)]
marks = Marks(online: online, duration: hour)
check(marks.skip(at: 10) == online[0] && marks.credits == 3450)
// The same on a longer cut: the credits are somewhere else in it.
check(Marks(online: online, duration: 4000).credits == nil && Marks(online: online, duration: 4000).early == 3450)
// A file that marks only the last part of the credits: offered early, started by itself only at the mark.
let late = [Part(name: "Part 01", start: 0, end: 3450), Part(name: "End Credits", start: 3450, end: hour)]
marks = Marks(chapters: late, duration: hour)
check(marks.early == nil && marks.nextEpisode(duration: hour) == 3450 && marks.isAlmostOver(at: 3378, duration: hour) && !marks.isAlmostOver(at: 3300, duration: hour))
marks = Marks(chapters: late, usual: 222, duration: hour)
check(marks.credits == 3450 && marks.early == 3378 && marks.nextEpisode(duration: hour) == 3378)
check(Marks(chapters: late, online: [Part(name: "Credits", start: 3380, end: 3600)], duration: hour).early == 3380)
check(Marks(chapters: late, usual: 100, duration: hour).early == nil)
check(Marks(online: [Part(name: "Intro", start: 50, end: 40), Part(name: "Intro", start: 5000, end: 5060)], duration: hour).skips.isEmpty)
check(Marks(chapters: [Part(name: "Intro", start: 30, end: 90)], online: online, duration: hour).skips == [Part(name: "Intro", start: 30, end: 90)])

// Two versions of an episode are not each other's next one.
let names = ["A.Show.S01E01.1080p.mkv", "A.Show.S01E01.2160p.mkv", "A.Show.S01E03.mkv", "A.Show.S02E01.mkv"].map(displayTitle)
check(names.firstIndex { names[0].isBefore($0) } == 2 && names.firstIndex { names[2].isBefore($0) } == 3 && !names.contains { names[3].isBefore($0) })
print("ok")

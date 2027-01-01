import Foundation

let folder = URL(filePath: CommandLine.arguments[1]), restart = CommandLine.arguments[2]
let login = Login(host: "127.0.0.1", user: NSUserName(), password: "right")

func check(_ isTrue: Bool, _ what: String) {
    print(isTrue ? "ok  " : "FAIL", what)
    if !isTrue { exit(1) }
}
func error(_ work: () async throws -> Void) async -> Error? {
    do { try await work(); return nil } catch { return error }
}

// The names are made to trip up an address: "#", "%", a letter outside ASCII.
let name = "Söme Film #1 50% (2020).mkv"
let film = (0..<5_000_001).map { _ in UInt64.random(in: 0 ... .max) }.withUnsafeBytes { Data($0) }
let deep = folder.appending(path: "Some Show/Season 1")
try FileManager.default.createDirectory(at: deep, withIntermediateDirectories: true)
try film.write(to: folder.appending(path: name))
for number in 1...300 { try Data("x".utf8).write(to: deep.appending(path: "Some.Show.S01E\(number).mkv")) }
try Data("x".utf8).write(to: folder.appending(path: "notes.txt"))
try Data("x".utf8).write(to: folder.appending(path: ".hidden.mkv"))

let videos = try await Shares.videos(login)
check(videos.count == 301, "finds the film and 300 episodes, and nothing else: \(videos.count)")
let found = videos.first { $0.url.lastPathComponent == name }
check(found?.size == film.count, "knows the film by its name, and its size")
check(abs(found!.added.timeIntervalSinceNow) < 600, "knows when it was added: \(found!.added)")
let saved = try JSONDecoder().decode([SharedFile].self, from: JSONEncoder().encode(videos))
check(saved == videos, "the saved list is the same")

let source = try await SharedSource(saved.first { $0.url.lastPathComponent == name }!.url, login)
check(source.byteSize == Int64(film.count), "opens the film")
func isRight(_ offset: Int, _ length: Int) async throws -> Bool {
    try await source.read(at: Int64(offset), length: length) == film[offset..<min(offset + length, film.count)]
}
for offset in stride(from: 0, to: film.count, by: 262_144) {
    guard try await isRight(offset, 262_144) else { check(false, "reads the film at \(offset)"); break }
}
check(true, "reads the whole film, \(Int(await source.speed)) MB/s")
let places = (0..<60).map { _ in Int.random(in: 0..<film.count) }
let together = try await withThrowingTaskGroup(of: Bool.self) { group in
    for place in places { group.addTask { try await isRight(place, 2_000_000) } }
    return try await group.reduce(true) { $0 && $1 }
}
check(together, "reads from many places at once")
check(try await source.read(at: source.byteSize, length: 10).isEmpty, "reads nothing past the end")

let shell = Process()
shell.executableURL = URL(filePath: "/bin/sh")
shell.arguments = ["-c", restart]
try shell.run()
shell.waitUntilExit()
check(try await isRight(20_000_000, 262_144), "goes on after the connection was lost")
source.close()
try await Task.sleep(for: .seconds(0.5))
check(await error { _ = try await source.read(at: 0, length: 10) } != nil, "reads nothing once closed")

let wrong = await error { _ = try await Shares.videos(Login(host: login.host, user: login.user, password: "wrong")) }
if case ShareError.refused? = wrong { check(true, "says so when the password is wrong") } else { check(false, "wrong password: \(String(describing: wrong))") }
let gone = await error { _ = try await SharedSource(Shares.address(login.host, ["films", "none.mkv"])!, login) }
if case ShareError.gone? = gone { check(true, "says so when a film is gone") } else { check(false, "missing film: \(String(describing: gone))") }
let start = Date.now
let nobody = await error { _ = try await Shares.videos(Login(host: "192.0.2.1", user: "a", password: "b")) }
if case ShareError.unreachable? = nobody { check(Date.now.timeIntervalSince(start) < 20, "gives up in time when nobody answers") } else { check(false, "no laptop: \(String(describing: nobody))") }

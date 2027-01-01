// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

@testable import Core
import Foundation

// Moves everything to and from another Yield on the same computer, with the iPhone app's own code: that one is started with YIELD_NEARBY and the
// same two ports the other way round.   carry get|give <my port,the other's> <file>
// Or it syncs with that one: it's attached to it, says what's in a file (a message a line, "wait 2" in between), and writes down what it hears.
// carry sync <my port,the other's> <file for what it hears> <file with what it says> [seconds]
setvbuf(stdout, nil, _IOLBF, 0)
let words = CommandLine.arguments, ports = words.count > 3 ? words[2].split(separator: ",").compactMap { UInt16($0) } : []
guard ports.count == 2 else { print("carry get|give <my port,the other's> <file>"); exit(2) }
let file = URL(fileURLWithPath: words[3]), around = Nearby.Around.here(ports[0], ports[1]), me = Nearby.Who(name: "iPhone", system: "ios")
let talk = Guarded<Nearby.Talk?>(nil)
func said(_ e: Nearby.Event) {
    switch e {
    case .found(let all): print("found \(all.map { "\($0.who.name) (\($0.who.system))" })"); if let d = all.first { talk.value?.pick(d) }
    case .met(let who, let number, let about): print("met \(who.name) (\(who.system)), \(number): \(Pack.counts(about).map { "\($0.name) \($0.n)" })"); talk.value?.answer(true)
    case .allowed: print("allowed")
    case .part: break
    case .got(let d):
        guard let j = try? Json.parse(d), let o = Pack.open(j) else { print("that's no package"); exit(1) }
        let b = Pack.Brought(j), s = Pack.taken(Settings(), j["settings"])
        print("got \(d.count) bytes from \(o.who.name): \(o.what.map { "\($0.name) \($0.n)" }); read \(b.liked.count) liked, \(b.playlists.count) playlists, \(b.heard.count) plays; look \(s.look), bands \(s.sound.eqGains)")
        do { try d.write(to: file) } catch { print("\(error)"); exit(1) }
        exit(0)
    case .sent: print("sent"); exit(0)
    case .failed(let why): print("failed: \(why)"); exit(1)
    }
}
func syncs() {
    let wire = Guarded<Wire?>(nil), key = Seal.random(32), once = Guarded(false), say = (words.count > 4 ? try? String(contentsOfFile: words[4], encoding: .utf8) : nil) ?? ""
    FileManager.default.createFile(atPath: file.path, contents: nil)
    guard let out = try? FileHandle(forWritingTo: file) else { print("can't write \(file.path)"); exit(1) }
    func meet() {
        wire.value = Wire({ around }, [Wire.Peer(pair: key, at: "")]) { e in
            switch e {
            case .up(let name, let at):
                print("connected, at \(at)")
                if once.with({ let was = $0; $0 = true; return was }) { return }
                Thread.detachNewThread {
                    for line in say.split(separator: "\n") {
                        if line.hasPrefix("wait ") { Thread.sleep(forTimeInterval: Double(line.dropFirst(5)) ?? 1); continue }
                        guard let j = try? Json.parse(Data(line.utf8)) else { print("that's no message: \(line.prefix(80))"); continue }
                        print("said \(j.map.map(\.key)) \(j["do"].str ?? "")")
                        wire.value?.say(name, j)
                        Thread.sleep(forTimeInterval: 0.25)
                    }
                    print("said everything")
                }
            case .said(_, let j):
                out.write(j.data + Data("\n".utf8))
                let c = j["changes"]
                print("heard \(j.map.map(\.key)) \(c.isNull ? "" : "\(c["group"].str ?? "") \(c["list"].list.count), up to \(c["upto"].int ?? 0)")\(j["now"].isNull ? "" : j["now"]["song"]["Title"].str ?? "nothing")")
            case .down: print("gone")
            }
        }
    }
    let apart = Nearby.Around.here(ports[0] + 20, ports[1] + 20).attached("tool")
    talk.value = Nearby.send(apart, me, obj(["attach": 1]), obj(["attach": 1, "id": "tool", "name": "The tool", "system": "ios", "key": Seal.text(key)]).data) { e in
        switch e {
        case .found(let all): if let d = all.first { print("found \(d.who.name)"); talk.value?.pick(d) }
        case .met(let who, let number, _): print("met \(who.name), \(number)")
        case .sent: print("attached"); meet()
        case .failed(let why): print("failed: \(why)"); exit(1)
        default: break
        }
    }
    RunLoop.main.run(until: Date().addingTimeInterval(words.count > 5 ? Double(words[5]) ?? 30 : 30))
    try? out.close()
    exit(0)
}
switch words[1] {
case "sync": syncs()
case "get": talk.value = Nearby.receive(around, me, said)
case "give":
    guard let d = try? Data(contentsOf: file), let j = try? Json.parse(d) else { print("no package in \(file.path)"); exit(1) }
    talk.value = Nearby.send(around, me, Pack.about(j), d, said)
default: print("get or give"); exit(2)
}
RunLoop.main.run(until: Date().addingTimeInterval(90))
print("nothing happened in time")
exit(1)

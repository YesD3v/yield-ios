// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

@testable import Core
import Foundation

// Moves everything to and from another Yield on the same computer, with the iPhone app's own code: that one is started with YIELD_NEARBY and the
// same two ports the other way round.   carry get|give <my port,the other's> <file>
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
switch words[1] {
case "get": talk.value = Nearby.receive(around, me, said)
case "give":
    guard let d = try? Data(contentsOf: file), let j = try? Json.parse(d) else { print("no package in \(file.path)"); exit(1) }
    talk.value = Nearby.send(around, me, Pack.about(j), d, said)
default: print("get or give"); exit(2)
}
RunLoop.main.run(until: Date().addingTimeInterval(90))
print("nothing happened in time")
exit(1)

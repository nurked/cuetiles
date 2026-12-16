// Silent tests for CueTiles. Built from the app's own source files for the iPad simulator and run there as a plain
// program (no window, no app). CUETEST is set, so the sound engine renders offline: nothing reaches a speaker.
//
//   engine          the iPad sound graph, playing, recovery, interruption, a restart of the sound services
//   server <file>   a real playback surface (LinkServer); writes its port, code and a tile id to <file>
//   client <file>   a real control surface (LinkClient) against that server: pairing, commands, link loss, relink

import Foundation
import AVFoundation

setvbuf(stdout, nil, _IONBF, 0)
guard AudioOutputs.offline else { print("CUETEST is not set; refusing to run with a live sound engine"); exit(2) }

var failed = 0, passed = 0
/// Set by the link tests: after every check, no forbidden combination of app states may hold.
var invariants: (() -> [String])?
func check(_ ok: Bool, _ name: String, _ detail: @autoclosure () -> String = "") {
    if let f = invariants?(), !f.isEmpty { failed += 1; print("  FAIL  app state after \"\(name)\": \(f.joined(separator: "; "))") }
    if ok { passed += 1; print("  pass  \(name)") } else { failed += 1; print("  FAIL  \(name)  \(detail())") }
}
/// Let the main queue run, so timers, completion handlers and network callbacks happen.
func spin(_ sec: Double) { RunLoop.main.run(until: Date().addingTimeInterval(sec)) }
@discardableResult func wait(_ sec: Double, _ cond: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(sec)
    while Date() < end { if cond() { return true }; spin(0.05) }
    return cond()
}
func finish() -> Never {
    print("\n\(passed) passed, \(failed) failed")
    exit(failed == 0 ? 0 : 1)
}

/// A 3 second tone as a WAV file in the Sounds folder. Only ever rendered offline.
func makeTone(_ name: String) -> Tile {
    let url = Store.soundsDir.appendingPathComponent(name)
    try? FileManager.default.createDirectory(at: Store.soundsDir, withIntermediateDirectories: true)
    try? FileManager.default.removeItem(at: url)
    let fmt = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
    let n = AVAudioFrameCount(44100 * 3)
    let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: n)!
    buf.frameLength = n
    for ch in 0..<2 { let p = buf.floatChannelData![ch]; for i in 0..<Int(n) { p[i] = 0.5 * sinf(Float(i) * 0.0627) } }
    do {
        let f = try AVAudioFile(forWriting: url, settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 2,
                                                             AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false])
        try f.write(from: buf)
    } catch { print("could not write the test tone: \(error)") }
    return Tile(title: "Test tone", file: name, duration: 3)
}

// MARK: engine

/// Pull `frames` out of the offline engine; returns the loudest sample that came out.
func render(_ outs: AudioOutputs, frames: Int = 8192) -> Float {
    let e = outs.engineRef
    guard e.isInManualRenderingMode, let buf = AVAudioPCMBuffer(pcmFormat: e.manualRenderingFormat, frameCapacity: 4096) else { return -1 }
    var peak: Float = 0, left = frames
    while left > 0 {
        let n = AVAudioFrameCount(min(4096, left))
        guard let st = try? e.renderOffline(n, to: buf), st == .success else { return -1 }
        for ch in 0..<Int(buf.format.channelCount) { let p = buf.floatChannelData![ch]; for i in 0..<Int(buf.frameLength) { peak = max(peak, abs(p[i])) } }
        left -= Int(n)
    }
    return peak
}
func anyNodePlaying(_ outs: AudioOutputs) -> Bool { outs.buses.values.contains { $0.pool.contains { $0.isPlaying } } }
func allWired(_ outs: AudioOutputs) -> Bool { outs.buses.values.allSatisfy { b in b.pool.allSatisfy { b.isWired($0) } } }

func howlTests() {
    let n = HowlFinder.size, rate = 48000.0
    func frames(_ count: Int, _ gen: (Int) -> Float) -> [[Float]] {
        (0..<count).map { f in (0..<n).map { gen(f * n / 2 + $0) } }
    }
    func found(_ fs: [[Float]]) -> Double? {
        let h = HowlFinder(rate: rate)
        for f in fs { if let hz = f.withUnsafeBufferPointer({ h.feed($0.baseAddress!) }) { return hz } }
        return nil
    }
    var seed: UInt64 = 42
    func noise() -> Float { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Float(Int64(bitPattern: seed >> 11) % 2000001) / 1000000 - 1 }
    func sine(_ hz: Double, _ a: Float, _ i: Int) -> Float { a * Float(sin(2 * Double.pi * hz * Double(i) / rate)) }

    let pure = found(frames(8) { sine(1234, 0.3, $0) })
    check(pure.map { abs($0 - 1234) < 6 } ?? false, "howl: a steady loud note is found, at the right frequency", "\(pure ?? 0)")
    let low = found(frames(8) { sine(251, 0.05, $0) })
    check(low.map { abs($0 - 251) < 4 } ?? false, "howl: a low, moderate one is found too", "\(low ?? 0)")
    let inRoom = found(frames(8) { sine(3150, 0.3, $0) + 0.01 * noise() })
    check(inRoom.map { abs($0 - 3150) < 10 } ?? false, "howl: found over room noise", "\(inRoom ?? 0)")
    check(found(frames(3) { sine(1234, 0.3, $0) }) == nil, "howl: a note shorter than a moment is left alone")
    check(found(frames(12) { _ in 0.2 * noise() }) == nil, "howl: noise (applause, hiss) is not a howl")
    check(found(frames(12) { _ in 0 }) == nil, "howl: silence is not a howl")
    check(found(frames(12) { sine(1000, 0.0005, $0) }) == nil, "howl: a note too quiet to matter is left alone")
    // a voice: a low note with many overtones of similar strength
    check(found(frames(12) { i in (1...20).reduce(Float(0)) { $0 + sine(150 * Double($1), 0.05, i) } }) == nil, "howl: a voice-like sound with overtones is not a howl")
    // a note that slides (a siren, a slide whistle) never stays put
    check(found(frames(12) { i in a_slide(i, rate) }) == nil, "howl: a sliding note is not a howl")
    // music: three notes at once
    check(found(frames(12) { sine(440, 0.2, $0) + sine(554, 0.2, $0) + sine(659, 0.2, $0) }) == nil, "howl: a chord is not a howl")

    var nt = Notches()
    let s0 = nt.add(1000)
    check(nt.list == [Notches.Cut(hz: 1000, dB: -12)], "notch: the first cut is 12 dB")
    check(nt.add(1012) == s0 && nt.list.first?.dB == -18 && nt.list.count == 1, "notch: the same howl again deepens its notch instead of opening another")
    for _ in 0..<10 { nt.add(1000) }
    check(nt.list.first?.dB == -36, "notch: never deeper than 36 dB")
    for i in 1...8 { nt.add(1000 + Double(i) * 400) }
    check(nt.list.count == Notches.slots && !nt.list.contains { $0.hz == 1000 }, "notch: with all eight taken the oldest is reused")
    nt.clear()
    check(nt.list.isEmpty, "notch: Start over clears them")
}
func a_slide(_ i: Int, _ rate: Double) -> Float {
    let t = Double(i) / rate
    return 0.3 * Float(sin(2 * Double.pi * (800 * t + 600 * t * t)))     // 800 Hz rising 1200 Hz a second
}

func engineTests() {
    howlTests()
    print("engine: the iPad sound graph")
    let player = Player()
    let outs = player.outputsForTests
    var lib = Library(boards: [])
    player.apply(lib.sound)
    let tone = makeTone("cuetest-tone.wav")
    var loop = tone; loop.id = UUID(); loop.loop = true; loop.title = "Test loop"
    player.preload(Library(boards: [Board(name: "t", tiles: [loop])]))
    spin(0.5)

    check(outs.buses[Output.hallID] != nil && outs.buses[Output.previewID] != nil, "Hall and Preview exist before anything plays")
    check(outs.engineRef.isRunning, "the engine runs after launch")
    check(allWired(outs), "every sound slot on every output is connected")
    check(outs.starts == 1, "the engine was started once at launch", "starts=\(outs.starts)")
    _ = render(outs); _ = outs.buses.values.map { $0.meter.take() }

    // a tile in the hall
    let t0 = Date()
    player.tap(tone, xfOn: false, xfSec: 0)
    let tapTime = Date().timeIntervalSince(t0)
    check(player.voices[tone.id] != nil && player.lastError == nil, "a tapped tile starts", player.lastError ?? "")
    check(tapTime < 0.25, "a tap returns quickly", String(format: "%.3f s", tapTime))
    var peak = render(outs)
    var hall = outs.buses[Output.hallID]!.meter.take(), prev = outs.buses[Output.previewID]!.meter.take()
    check(peak > 0.05, "its sound comes out", "peak \(peak)")
    check(hall > 0.05 && prev < 0.0001, "it goes to Hall and not to Preview", "hall \(hall) preview \(prev)")
    player.stopAll()
    _ = render(outs)
    peak = render(outs)
    check(player.voices.isEmpty && peak < 0.0001, "Stop all silences it", "peak \(peak)")
    _ = outs.buses.values.map { $0.meter.take() }

    // a tile that plays to its end by itself (3 s of sound): the tile must go back to not playing
    player.tap(tone, xfOn: false, xfSec: 0)
    for _ in 0..<20 { _ = render(outs, frames: 8192); spin(0.02) }       // 3.7 s of sound pulled through
    check(wait(1.5, { player.voices[tone.id] == nil }), "a tile that reaches its end stops showing as playing (from memory)")
    var long = tone; long.id = UUID(); long.duration = 3; long.title = "From file"
    player.audition(long, offset: 0.01)                                   // the path that reads from the file
    for _ in 0..<20 { _ = render(outs, frames: 8192); spin(0.02) }
    check(wait(1.5, { player.previewing == nil }), "a sound played from its file also ends by itself")
    check(player.ends[.finished] == 2, "both ended as finished", "\(player.ends)")

    // the state machine, state by state
    func live(_ t: Tile) -> Voice? { player.voices[t.id] }
    func pull(_ sec: Double) { for _ in 0..<Int(sec * 44100 / 4096) + 1 { _ = render(outs, frames: 4096) }; spin(0.05) }
    var fx = tone; fx.id = UUID(); fx.kind = .fx; fx.again = .restart; fx.title = "Effect"
    var tr = tone; tr.id = UUID(); tr.title = "Track A"
    var tr2 = tone; tr2.id = UUID(); tr2.title = "Track B"
    var fadey = tone; fadey.id = UUID(); fadey.again = .fade; fadey.title = "Fades on second tap"
    player.preload(Library(boards: [Board(name: "s", tiles: [fx, tr, tr2, fadey])])); spin(0.5)

    player.tap(fx, xfOn: false, xfSec: 0)
    let first = live(fx)
    check(first?.state == .playing, "starting to playing: a started tile is playing")
    player.tap(fx, xfOn: false, xfSec: 0)
    check(first?.state == .ended(.replaced) && live(fx) != nil && live(fx) !== first, "playing to replaced: an effect tapped again starts over as a new voice")
    check(first?.move(to: .playing) == false && first?.state == .ended(.replaced), "ended is final: nothing brings an ended voice back")
    player.tap(tr, xfOn: false, xfSec: 0)
    check(live(fx)?.state == .playing, "an effect is not touched by a track starting")
    let a = live(tr)
    player.tap(tr2, xfOn: false, xfSec: 0)
    check(a?.state == .ended(.replaced) && live(tr2)?.state == .playing, "playing to replaced: a track replaces the track before it")
    let b = live(tr2)
    player.tap(tr, xfOn: true, xfSec: 0.5)
    check(b?.state == .fading && live(tr2) === b && live(tr)?.state == .playing, "playing to fading: with crossfade the old track fades while the new one plays")
    spin(0.8)
    check(b?.state == .ended(.faded) && live(tr2) == nil, "fading to faded: the faded track is gone when the fade is over")
    player.tap(tr, xfOn: false, xfSec: 0)
    check(live(tr) == nil && player.ends[.stopped, default: 0] >= 1, "playing to stopped: a second tap on a playing track stops it")
    player.tap(fadey, xfOn: false, xfSec: 0)
    let fv = live(fadey)
    player.tap(fadey, xfOn: false, xfSec: 0)
    check(fv?.state == .fading, "playing to fading: a tile set to fade on its second tap fades")
    player.tap(fadey, xfOn: false, xfSec: 0)
    check(fv?.state == .ended(.replaced) && live(fadey)?.state == .playing, "fading to replaced: tapped while fading, it starts again")
    player.fadeAll(0.3); spin(0.6)
    check(player.voices.isEmpty, "Fade out ends every voice")
    player.tap(tr, xfOn: false, xfSec: 0); player.tap(fx, xfOn: false, xfSec: 0)
    player.stopAll()
    check(player.voices.isEmpty && !anyNodePlaying(outs), "Stop all ends every voice and silences every slot")
    // a loop keeps playing past its length; it never finishes by itself
    player.tap(loop, xfOn: false, xfSec: 0)
    pull(7)
    check(live(loop)?.state == .playing && render(outs) > 0.05, "a loop is still playing, and sounding, after twice its length")
    player.stopAll()
    // the clock's backstop: the engine never reports the end (nothing pulls it), the tile still ends
    let clockBefore = player.clockEnds
    player.tap(tr, xfOn: false, xfSec: 0)
    spin(3.8)
    check(live(tr) == nil && player.clockEnds == clockBefore + 1, "a tile whose end the engine never reports is ended by the clock, not left at -0:00", "clockEnds \(player.clockEnds - clockBefore)")
    check(!anyNodePlaying(outs), "and its slot is silent")
    player.lastError = nil
    _ = render(outs); _ = render(outs); spin(0.1)          // let the meters see the silence before they are read again
    _ = outs.buses.values.map { $0.meter.take() }

    // a preview (used when the iPad is linked): the first slot of the Preview output was the one that had no connection
    player.preview(tone)
    check(player.previewing != nil && player.lastError == nil, "a preview starts", player.lastError ?? "")
    peak = render(outs)
    hall = outs.buses[Output.hallID]!.meter.take(); prev = outs.buses[Output.previewID]!.meter.take()
    check(peak > 0.05 && prev > 0.05 && hall < 0.0001, "the preview goes to Preview and not to Hall", "peak \(peak) hall \(hall) preview \(prev)")
    player.stopPreview()
    _ = render(outs)

    // an output added and removed while a loop plays (an old library may carry extra outputs)
    player.tap(loop, xfOn: false, xfSec: 0)
    check(player.voices[loop.id] != nil, "a looping tile starts")
    let extra = lib.addOutput()
    player.apply(lib.sound)
    check(outs.buses[extra] != nil && outs.engineRef.isRunning && allWired(outs), "adding an output leaves the engine running and everything connected")
    player.tap(tone, xfOn: false, xfSec: 0)
    check(player.voices[tone.id] != nil && render(outs) > 0.05, "a tile plays after an output was added", player.lastError ?? "")
    lib.removeOutput(extra)
    player.apply(lib.sound)
    check(outs.buses[extra] == nil && outs.engineRef.isRunning && allWired(outs), "removing an output leaves the engine running and everything connected")
    player.stopAll(); _ = render(outs)
    player.tap(tone, xfOn: false, xfSec: 0)
    check(player.voices[tone.id] != nil && render(outs) > 0.05, "a tile plays after an output was removed", player.lastError ?? "")
    player.stopAll(); _ = render(outs)
    player.lastError = nil

    // the output changes (a cable plugged in): twenty reports at once
    player.tap(loop, xfOn: false, xfSec: 0)
    _ = render(outs)
    let startsBefore = outs.starts, recBefore = player.recoveries
    outs.engineRef.stop()
    let t1 = Date()
    for _ in 0..<20 { NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: outs.engineRef) }
    let burst = Date().timeIntervalSince(t1)
    check(player.voices.isEmpty && !anyNodePlaying(outs), "an output change stops every voice, the looping one too")
    check(player.lastError != nil, "and says so on screen", "no message")
    check(burst < 0.2, "twenty change reports do not hold the screen up", String(format: "%.3f s", burst))
    spin(0.8)
    check(player.recoveries - recBefore == 1 && outs.starts - startsBefore == 1, "they lead to one recovery and one engine start",
          "recoveries \(player.recoveries - recBefore) starts \(outs.starts - startsBefore)")
    check(outs.engineRef.isRunning && allWired(outs), "the engine runs again afterwards")
    check(render(outs) < 0.0001, "nothing sounds by itself after recovery")
    // a route that keeps reporting changes
    let rec2 = player.recoveries
    for _ in 0..<12 { NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: outs.engineRef); spin(0.35) }
    check(player.recoveries - rec2 <= 3, "a route that keeps changing gets at most three recoveries in five seconds", "\(player.recoveries - rec2)")
    spin(5.2)
    player.lastError = nil
    player.tap(tone, xfOn: false, xfSec: 0)
    check(player.voices[tone.id] != nil && render(outs) > 0.05, "a tile plays after all that", player.lastError ?? "")
    player.stopAll(); _ = render(outs)

    // an interruption (a call)
    player.tap(loop, xfOn: false, xfSec: 0)
    _ = render(outs)
    NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: nil,
                                    userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue])
    check(player.voices.isEmpty && !anyNodePlaying(outs), "an interruption stops every voice, so no tile counts down in silence")
    outs.engineRef.stop()
    NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: nil,
                                    userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.ended.rawValue])
    spin(0.6)
    check(outs.engineRef.isRunning, "the engine comes back when the interruption ends")
    player.tap(loop, xfOn: false, xfSec: 0)
    check(player.voices[loop.id] != nil && render(outs) > 0.05, "the first tap after an interruption plays the tile", player.lastError ?? "")
    player.stopAll(); _ = render(outs)

    // the engine stopped behind our back and nobody told us
    outs.engineRef.stop()
    player.lastError = nil
    player.tap(tone, xfOn: false, xfSec: 0)
    check(player.voices[tone.id] != nil && render(outs) > 0.05, "a tap restarts an engine that had stopped", player.lastError ?? "")
    player.stopAll(); _ = render(outs)

    // the system restarts its sound services
    let old = outs.engineRef
    player.tap(loop, xfOn: false, xfSec: 0)
    NotificationCenter.default.post(name: AVAudioSession.mediaServicesWereResetNotification, object: nil)
    spin(0.3)
    check(outs.engineRef !== old && outs.engineRef.isRunning, "a restart of the sound services gives a new running engine")
    check(player.voices.isEmpty && outs.buses[Output.hallID] != nil && outs.buses[Output.previewID] != nil && allWired(outs), "with both outputs rebuilt and connected")
    player.lastError = nil
    player.tap(tone, xfOn: false, xfSec: 0)
    check(player.voices[tone.id] != nil && render(outs) > 0.05, "and tiles play on it", player.lastError ?? "")
    player.stopAll()

    // what the iPad offers
    check(!Player.hasMic, "the mic is not offered on an iPad")
    let store = Store()
    store.lib.boards = [Board(name: "t", tiles: [tone])]
    check(Actions(store: store, player: player).previewHere(tone) == .noPlace, "an iPad on its own does not offer a preview")
    let before = player.previewing == nil
    Actions(store: store, player: player).previewTile(id: tone.id)
    check(before && player.previewing == nil, "and a preview asked for anyway (Shift and a key) does not play")
    // a missing file says so, without a pop-up and without stopping the keys
    var gone = tone; gone.id = UUID(); gone.file = "not-there.wav"
    player.lastError = nil
    player.tap(gone, xfOn: false, xfSec: 0)
    check(player.voices[gone.id] == nil && player.lastError != nil, "a tile whose file is missing says so")
    check(Actions(store: store, player: player).keysLive || !Prefs.shared.keysOn, "and the keys keep working while the message shows")
}

// MARK: link

func serverMode(_ file: String) {
    let store = Store(), player = Player()
    var tone = makeTone("cuetest-tone.wav")
    var gone = tone; gone.id = UUID(); gone.title = "Missing"; gone.file = "not-there.wav"; gone.pos = 1
    // started again after a "quit": the same tiles as before, as a real library would have
    if let old = try? String(contentsOfFile: file, encoding: .utf8).split(separator: " ").map(String.init), old.count == 4,
       let a = UUID(uuidString: old[2]), let b = UUID(uuidString: old[3]) { tone.id = a; gone.id = b }
    store.lib.boards = [Board(name: "Test deck", tiles: [tone, gone])]
    store.fixCur()
    player.apply(store.lib.sound)
    LinkClient.shared.attach(store: store, player: player)
    if LinkClient.shared.link != nil { LinkClient.shared.forget() }
    LinkServer.shared.attach(store: store, player: player)
    LinkServer.shared.setWanted(true)
    if !AppMode.faults(store, player).isEmpty || AppMode.now(store) == .controlling { print("server: bad app state \(AppMode.faults(store, player))"); exit(1) }
    guard wait(8, { LinkServer.shared.status == .on }) else { print("server: did not start: \(LinkServer.shared.status)"); exit(1) }
    let s = LinkServer.shared
    try? "\(s.httpPort) \(s.code) \(tone.id.uuidString) \(gone.id.uuidString)".write(toFile: file, atomically: true, encoding: .utf8)
    print("server: on, port \(s.httpPort)")
    let die = file + ".die"
    while true {
        spin(0.1)
        _ = render(player.outputsForTests, frames: 4096)       // keep the offline engine's clock moving
        if FileManager.default.fileExists(atPath: die) { print("server: asked to stop"); exit(0) }
    }
}

func clientMode(_ file: String) {
    print("link: a control surface against a real playback surface")
    guard let info = try? String(contentsOfFile: file, encoding: .utf8) else { print("no server info"); exit(1) }
    let f = info.split(separator: " ").map(String.init)
    guard f.count == 4, let tile = UUID(uuidString: f[2]), let missing = UUID(uuidString: f[3]) else { print("bad server info"); exit(1) }
    let port = f[0], code = f[1]
    let store = Store(), player = Player()
    let c = LinkClient.shared
    c.attach(store: store, player: player)
    if c.link != nil { c.forget() }
    let own = makeTone("cuetest-own.wav")
    var ownLoop = own; ownLoop.loop = true
    store.lib.boards = [Board(name: "Own deck", tiles: [ownLoop])]
    store.fixCur()
    player.apply(store.lib.sound)
    let actions = Actions(store: store, player: player)
    invariants = { AppMode.faults(store, player) }
    check(AppMode.now(store) == .onItsOwn, "app state: on its own before linking", "\(AppMode.now(store))")

    // this device plays its own loop, then links
    actions.playTile(id: ownLoop.id)
    check(player.voices[ownLoop.id] != nil, "before linking, this device plays its own tile")
    c.beginPairing(.address("127.0.0.1:\(port)"))
    check(wait(8, { c.pair == .needCode }), "a new device is asked for the code", "\(c.pair)")
    c.enterCode(code == "000000" ? "111111" : "000000")
    check(wait(4, { c.pair == .wrongCode(1) }), "a wrong code is refused", "\(c.pair)")
    // guessing: after five wrong codes nobody gets a try for a while, not even with the right code
    let wrong = code == "000000" ? "111111" : "000000"
    for n in 2...5 { c.enterCode(wrong); wait(3, { c.pair == .wrongCode(n) || { if case .failed = c.pair { return true }; return false }() }) }
    spin(0.5)
    c.beginPairing(.address("127.0.0.1:\(port)"))
    check(wait(8, { c.pair == .needCode }), "after five wrong codes a device can still ask")
    c.enterCode(code)
    check(wait(4, { if case .failed(let why) = c.pair { return why.contains("Too many") }; return false }), "but even the right code is refused during the wait", "\(c.pair)")
    spin(2.5)
    c.beginPairing(.address("127.0.0.1:\(port)"))
    wait(8, { c.pair == .needCode })
    c.enterCode(code)
    check(wait(6, { c.pair == .linked && c.phase == .linked }), "after the wait the right code links", "\(c.pair) \(c.phase)")
    check(wait(6, { store.showingRemote && store.lib.boards.first?.name == "Test deck" }), "the playback surface's decks appear here")
    check(player.voices.isEmpty, "linking stops this device's own sound, which no button here could stop any more")
    check(AppMode.now(store) == .controlling, "app state: controlling", "\(AppMode.now(store))")

    // commands
    check(actions.hallVoices.isEmpty, "nothing plays in the hall yet")
    actions.playTile(id: tile)
    check(wait(4, { c.hall[tile] != nil }), "a tap plays the tile on the playback surface")
    check(c.problem == nil, "with no complaint", c.problem ?? "")
    actions.stopAll()
    check(wait(4, { c.hall.isEmpty }), "Stop all stops it there")
    actions.playTile(id: missing)
    check(wait(4, { c.problem != nil }), "a tile the playback surface cannot play is reported here", "no message")
    print("        message: \(c.problem ?? "")")
    spin(6)
    check(c.problem == nil, "the message clears by itself")
    actions.playTile(id: tile)
    check(wait(4, { c.hall[tile] != nil }), "the tile plays again")
    check(!c.micCan, "a playback surface without a mic does not offer the mic here")

    // the playback surface goes away
    FileManager.default.createFile(atPath: file + ".die", contents: nil)
    check(wait(10, { c.phase == .lost }), "the link is seen as lost within seconds", "\(c.phase)")
    let droppedBefore = c.dropped
    actions.playTile(id: tile)
    check(c.dropped == droppedBefore + 1 && c.problem != nil, "a tap while the link is down is counted and said on screen, not swallowed")
    print("        message: \(c.problem ?? "")")
    check(!c.canCommand, "the hall is shown as out of reach")
    check(AppMode.now(store) == .linkDown, "app state: link down", "\(AppMode.now(store))")
    check(c.hall[tile] != nil && c.hallStale, "what was playing stays on screen, marked as last known")
    check(store.showingRemote, "the decks stay on screen")
    c.retryNow()
    spin(1.5)
    check(c.phase != .linked && store.showingRemote && AppMode.now(store) != .controlling, "Try now with the surface still gone changes nothing and breaks nothing", "\(c.phase)")

    // it comes back (the script starts it again when it sees the .die file go)
    try? FileManager.default.removeItem(atPath: file + ".die")
    try? "restart".write(toFile: file + ".again", atomically: true, encoding: .utf8)
    spin(5); c.retryNow()                      // the surface is up again: Try now must link at once
    check(wait(3, { c.phase == .linked }), "Try now links again within three seconds, without the code", "\(c.phase)")
    check(wait(5, { !c.hallStale }), "the hall view is fresh again")
    check(AppMode.now(store) == .controlling, "app state: controlling again", "\(AppMode.now(store))")
    actions.playTile(id: tile)
    check(wait(4, { c.hall[tile] != nil && c.problem == nil }), "taps reach the hall again", c.problem ?? "")
    c.stopTile(tile)                           // what a tap on the tile's chip in the bottom bar does
    check(wait(3, { c.hall[tile] == nil }), "a tap on a hall chip stops that one sound in the hall")
    actions.playTile(id: tile)
    check(wait(4, { c.hall[tile] != nil }), "and it can be played again")
    actions.fadeOut()
    check(wait(6, { c.hall.isEmpty }), "Fade out reaches the hall")

    // play here instead
    c.useOnItsOwn()
    check(!store.showingRemote && store.lib.boards.first?.name == "Own deck", "Play on this device instead brings its own decks back")
    actions.playTile(id: ownLoop.id)
    check(player.voices[ownLoop.id] != nil, "and its own tiles play here again")
    check(AppMode.now(store) == .onItsOwn, "app state: on its own again", "\(AppMode.now(store))")
    player.stopAll()
    c.forget()
    FileManager.default.createFile(atPath: file + ".die", contents: nil)
}

let args = CommandLine.arguments
switch args.count > 1 ? args[1] : "" {
case "engine": engineTests(); finish()
case "server": serverMode(args[2])
case "client": clientMode(args[2]); finish()
default: print("usage: engine | server <file> | client <file>"); exit(2)
}

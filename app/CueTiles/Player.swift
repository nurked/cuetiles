import Foundation
import AVFoundation
import Observation
import UIKit

/// One sound that is playing right now: one player node in each bus it is sent to, started together.
///
/// A voice is a small state machine. Every change of state goes through Player.end(_:_:) or the few lines that
/// set .playing and .fading, so a tile can never be left showing as playing with nothing behind it.
///
///   starting ──play()──▶ playing ──fade asked──▶ fading ──ramp done──▶ ended(faded)
///      │                    │                       │
///      │ cannot start       │ reached its end       │ tapped again, replaced, stopped, output lost, interrupted
///      ▼                    ▼                       ▼
///   ended(failed)        ended(finished)         ended(…)
///
///   playing also goes straight to ended(stopped | replaced | outputLost | interrupted).
///   A looping voice never reaches ended(finished); it stays playing until one of the other ends.
///   ended is final: nothing moves a voice out of it, and a late signal for an ended voice is ignored.
final class Voice {
    /// Why a voice is over.
    enum End: String, CaseIterable {
        case finished       // played to its end
        case stopped        // Stop all, its chip, its tile (second tap set to stop), a command from a control surface
        case faded          // a fade-out ran to silence
        case replaced       // its tile was started again, or another track took over without a crossfade
        case outputLost     // every output it was on went away or was removed
        case interrupted    // a call, another app, a change of the sound output, a restart of the sound services
        case failed         // it never started
    }
    enum State: Equatable { case starting, playing, fading, ended(End) }
    private(set) var state: State = .starting
    var isEnded: Bool { if case .ended = state { return true }; return false }
    /// The only way a state changes. False when the move is not allowed (anything out of ended; back to starting).
    @discardableResult func move(to new: State) -> Bool {
        switch (state, new) {
        case (.ended, _), (_, .starting): return false
        case (.starting, .fading): return false                  // nothing to fade yet
        case (.fading, .playing): return false                   // a fade is not taken back; a new tap makes a new voice
        default: state = new; return true
        }
    }
    /// Counts up each time the voice's audio is scheduled again; a signal from an older schedule is ignored.
    var generation = 0
    /// How many seconds of audio were handed to the engine, and when by the clock they must be over.
    var scheduled = 0.0
    var fromMemory = false
    struct Out {
        let bus: Bus
        let node: AVAudioPlayerNode
        var file: AVAudioFile?        // each node reads its own file handle
    }
    let tileID: UUID
    let title: String
    let color: Int
    let kind: TileKind
    let source: Source
    var outs: [Out] = []
    let duration: Double
    let loop: Bool
    var segStart: AVAudioFramePosition = 0   // trimmed region inside the file
    var segCount: AVAudioFrameCount = 0      // 0 = play to the end of the file
    var started = Date()
    var base: Float = 1          // the tile's own volume
    var from: Float = 1, to: Float = 1
    var rampStart = Date(), rampDur = 0.0
    /// Fading out. Kept as a name the views use; on a control surface it mirrors what the playback surface says.
    var stopping: Bool {
        get { state == .fading }
        set { if newValue { if state == .starting { state = .playing }; move(to: .fading) } else if state == .fading { state = .playing } }
    }
    var advanceLead = 0.0        // play-through decks: start the next tile this many seconds before the end (0 = off)
    var advanced = false

    init(tile t: Tile, source: Source) {
        tileID = t.id; title = t.title; color = t.color; kind = t.kind; self.source = source
        duration = max(0.1, t.length); loop = t.loop
        base = Float(t.volume)
    }
    var elapsed: Double {
        let e = Date().timeIntervalSince(started)
        return loop ? e.truncatingRemainder(dividingBy: duration) : min(e, duration)
    }
    var remaining: Double { max(0, duration - elapsed) }
    /// Kept for views that only need one node; the first bus's node.
    var node: AVAudioPlayerNode? { outs.first?.node }
}

@Observable final class Player {
    private(set) var voices: [UUID: Voice] = [:]
    /// What is previewing, separate from what plays in the hall. One at a time.
    private(set) var previewing: Voice?
    /// A problem worth a line on the playing screen. Never a pop-up: it goes away by itself after a few seconds.
    var lastError: String? { didSet { errorAt = Date() } }
    @ObservationIgnored private var errorAt = Date()
    /// How often recovery ran; read by the log and by tests.
    @ObservationIgnored private(set) var recoveries = 0
    @ObservationIgnored private var recoverPending = false
    @ObservationIgnored private var recoverTimes: [Date] = []
    /// Mic pass-through. Always off at launch, never saved as on.
    private(set) var micOn = false
    /// A plain message about the mic (permission refused, no mic), shown next to the mic switch.
    var micProblem: String?
    /// Peak meters, 0...1, refreshed about 15 times a second.
    private(set) var inputLevel: Float = 0
    private(set) var outputLevels: [UUID: Float] = [:]
    private(set) var outputStates: [UUID: OutputState] = [:]
    private(set) var outputDevices: [AudioDevice] = []
    private(set) var inputDevices: [AudioDevice] = []
    /// Preview and Hall are on the same device right now: a preview would be heard by the audience.
    private(set) var previewInHall = false
    /// Whether this platform lets the user pick devices (the Mac) or iPadOS picks the route.
    static var choosesDevices: Bool {
        #if targetEnvironment(macCatalyst)
        true
        #else
        false
        #endif
    }
    /// The mic can go to the hall only where the hall is a separate device from the mic: the Mac. An iPad's own
    /// mic into its own speaker only howls, so the option is not offered there.
    static var hasMic: Bool { choosesDevices }
    /// Called once when a play-through track is about to end; the app starts the next tile of the deck.
    @ObservationIgnored var onNearEnd: ((UUID) -> Void)?

    @ObservationIgnored private let outs = AudioOutputs()
    @ObservationIgnored private var setup = Library(boards: []).sound
    @ObservationIgnored private var sendCache: [Source: [UUID: Float]] = [:]
    @ObservationIgnored private var buffers: [String: AVAudioPCMBuffer] = [:]
    @ObservationIgnored private var loading = Set<String>()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var ticks = 0
    @ObservationIgnored private var lastTick = Date()
    @ObservationIgnored private var micEnv: Float = 0

    init() {
        outs.onAlert = { [weak self] in self?.lastError = $0 }
        outs.onChange = { [weak self] in self?.publish() }
        outs.onBusStopped = { [weak self] id in self?.busStopped(id) }
        apply(setup)

        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t

        #if targetEnvironment(macCatalyst)
        // a recording that is still open when the app quits would be unreadable: close the outputs first
        NotificationCenter.default.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in self?.outs.shutdown() }
        #endif
        #if !targetEnvironment(macCatalyst)
        let nc = NotificationCenter.default
        nc.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] n in
            guard let self, (n.object as AnyObject?) === self.outs.engineRef else { return }
            self.outputChanged()
        }
        nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            guard let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt else { return }
            if raw == AVAudioSession.InterruptionType.began.rawValue { self?.interrupted() } else { self?.outputChanged() }
        }
        nc.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in self?.servicesReset() }
        #endif
    }

    // MARK: setup
    /// Outputs, mixer, levels and mic settings from the library. Call whenever they change.
    func apply(_ s: SoundSetup) {
        setup = s
        var c: [Source: [UUID: Float]] = [:]
        for src in Source.allCases { c[src] = Dictionary(uniqueKeysWithValues: s.outputs.map { ($0.id, Float(s.level(src, $0.id))) }) }
        sendCache = c
        outs.sync(s)
        // a voice with a node on a bus that was just removed cannot finish properly: end it
        for v in allVoices where v.outs.contains(where: { outs.buses[$0.bus.id] !== $0.bus }) { end(v, .outputLost) }
        publish()
    }
    func setMaster(_ v: Double) { var s = setup; s.master = v; apply(s) }

    private func publish() {
        var st: [UUID: OutputState] = [:]
        for (id, b) in outs.buses { st[id] = b.state }
        if st != outputStates { outputStates = st }
        let od = outs.outputDevices, id = outs.micDevices
        if od != outputDevices { outputDevices = od }
        if id != inputDevices { inputDevices = id }
        if outs.previewSharesHall != previewInHall { previewInHall = outs.previewSharesHall }
    }

    private func startEngine() {
        if let e = outs.start() { lastError = e }
    }
    #if !targetEnvironment(macCatalyst)
    /// Nothing is playing any more: stop every node (a looping one would otherwise come back with the engine,
    /// where Stop all cannot reach it) and forget the voices. Says so when something was cut off.
    private func silence(_ why: String) {
        let had = !voices.isEmpty || previewing != nil
        for v in allVoices { end(v, .interrupted) }
        outs.stopAllNodes()
        if had { lastError = why }
    }
    /// A call, an alarm or another app took the sound.
    func interrupted() { silence("Another app took the sound, so playback stopped. Tap a tile to start again.") }
    /// The output route changed (a cable plugged or pulled) or an interruption ended. The engine has stopped;
    /// bring it back. Many of these can arrive at once, so they are gathered into one recovery, and no more
    /// than three in five seconds: a route that keeps reporting changes must not keep the screen busy.
    func outputChanged() {
        silence("The sound output changed, so playback stopped. Tap a tile to start again.")
        guard !recoverPending else { return }
        recoverPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self else { return }
            self.recoverPending = false
            let now = Date()
            self.recoverTimes = self.recoverTimes.filter { now.timeIntervalSince($0) < 5 }
            guard self.recoverTimes.count < 3 else { return }      // the next tap starts the engine
            self.recoverTimes.append(now)
            self.recoveries += 1
            self.outs.stopAllNodes()
            _ = self.outs.start()
        }
    }
    /// The system restarted its sound services: everything made before is dead.
    func servicesReset() {
        silence("The iPad restarted its sound, so playback stopped. Tap a tile to start again.")
        outs.rebuild()
        apply(setup)
    }
    #endif
    /// For tests: the outputs behind this player.
    var outputsForTests: AudioOutputs { outs }
    /// A bus lost its device and stopped: voices that can no longer be heard anywhere end.
    private func busStopped(_ id: UUID) {
        for v in allVoices where v.outs.allSatisfy({ $0.bus.muted }) { end(v, .outputLost) }
    }

    // MARK: mic
    func setMic(_ on: Bool) {
        micProblem = nil
        guard Player.hasMic || !on else { return }
        if !on {
            outs.stopMic()
            micOn = false
            micEnv = 0
            return
        }
        AVAudioApplication.requestRecordPermission { [weak self] granted in
            DispatchQueue.main.async {
                guard let self else { return }
                guard granted else {
                    self.micOn = false
                    self.micProblem = "\(appName) is not allowed to use the microphone. You can allow it in the system's Privacy settings, under Microphone."
                    return
                }
                if let e = self.outs.startMic(self.setup) { self.micOn = self.outs.micRunning; self.micProblem = e; if !self.micOn { self.outs.stopMic() } }
                else { self.micOn = true }
            }
        }
    }

    // MARK: preloading — short sounds and loops live in memory so they start instantly and loop without a gap
    func preloadTile(_ t: Tile) { preload(Library(boards: [Board(name: "", tiles: [t])])) }

    func preload(_ lib: Library) {
        for b in lib.boards { for t in b.tiles {
            let want = t.length <= 30 || (t.loop && t.length <= 240)
            let key = Player.key(t)
            // sounds held in memory are capped: past the cap a long loop plays from its file instead
            let bytes = Int(t.length * 48000) * 8
            guard want, buffers[key] == nil, !loading.contains(key), heldBytes + bytes <= Player.memoryCap || t.length <= 30 else { continue }
            loading.insert(key)
            let name = t.file, from = t.start, trimmedEnd = t.end > 0 && t.end < t.duration - 0.001, len = t.length
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let url = Store.soundURL(name)
                var buf: AVAudioPCMBuffer?
                if let f = try? AVAudioFile(forReading: url) {
                    let sr = f.processingFormat.sampleRate
                    f.framePosition = min(max(0, AVAudioFramePosition(from * sr)), max(0, f.length - 1))
                    // untrimmed end: leave 2 s of headroom in case the file is longer than its header says
                    let want = trimmedEnd ? AVAudioFrameCount(len * sr) : AVAudioFrameCount(max(0, f.length - f.framePosition)) + AVAudioFrameCount(sr * 2)
                    if let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: max(1, want)), (try? f.read(into: b, frameCount: max(1, want))) != nil, b.frameLength > 0 { buf = b }
                }
                DispatchQueue.main.async { self?.loading.remove(key); if let buf { self?.buffers[key] = buf } }
            }
        } }
    }

    static let memoryCap = 400_000_000
    private var heldBytes: Int { buffers.values.reduce(0) { $0 + Int($1.frameCapacity) * Int($1.format.channelCount) * 4 } }
    /// Drop decoded sounds no tile uses any more (after a trim or a removed tile), unless they are playing.
    func forgetUnused(_ lib: Library) {
        let keep = Set(lib.boards.flatMap { $0.tiles.map(Player.key) })
        guard voices.isEmpty, previewing == nil else { return }
        for k in buffers.keys where !keep.contains(k) { buffers[k] = nil }
    }

    /// Cache key of a tile's decoded audio: the file plus its trim.
    static func key(_ t: Tile) -> String { "\(t.file)|\(t.start)|\(t.end)" }

    // MARK: preview
    /// Play a tile on the outputs that carry Previews. Never touches what plays in the hall; one preview at a time.
    func preview(_ t: Tile) {
        stopPreview()
        var p = t; p.fadeIn = 0
        previewing = start(p, source: .previews)
    }
    func stopPreview() {
        if let v = previewing { end(v, .stopped) }
    }
    /// Play a tile from `offset` seconds into its trimmed region, on the Preview bus. Used by the trim editor.
    func audition(_ t: Tile, offset: Double) {
        stopPreview()
        var a = t; a.loop = false; a.fadeIn = 0
        previewing = start(a, source: .previews, offset: max(0, min(offset, t.length - 0.05)))
    }

    // MARK: transport
    func tap(_ t: Tile, xfOn: Bool, xfSec: Double, autoLead: Double = 0) {
        if let v = voices[t.id] {
            if v.stopping { end(v, .replaced) }           // tapped while fading: start again
            else {
                switch t.again {
                case .restart: end(v, .replaced)
                case .fade: fadeOut(v, 2); return
                case .stop: if t.fadeOut > 0 { fadeOut(v, t.fadeOut) } else { stop(v) }; return
                }
            }
        }
        // a track replaces the other tracks; an effect touches nothing
        if t.kind == .track {
            for o in Array(voices.values) where o.kind == .track && o.tileID != t.id {
                if xfOn && xfSec > 0 { fadeOut(o, xfSec) } else { end(o, .replaced) }
            }
        }
        guard let v = start(t, source: t.kind == .track ? .tracks : .effects) else { return }
        voices[t.id] = v
        if autoLead > 0, !t.loop { v.advanceLead = min(autoLead, v.duration / 3) }
    }

    private var allVoices: [Voice] { Array(voices.values) + (previewing.map { [$0] } ?? []) }
    private func usedNodes() -> Set<ObjectIdentifier> { Set(allVoices.flatMap { $0.outs.map { ObjectIdentifier($0.node) } }) }

    /// The buses a source is sent to. A source sent nowhere still gets a silent node on Hall, so its clock runs.
    private func destinations(_ src: Source) -> [Bus] {
        let on = setup.outputs.compactMap { o in (sendCache[src]?[o.id] ?? 0) > 0 ? outs.buses[o.id] : nil }
        if !on.isEmpty { return on }
        return outs.hall.map { [$0] } ?? []
    }

    private func start(_ t: Tile, source: Source, offset: Double = 0) -> Voice? {
        startEngine()                 // one attempt; if it fails the check before play() says so
        let v = Voice(tile: t, source: source)
        var used = usedNodes()
        for b in destinations(source) {
            let n = b.freeNode(used: used)
            used.insert(ObjectIdentifier(n))
            n.stop()
            v.outs.append(.init(bus: b, node: n))
        }
        guard !v.outs.isEmpty else { lastError = "There is no output to play on."; return nil }
        if offset == 0, let buf = buffers[Player.key(t)] {
            v.fromMemory = true
            v.scheduled = Double(buf.frameLength) / buf.format.sampleRate
            for (i, o) in v.outs.enumerated() {
                o.bus.connect(o.node, buf.format)
                // .dataRendered, not .dataPlayedBack: an engine that is pulled by hand (every output on the Mac)
                // never reports "played back", and the tile then showed as playing for ever
                o.node.scheduleBuffer(buf, at: nil, options: t.loop ? [.loops] : [], completionCallbackType: .dataRendered) { [weak self] _ in
                    DispatchQueue.main.async { self?.ended(v, i, 0) }
                }
            }
        } else {
            do {
                for i in v.outs.indices {
                    let f = try AVAudioFile(forReading: Store.soundURL(t.file))
                    v.outs[i].bus.connect(v.outs[i].node, f.processingFormat)
                    v.outs[i].file = f
                    if i == 0 {
                        let sr = f.processingFormat.sampleRate
                        v.segStart = min(max(0, AVAudioFramePosition(t.start * sr)), max(0, f.length - 1))
                        if t.end > 0 && t.end < t.duration - 0.001 { v.segCount = AVAudioFrameCount(max(1, AVAudioFramePosition(t.end * sr) - v.segStart)) }
                    }
                }
                for i in v.outs.indices { schedule(v, i, offset: offset) }
            } catch {
                lastError = "Can't play \"\(t.title)\": the file is missing or not readable."
                return nil
            }
        }
        if t.fadeIn > 0 { v.from = 0; v.to = 1; v.rampStart = Date(); v.rampDur = t.fadeIn }
        setVolumes(v, gain: t.fadeIn > 0 ? 0 : 1)
        // Starting a node on a stopped engine, or a node that is not wired, ends the app. Check first, bring the
        // engine back once if it has stopped, and say what is wrong instead.
        for o in v.outs {
            let e = o.bus.engine
            o.bus.ensureWired(o.node)
            guard e.isRunning, o.bus.isWired(o.node) else {
                for x in v.outs { x.node.stop() }
                if e.isRunning { lastError = "\"\(t.title)\" could not start: its output is not connected. Tap it again." }
                else if lastError == nil { lastError = "The sound output is not running. Tap the tile again." }
                return nil
            }
        }
        for o in v.outs { o.node.play() }       // schedule all, then play all: a few ms apart at most
        v.started = Date().addingTimeInterval(-offset)
        if v.scheduled <= 0 { v.scheduled = max(0.05, v.duration - offset) }
        v.move(to: .playing)
        return v
    }

    private func schedule(_ v: Voice, _ i: Int, offset: Double = 0) {
        guard let f = v.outs[i].file else { return }
        let node = v.outs[i].node
        let g = v.generation
        let done: AVAudioPlayerNodeCompletionHandler = { [weak self] _ in DispatchQueue.main.async { self?.ended(v, i, g) } }
        let skip = AVAudioFramePosition(offset * f.processingFormat.sampleRate)
        let from = v.segStart + skip
        if from == 0 && v.segCount == 0 {                    // whole file
            f.framePosition = 0
            node.scheduleFile(f, at: nil, completionCallbackType: .dataRendered, completionHandler: done)
        } else {
            let total = v.segCount > 0 ? AVAudioFramePosition(v.segCount) : f.length - v.segStart
            let count = AVAudioFrameCount(max(1, total - skip))
            node.scheduleSegment(f, startingFrame: from, frameCount: count, at: nil, completionCallbackType: .dataRendered, completionHandler: done)
        }
    }
    private func isLive(_ v: Voice) -> Bool { voices[v.tileID] === v || previewing === v }

    /// A node finished its audio. The first node speaks for the voice; the others only loop themselves.
    private func ended(_ v: Voice, _ i: Int, _ generation: Int) {
        guard isLive(v), !v.isEnded, generation == v.generation else { return }      // over already, or an older schedule
        if v.loop, v.outs[i].file != nil { if i == 0 { v.started = Date() }; schedule(v, i); return }
        guard i == 0 else { return }
        end(v, .finished)
    }

    /// How many voices ended and why, and how often the clock had to end or loop one because the engine never
    /// said so; read by the log and by tests.
    @ObservationIgnored private(set) var ends: [Voice.End: Int] = [:]
    @ObservationIgnored private(set) var clockEnds = 0
    /// The one place a voice is over: its state becomes final, it leaves the lists the screen reads, its nodes
    /// go silent. Safe to call twice and from any state.
    private func end(_ v: Voice, _ why: Voice.End) {
        let wasFading = v.stopping
        guard v.move(to: .ended(why)) else { return }
        ends[why, default: 0] += 1
        if voices[v.tileID] === v { voices[v.tileID] = nil }
        if previewing === v { previewing = nil }
        for o in v.outs { o.node.stop() }
        // a play-through track that ended earlier than its length said still hands over to the next
        if why == .finished, v.advanceLead > 0, !v.advanced, !wasFading { v.advanced = true; onNearEnd?(v.tileID) }
    }
    /// The clock's say. Normally the engine reports the end of a sound; if that report never comes, the tile
    /// must not sit at -0:00 for ever. Sound from memory has an exact length; a file can be a little longer than
    /// its header says, so it gets more time before the clock steps in.
    private func watch(_ v: Voice, _ now: Date) {
        guard v.state == .playing || v.state == .fading else { return }
        let late = now.timeIntervalSince(v.started) - (v.loop ? v.duration : v.scheduled) - (v.fromMemory ? 0.5 : 2.5)
        guard late >= 0 else { return }
        if !v.loop { clockEnds += 1; end(v, .finished); return }
        guard !v.fromMemory else { return }                 // a loop in memory repeats inside the engine
        // a loop read from its file that was never rescheduled: start its next round here
        clockEnds += 1
        v.generation += 1
        v.started = now
        for i in v.outs.indices { v.outs[i].node.stop(); schedule(v, i); v.outs[i].node.play() }
    }

    func stop(_ v: Voice) { end(v, .stopped) }
    func stop(id: UUID) { if let v = voices[id] { stop(v) } }

    func fadeOut(_ v: Voice, _ sec: Double) {
        guard !v.stopping else { return }
        if sec <= 0 { stop(v); return }
        guard v.move(to: .fading) else { return }
        v.from = currentGain(v); v.to = 0; v.rampStart = Date(); v.rampDur = sec
        if voices[v.tileID] === v { voices[v.tileID] = v }   // tell the UI it is fading
    }
    /// Stop all and Fade out act on the hall; a preview is left alone.
    func stopAll() { for v in Array(voices.values) { stop(v) } }
    func fadeAll(_ sec: Double) { for v in Array(voices.values) { fadeOut(v, sec) } }

    private func currentGain(_ v: Voice) -> Float {
        if v.rampDur <= 0 { return v.to }
        let k = Float(min(1, Date().timeIntervalSince(v.rampStart) / v.rampDur))
        return v.from + (v.to - v.from) * k
    }
    /// Node volume = tile volume × fade × send level for that bus × ducking (tracks only).
    private func setVolumes(_ v: Voice, gain g: Float) {
        for o in v.outs {
            let send = sendCache[v.source]?[o.bus.id] ?? 0
            o.node.volume = v.base * g * send * (v.source == .tracks ? o.bus.duck : 1)
        }
    }

    private func tick() {
        let now = Date()
        let dt = Float(min(0.1, now.timeIntervalSince(lastTick)))
        lastTick = now
        ticks += 1
        if lastError != nil, now.timeIntervalSince(errorAt) > 7 { lastError = nil }
        if ticks % 3 == 0 { duckStep(dt * 3); howlStep() }        // ~20 Hz
        if ticks % 4 == 0 { meters() }                // 15 Hz
        for v in allVoices {
            setVolumes(v, gain: currentGain(v))
            if v.stopping && now.timeIntervalSince(v.rampStart) >= v.rampDur { end(v, .faded) }
            else { watch(v, now) }
            if v.isEnded { continue }
            if v.advanceLead > 0 && !v.advanced && !v.stopping && v.remaining <= v.advanceLead { v.advanced = true; onNearEnd?(v.tileID) }
        }
    }

    // MARK: feedback (Mac)
    /// The notes cut out of the mic so far because they were howling, in Hz.
    private(set) var howls: [Double] = []
    private func howlStep() {
        #if targetEnvironment(macCatalyst)
        guard micOn else { return }
        outs.guardOn = Prefs.shared.micGuard
        if outs.guardStep() { howls = outs.notches.list.map(\.hz) }
        #endif
    }
    func forgetHowls() {
        #if targetEnvironment(macCatalyst)
        outs.clearNotches(); howls = []
        #endif
    }

    // MARK: ducking and meters
    @ObservationIgnored private var micPeakHeld: Float = 0
    /// Follows the mic level (about 150 ms up, 600 ms down) and lowers Tracks on the buses that carry the mic.
    private func duckStep(_ dt: Float) {
        let p = outs.takeMicPeak()
        micPeakHeld = max(micPeakHeld, p)
        let coef = p > micEnv ? 1 - exp(-dt / 0.15) : 1 - exp(-dt / 0.6)
        micEnv += (p - micEnv) * coef
        let depth = Float(pow(10, setup.duckAmount.dB / 20))
        // speech above about -30 dBFS ducks fully; below about -40 dBFS not at all
        let amount = micOn && setup.duckOn ? max(0, min(1, (micEnv - 0.01) / 0.02)) : 0
        for o in setup.outputs {
            guard let b = outs.buses[o.id] else { continue }
            let carries = setup.level(.mic, o.id) > 0
            b.duck = carries ? 1 - (1 - depth) * amount : 1
        }
    }
    private func meters() {
        let inL = micOn ? min(1, micPeakHeld) : 0
        micPeakHeld = 0
        if abs(inL - inputLevel) > 0.005 { inputLevel = inL }
        var lv: [UUID: Float] = [:]
        for (id, b) in outs.buses { lv[id] = min(1, b.meter.take()) }
        if lv.contains(where: { abs($0.value - (outputLevels[$0.key] ?? 0)) > 0.005 }) || lv.count != outputLevels.count { outputLevels = lv }
    }
}

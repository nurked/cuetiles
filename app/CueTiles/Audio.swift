import Foundation
import AVFoundation
import AudioToolbox
#if targetEnvironment(macCatalyst)
import CoreAudio
#endif

/// One output bus. On the Mac each bus is its own AVAudioEngine in manual rendering mode, pulled by a HAL output
/// unit on the bus's device (or by a Pump). On iPad and iPhone every bus is a submix inside one shared engine
/// that goes to the single route iPadOS chooses.
final class Bus {
    let id: UUID
    let engine: AVAudioEngine
    /// Everything on this bus ends here; its outputVolume is the bus level.
    let out: AVAudioMixerNode
    /// The mic arrives here; its outputVolume is mic level × the mic's send to this bus.
    let micMixer = AVAudioMixerNode()
    let meter = PeakBox()
    let sampleRate: Double
    /// Gain applied to Tracks on this bus while the mic is ducking them.
    var duck: Float = 1
    /// Silenced because its device is missing and its fallback is "Stop and tell me".
    var muted = false
    var state: OutputState = .system("System output")

    private(set) var pool: [AVAudioPlayerNode] = []
    private var nodeFormat: [ObjectIdentifier: AVAudioFormat] = [:]

    #if targetEnvironment(macCatalyst)
    enum Target: Equatable { case device(UInt32, String), nowhere, file, muted }
    let ring = MicRing()
    private(set) var micSource: AVAudioSourceNode!
    /// Between the mic and the bus: a low cut, then the notches that take feedback howls out. Band 0 is the low cut.
    let micEQ = AVAudioUnitEQ(numberOfBands: 1 + Notches.slots)
    var target: Target?
    var failedTarget: Target?
    var hal: HALOutput?
    var pump: Pump?
    let ctx: RenderContext
    let format: AVAudioFormat

    init(id: UUID, rate: Double) throws {
        self.id = id
        sampleRate = rate
        engine = AVAudioEngine()
        format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
        try engine.enableManualRenderingMode(.realtime, format: format, maximumFrameCount: 4096)
        out = engine.mainMixerNode
        ctx = RenderContext(block: engine.manualRenderingBlock, meter: meter.p)
        let mono = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
        let ring = self.ring
        micSource = AVAudioSourceNode(format: mono) { silence, _, frames, abl -> OSStatus in
            let list = UnsafeMutableAudioBufferListPointer(abl)
            guard let d = list[0].mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            if !ring.read(d, Int(frames)) { silence.pointee = true }
            for i in 1..<max(1, list.count) { if let o = list[i].mData { memcpy(o, d, Int(frames) * 4) } }
            return noErr
        }
        engine.attach(micSource)
        engine.attach(micMixer)
        engine.attach(micEQ)
        micEQ.bands[0].filterType = .highPass; micEQ.bands[0].frequency = 120; micEQ.bands[0].bypass = true
        for b in micEQ.bands.dropFirst() { b.filterType = .parametric; b.bandwidth = 0.1; b.gain = 0; b.bypass = true }
        engine.connect(micSource, to: micEQ, format: mono)
        engine.connect(micEQ, to: micMixer, format: mono)
        engine.connect(micMixer, to: out, format: format)
        micMixer.outputVolume = 0
        for _ in 0..<(id == Output.hallID ? 12 : 4) { _ = addNode() }
        engine.prepare()
        try engine.start()
    }

    /// Point the bus somewhere else. Stops what pulled it before, then starts the new puller.
    func setTarget(_ t: Target, recordName: String) throws {
        guard t != target else { return }
        hal?.stop(); hal = nil
        pump?.stop(); pump = nil
        target = t
        switch t {
        case .device(let id, _):
            do { hal = try HALOutput(device: id, format: format, ctx: ctx) }
            catch { pump = Pump(format: format, ctx: ctx); throw error }
        case .nowhere, .muted:
            pump = Pump(format: format, ctx: ctx)
        case .file:
            let dir = Store.docs.appendingPathComponent("Recordings", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH.mm.ss"
            let safe = recordName.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            pump = Pump(format: format, ctx: ctx, recordTo: dir.appendingPathComponent("\(safe) \(f.string(from: Date())).m4a"))
        }
    }
    func close() {
        hal?.stop(); hal = nil
        pump?.stop(); pump = nil
        engine.stop()
    }
    #else
    init(id: UUID, engine: AVAudioEngine) {
        self.id = id
        self.engine = engine
        out = AVAudioMixerNode()
        engine.attach(out)
        engine.connect(out, to: engine.mainMixerNode, format: nil)
        engine.attach(micMixer)
        engine.connect(micMixer, to: out, format: nil)
        micMixer.outputVolume = 0
        sampleRate = engine.mainMixerNode.outputFormat(forBus: 0).sampleRate
        let m = meter.p
        out.installTap(onBus: 0, bufferSize: 1024, format: nil) { buf, _ in
            let p = peakOf(buf.mutableAudioBufferList, frames: buf.frameLength)
            if p > m.pointee { m.pointee = p }
        }
        for _ in 0..<(id == Output.hallID ? 12 : 4) { _ = addNode() }
        for n in pool { ensureWired(n) }
    }
    func close() {
        out.removeTap(onBus: 0)
        for n in pool { n.stop(); engine.detach(n) }
        engine.detach(micMixer)
        engine.detach(out)
    }
    #endif

    private func addNode() -> AVAudioPlayerNode {
        let fmt = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
        let n = AVAudioPlayerNode()
        engine.attach(n)
        engine.connect(n, to: out, format: fmt)
        nodeFormat[ObjectIdentifier(n)] = fmt
        pool.append(n)
        return n
    }
    /// A node connected while the engine is already running sometimes ends up with no connection at all (seen on
    /// the first node of a bus made after the engine started). Starting such a node ends the app, so connect again.
    func ensureWired(_ n: AVAudioPlayerNode) {
        #if !targetEnvironment(macCatalyst)
        if out.engine === engine, engine.outputConnectionPoints(for: out, outputBus: 0).isEmpty {
            engine.connect(out, to: engine.mainMixerNode, format: nil)
        }
        #endif
        guard n.engine === engine, engine.outputConnectionPoints(for: n, outputBus: 0).isEmpty else { return }
        let fmt = nodeFormat[ObjectIdentifier(n)] ?? AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
        engine.connect(n, to: out, fromBus: 0, toBus: out.nextAvailableInputBus, format: fmt)
    }
    /// The node is attached and its sound has a way out.
    func isWired(_ n: AVAudioPlayerNode) -> Bool {
        guard n.engine === engine, !engine.outputConnectionPoints(for: n, outputBus: 0).isEmpty else { return false }
        #if !targetEnvironment(macCatalyst)
        if engine.outputConnectionPoints(for: out, outputBus: 0).isEmpty { return false }
        #endif
        return true
    }
    /// A player node on this bus that no voice is using.
    func freeNode(used: Set<ObjectIdentifier>) -> AVAudioPlayerNode {
        pool.first { !used.contains(ObjectIdentifier($0)) } ?? addNode()
    }
    func connect(_ n: AVAudioPlayerNode, _ fmt: AVAudioFormat) {
        let k = ObjectIdentifier(n)
        if let f = nodeFormat[k], f == fmt { ensureWired(n); return }
        engine.disconnectNodeOutput(n)
        engine.connect(n, to: out, format: fmt)
        nodeFormat[k] = fmt
        ensureWired(n)
    }
}

/// All buses, their devices and the mic. Player talks only to this, the same way on both platforms.
final class AudioOutputs {
    private(set) var buses: [UUID: Bus] = [:]
    private(set) var devices: [AudioDevice] = []
    /// Something worth an alert (a device went missing with "Stop and tell me", a device could not be opened).
    var onAlert: ((String) -> Void)?
    /// Devices or bus states changed.
    var onChange: (() -> Void)?
    /// A bus was stopped because its device went missing.
    var onBusStopped: ((UUID) -> Void)?
    private(set) var micRunning = false
    private var setup: SoundSetup?
    let micPeak = PeakBox()

    var hall: Bus? { buses[Output.hallID] }

    #if targetEnvironment(macCatalyst)
    private let mic = MicInput()
    /// A second copy of the mic's samples, read on the main thread to look for feedback.
    private let spy = MicRing()
    private var finder: HowlFinder?
    private var frame = [Float](repeating: 0, count: HowlFinder.size)
    private(set) var notches = Notches()
    var guardOn = true { didSet { if guardOn != oldValue { applyNotches() } } }

    init() {
        devices = HAL.devices()
        HAL.listen { [weak self] in self?.devicesChanged() }
    }
    func start() -> String? { nil }      // bus engines run from creation; nothing to restart
    func shutdown() { mic.stop(); for b in buses.values { b.close() } }
    /// Preview and Hall come out of the same device, so a preview is heard in the hall.
    var previewSharesHall: Bool {
        guard let h = buses[Output.hallID]?.target, let p = buses[Output.previewID]?.target, case .device = h else { return false }
        return h == p
    }
    var micDevices: [AudioDevice] { devices.filter { $0.inputs > 0 } }
    var outputDevices: [AudioDevice] { devices.filter { $0.outputs > 0 } }

    private func devicesChanged() {
        devices = HAL.devices()
        for b in buses.values { b.failedTarget = nil }
        if let s = setup { routeAll(s) }
        if micRunning, let s = setup { _ = startMic(s) }   // the input device may have gone or come back
        onChange?()
    }

    func sync(_ s: SoundSetup) {
        let old = setup
        setup = s
        for (id, b) in buses where !s.outputs.contains(where: { $0.id == id }) { b.close(); buses[id] = nil }
        var added = false
        for o in s.outputs where buses[o.id] == nil {
            let rate = resolve(o).0.flatMap { t -> Double? in if case .device(let id, _) = t { return HAL.sampleRate(id) }; return nil } ?? 48000
            if let b = try? Bus(id: o.id, rate: rate > 0 ? rate : 48000) { buses[o.id] = b; added = true }
        }
        routeAll(s)
        levels(s)
        if micRunning && (added || old?.micDeviceUID != s.micDeviceUID) { _ = startMic(s) }
        onChange?()
    }

    /// Where an output should go now, and how to describe it.
    private func resolve(_ o: Output) -> (Bus.Target?, OutputState) {
        let outs = outputDevices
        func find(_ uid: String) -> AudioDevice? { outs.first { $0.uid == uid } }
        switch o.deviceUID {
        case nil:
            if let id = HAL.defaultDevice(input: false), let d = outs.first(where: { $0.objectID == id }) { return (.device(d.objectID, d.uid), .system(d.name)) }
            return (.muted, .stopped(missing: "The Mac's sound output"))
        case Output.nowhere: return (.nowhere, .nowhere)
        case Output.toFile: return (.file, .file(since: Date()))
        case let uid?:
            if let d = find(uid) { return (.device(d.objectID, d.uid), .ok(d.name)) }
            let missing = o.deviceName ?? "The chosen device"
            switch o.fallback {
            case Output.stopAndTell: return (.muted, .stopped(missing: missing))
            case Output.nowhere: return (.nowhere, .fallback(using: "Nowhere", missing: missing))
            case let f:
                if let d = find(f) { return (.device(d.objectID, d.uid), .fallback(using: d.name, missing: missing)) }
                return (.muted, .stopped(missing: missing))
            }
        }
    }

    private func routeAll(_ s: SoundSetup) {
        for o in s.outputs {
            guard let b = buses[o.id] else { continue }
            let (t, st) = resolve(o)
            guard let t else { continue }
            // a device that would not open is not retried until the device list changes
            if let f = b.failedTarget, f == t { continue }
            let changed = t != b.target
            let wasMuted = b.muted
            do { try b.setTarget(t, recordName: o.name) }
            catch {
                b.failedTarget = t
                b.muted = true
                b.state = .stopped(missing: st.device)
                onAlert?("\(o.name) could not use \(st.device): \((error as? HALError)?.text ?? error.localizedDescription).")
                onBusStopped?(o.id)
                continue
            }
            b.failedTarget = nil
            b.muted = t == .muted
            if changed || !(b.state.isFile && st.isFile) {
                // keep the recording's start time while it keeps recording
                if case .file = st, let p = b.pump { b.state = .file(since: p.started) } else { b.state = st }
            }
            if b.muted && !wasMuted && changed {
                onAlert?("\(o.name) stopped: \(st.warning ?? "its device is not here"). It starts again by itself when the device comes back.")
                onBusStopped?(o.id)
            }
        }
        if let s = setup { levels(s) }
    }

    // MARK: mic (Mac)
    func startMic(_ s: SoundSetup) -> String? {
        let inputs = micDevices
        let dev: AudioObjectID? = s.micDeviceUID.flatMap { uid in inputs.first { $0.uid == uid }?.objectID } ?? HAL.defaultDevice(input: true)
        guard let dev else { mic.stop(); micRunning = false; return "There is no microphone connected." }
        let want = hall?.sampleRate ?? 48000
        // Every bus gets its ring fed only when its engine runs at the rate the mic is delivered at. The Hall
        // bus's rate is asked for first; a bus at another rate gets no mic (see MicInput.start).
        do {
            try mic.start(device: dev, wantRate: want) { [buses, spy] rate in buses.values.filter { $0.sampleRate == rate }.map { $0.ring } + [spy] }
            finder = HowlFinder(rate: mic.rate)
            applyNotches()
        } catch {
            micRunning = false
            return "The microphone could not be opened."
        }
        micRunning = true
        levels(s)
        return nil
    }
    func stopMic() {
        mic.stop()
        micRunning = false
        if let s = setup { levels(s) }
    }
    func takeMicPeak() -> Float { mic.ctx?.peak.take() ?? 0 }

    // MARK: feedback
    /// Called about 20 times a second from the main thread: reads what the mic picked up since last time and, when
    /// one note has been howling for a moment, cuts a narrow notch at it. Returns true when the notches changed.
    func guardStep() -> Bool {
        guard micRunning, let finder else { return false }
        let half = HowlFinder.size / 2
        var changed = false
        while spy.available >= half {
            frame.withUnsafeMutableBufferPointer { b in
                memmove(b.baseAddress!, b.baseAddress! + half, half * 4)
                _ = spy.read(b.baseAddress! + half, half)
            }
            guard guardOn else { continue }
            if let hz = frame.withUnsafeBufferPointer({ finder.feed($0.baseAddress!) }) { notches.add(hz); changed = true }
        }
        if changed { applyNotches() }
        return changed
    }
    func clearNotches() { notches.clear(); finder?.reset(); applyNotches() }
    private func applyNotches() {
        for b in buses.values {
            b.micEQ.bands[0].bypass = !guardOn
            for (i, c) in notches.cuts.enumerated() {
                let band = b.micEQ.bands[i + 1]
                if let c, guardOn { band.frequency = Float(c.hz); band.gain = c.dB; band.bypass = false } else { band.bypass = true }
            }
        }
    }
    #else
    /// Tests run the engine in offline rendering: nothing reaches a sound device and the audio session is left alone.
    static let offline = ProcessInfo.processInfo.environment["CUETEST"] != nil
    private var engine = AVAudioEngine()
    /// How often the engine was started and how often that failed; read by the log and by tests.
    private(set) var starts = 0
    private(set) var startFailures = 0
    private var lastFailure = Date.distantPast

    init() { build() }

    /// The session, the engine and the two fixed buses. Both buses exist before the engine first starts:
    /// a bus made on a running engine can come up with its nodes not connected.
    private func build() {
        if AudioOutputs.offline {
            let f = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
            try? engine.enableManualRenderingMode(.offline, format: f, maximumFrameCount: 4096)
        } else {
            let s = AVAudioSession.sharedInstance()
            try? s.setCategory(.playback, mode: .default, options: [])
            try? s.setPreferredIOBufferDuration(0.005)
            try? s.setActive(true)
        }
        for id in [Output.hallID, Output.previewID] { buses[id] = Bus(id: id, engine: engine) }
        _ = start()
    }
    /// The system threw the sound services away: the engine is dead, make a new one with the same outputs.
    func rebuild() {
        for b in buses.values { b.close() }
        buses = [:]
        engine.stop()
        engine = AVAudioEngine()
        lastFailure = .distantPast
        build()
        if let s = setup { sync(s) }
    }
    var engineRef: AVAudioEngine { engine }
    var previewSharesHall: Bool { false }       // a preview is only offered on an iPad that is linked
    var micDevices: [AudioDevice] { [] }
    var outputDevices: [AudioDevice] { [] }

    /// Start the shared engine if it is not running; returns an error text if it will not. One attempt, and after
    /// a failure no new attempt for two seconds, so a tile tapped again and again never holds the screen up.
    func start() -> String? {
        guard !engine.isRunning else { return nil }
        let failText = "The sound output could not be started. Check what the iPad is connected to, then tap again."
        guard Date().timeIntervalSince(lastFailure) > 2 else { return failText }
        starts += 1
        if !AudioOutputs.offline { try? AVAudioSession.sharedInstance().setActive(true) }
        engine.prepare()
        do { try engine.start() } catch {
            startFailures += 1
            lastFailure = Date()
            return failText
        }
        return nil
    }
    /// Silence every player node on every bus.
    func stopAllNodes() { for b in buses.values { for n in b.pool { n.stop() } } }

    func sync(_ s: SoundSetup) {
        setup = s
        let gone = buses.keys.filter { id in id != Output.hallID && id != Output.previewID && !s.outputs.contains { $0.id == id } }
        let new = s.outputs.filter { buses[$0.id] == nil }
        if !gone.isEmpty || !new.isEmpty {
            // the graph only changes while the engine is stopped
            stopAllNodes()
            engine.stop()
            for id in gone { buses[id]?.close(); buses[id] = nil }
            for o in new { buses[o.id] = Bus(id: o.id, engine: engine) }
            _ = start()
        }
        for b in buses.values { b.state = .system("This device's output, chosen by iPadOS") }
        levels(s)
        onChange?()
    }

    // MARK: mic (iPad, iPhone): not offered. An iPad's own mic into its own speaker only howls.
    func startMic(_ s: SoundSetup) -> String? { "The mic can be sent to the hall only from a Mac." }
    func stopMic() {}
    func takeMicPeak() -> Float { micPeak.take() }
    #endif

    /// Bus levels (Hall also scaled by the master slider) and the mic's level into each bus.
    func levels(_ s: SoundSetup) {
        for o in s.outputs {
            guard let b = buses[o.id] else { continue }
            let lv = o.level * (o.fixed == .hall ? s.master : 1)
            b.out.outputVolume = b.muted ? 0 : Float(lv)
            b.micMixer.outputVolume = micRunning ? Float(s.micLevel * s.level(.mic, o.id)) : 0
        }
    }
}

extension OutputState {
    var isFile: Bool { if case .file = self { return true }; return false }
}

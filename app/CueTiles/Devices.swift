import Foundation
import AVFoundation
import Accelerate

/// A sound device as the settings show it. On iPad and iPhone the list stays empty: iPadOS picks the route.
struct AudioDevice: Identifiable, Equatable {
    var id: String { uid }
    let uid: String
    let name: String
    let objectID: UInt32
    let inputs: Int
    let outputs: Int
    let sampleRate: Double
}

/// What an output is doing right now, for the glyph and the words next to it.
enum OutputState: Equatable {
    case system(String)                          // the system's own output (on iPad: chosen by iPadOS)
    case ok(String)                              // the chosen device
    case fallback(using: String, missing: String)
    case stopped(missing: String)
    case nowhere
    case file(since: Date)

    enum Tone { case ok, warn, danger }
    var tone: Tone {
        switch self {
        case .system, .ok, .file: .ok
        case .fallback, .nowhere: .warn
        case .stopped: .danger
        }
    }
    var glyph: String { tone == .ok ? "●" : tone == .warn ? "◐" : "○" }
    /// The device it goes to, in a few words.
    var device: String {
        switch self {
        case .system(let n), .ok(let n): n
        case .fallback(let n, _): n
        case .stopped: "Stopped"
        case .nowhere: "Nowhere"
        case .file: "A sound file on this Mac"
        }
    }
    /// A short warning, or nil when all is well.
    var warning: String? {
        switch self {
        case .fallback(_, let m), .stopped(let m): "\(m) is not here"
        default: nil
        }
    }
    /// One line for the output's own page.
    var sentence: String {
        switch self {
        case .system(let n): "Goes to \(n)."
        case .ok(let n): "\(n) is connected."
        case .fallback(let n, let m): "\(m) is not here, so this output goes to \(n) until it comes back."
        case .stopped(let m): "\(m) is not here, so this output is stopped. It starts again when the device comes back."
        case .nowhere: "This output is not sent anywhere."
        case .file(let d): "Recording to a sound file in Recordings since \(d.formatted(date: .omitted, time: .shortened))."
        }
    }
}

/// A peak value written by an audio thread and read (and cleared) by the main thread.
/// A torn read of one aligned Float cannot happen on Apple hardware; a lost peak only means a meter blinks low once.
final class PeakBox {
    let p = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    init() { p.initialize(to: 0) }
    deinit { p.deallocate() }
    func take() -> Float { let v = p.pointee; p.pointee = 0; return v }
}

/// Peak of the first `frames` samples of every buffer in a list. Realtime safe.
@inline(__always) func peakOf(_ abl: UnsafeMutablePointer<AudioBufferList>, frames: UInt32) -> Float {
    var m: Float = 0
    for b in UnsafeMutableAudioBufferListPointer(abl) {
        guard let d = b.mData?.assumingMemoryBound(to: Float.self) else { continue }
        let n = min(vDSP_Length(frames), vDSP_Length(b.mDataByteSize) / 4)
        var x: Float = 0
        if n > 0 { vDSP_maxmgv(d, 1, &x, n) }
        m = max(m, x)
    }
    return m
}

#if targetEnvironment(macCatalyst)
import CoreAudio
import AudioToolbox

// Raw values: these Mac-only constants are not all visible in the Catalyst SDK.
let kHALOutputSubType: OSType = 0x6168616c                       // 'ahal', kAudioUnitSubType_HALOutput
let kOutputUnitCurrentDevice: AudioUnitPropertyID = 2000         // kAudioOutputUnitProperty_CurrentDevice
let kOutputUnitEnableIO: AudioUnitPropertyID = 2003              // kAudioOutputUnitProperty_EnableIO
let kOutputUnitSetInputCallback: AudioUnitPropertyID = 2005      // kAudioOutputUnitProperty_SetInputCallback

/// The Mac's CoreAudio device list, read through the HAL.
enum HAL {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    static func address(_ sel: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: sel, mScope: scope, mElement: 0)
    }
    static func string(_ id: AudioObjectID, _ sel: AudioObjectPropertySelector) -> String? {
        var a = address(sel)
        var v: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr, let v else { return nil }
        return v.takeRetainedValue() as String
    }
    static func channels(_ id: AudioObjectID, _ scope: AudioObjectPropertyScope) -> Int {
        var a = address(kAudioDevicePropertyStreamConfiguration, scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &a, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: 16)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, raw) == noErr else { return 0 }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }
    static func sampleRate(_ id: AudioObjectID) -> Double {
        var a = address(kAudioDevicePropertyNominalSampleRate)
        var v: Float64 = 0
        var size = UInt32(MemoryLayout<Float64>.size)
        return AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr ? v : 0
    }
    static func devices() -> [AudioDevice] {
        var a = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &a, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            guard let uid = string(id, kAudioDevicePropertyDeviceUID), !uid.hasPrefix("CADefaultDeviceAggregate") else { return nil }
            let name = string(id, kAudioObjectPropertyName) ?? uid
            return AudioDevice(uid: uid, name: name, objectID: id, inputs: channels(id, kAudioObjectPropertyScopeInput),
                               outputs: channels(id, kAudioObjectPropertyScopeOutput), sampleRate: sampleRate(id))
        }
    }
    static func defaultDevice(input: Bool) -> AudioObjectID? {
        var a = address(input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice)
        var id = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &a, 0, nil, &size, &id) == noErr, id != 0 else { return nil }
        return id
    }
    /// Calls `change` on the main queue when devices come or go, or the system's default devices change.
    static func listen(_ change: @escaping () -> Void) {
        for sel in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultInputDevice] {
            var a = address(sel)
            AudioObjectAddPropertyListenerBlock(system, &a, DispatchQueue.main) { _, _ in change() }
        }
    }

    static func newHALUnit() -> AudioUnit? {
        var desc = AudioComponentDescription(componentType: kAudioUnitType_Output, componentSubType: kHALOutputSubType,
                                             componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        guard let comp = AudioComponentFindNext(nil, &desc) else { return nil }
        var unit: AudioUnit?
        guard AudioComponentInstanceNew(comp, &unit) == noErr else { return nil }
        return unit
    }
}

/// What a bus engine's render block needs on the audio thread. Captured once; never changed while running.
final class RenderContext {
    let block: AVAudioEngineManualRenderingBlock
    let meter: UnsafeMutablePointer<Float>
    init(block: @escaping AVAudioEngineManualRenderingBlock, meter: UnsafeMutablePointer<Float>) { self.block = block; self.meter = meter }
}

/// HAL render callback: pull one slice from the bus engine. No allocation, no locks.
private let halRender: AURenderCallback = { refCon, flags, _, _, frames, io in
    guard let io else { return noErr }
    let ctx = Unmanaged<RenderContext>.fromOpaque(refCon).takeUnretainedValue()
    var err: OSStatus = noErr
    let st = ctx.block(frames, io, &err)
    if st != .success {
        for b in UnsafeMutableAudioBufferListPointer(io) { if let d = b.mData { memset(d, 0, Int(b.mDataByteSize)) } }
        flags.pointee.insert(.unitRenderAction_OutputIsSilence)
    } else {
        let p = peakOf(io, frames: frames)
        if p > ctx.meter.pointee { ctx.meter.pointee = p }
    }
    return noErr
}

/// One HAL output unit playing one bus engine on one device.
final class HALOutput {
    private var unit: AudioUnit?
    private let ctx: RenderContext

    init(device: AudioObjectID, format: AVAudioFormat, ctx: RenderContext) throws {
        self.ctx = ctx
        guard let u = HAL.newHALUnit() else { throw HALError("the Mac's sound output could not be opened") }
        unit = u
        var dev = UInt32(device)
        try check(AudioUnitSetProperty(u, kOutputUnitCurrentDevice, kAudioUnitScope_Global, 0, &dev, UInt32(MemoryLayout<UInt32>.size)), "choosing the device")
        // the client side gets exactly the engine's format; the HAL unit converts to the device (rate included)
        var asbd = format.streamDescription.pointee
        try check(AudioUnitSetProperty(u, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &asbd, UInt32(MemoryLayout<AudioStreamBasicDescription>.size)), "setting the format")
        var maxFrames: UInt32 = 4096
        AudioUnitSetProperty(u, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, &maxFrames, UInt32(MemoryLayout<UInt32>.size))
        var cb = AURenderCallbackStruct(inputProc: halRender, inputProcRefCon: Unmanaged.passUnretained(ctx).toOpaque())
        try check(AudioUnitSetProperty(u, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &cb, UInt32(MemoryLayout<AURenderCallbackStruct>.size)), "connecting the engine")
        try check(AudioUnitInitialize(u), "starting the device")
        try check(AudioOutputUnitStart(u), "starting the device")
    }
    private func check(_ s: OSStatus, _ what: String) throws {
        if s != noErr { stop(); throw HALError("\(what) failed (error \(s))") }
    }
    func stop() {
        guard let u = unit else { return }
        unit = nil
        AudioOutputUnitStop(u)
        AudioUnitUninitialize(u)
        AudioComponentInstanceDispose(u)
    }
    deinit { stop() }
}

struct HALError: Error { let text: String; init(_ t: String) { text = t } }

/// Pulls a bus engine at real-time pace when it has no device: for "Nowhere", for a stopped output,
/// and for "A sound file on this Mac", which writes what it pulls into Documents/Recordings.
final class Pump {
    private let queue = DispatchQueue(label: "cuetiles.bus.pump", qos: .userInteractive)
    private var timer: DispatchSourceTimer?
    private let ctx: RenderContext
    private let buffer: AVAudioPCMBuffer
    private var file: AVAudioFile?
    private var t0 = DispatchTime.now().uptimeNanoseconds
    private var done: Int64 = 0
    private let rate: Double
    let started = Date()
    private(set) var fileURL: URL?

    init(format: AVAudioFormat, ctx: RenderContext, recordTo url: URL? = nil) {
        self.ctx = ctx
        rate = format.sampleRate
        buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096)!
        if let url {
            let aac: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: format.sampleRate, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 256_000]
            if let f = try? AVAudioFile(forWriting: url, settings: aac, commonFormat: .pcmFormatFloat32, interleaved: false) {
                file = f; fileURL = url
            } else {
                let caf = url.deletingPathExtension().appendingPathExtension("caf")
                file = try? AVAudioFile(forWriting: caf, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
                fileURL = file == nil ? nil : caf
            }
        }
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        t.schedule(deadline: .now(), repeating: .milliseconds(10), leeway: .milliseconds(2))
        t.setEventHandler { [weak self] in self?.pull() }
        timer = t
        t.resume()
    }
    private func pull() {
        let due = Int64(Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e9 * rate)
        var left = due - done
        if left > Int64(rate) { done = due - 4096; left = 4096 }   // the queue was held up: skip ahead instead of racing
        while left > 0 {
            let n = AVAudioFrameCount(min(left, Int64(buffer.frameCapacity)))
            buffer.frameLength = n
            var err: OSStatus = noErr
            let st = ctx.block(n, buffer.mutableAudioBufferList, &err)
            if st == .success {
                let p = peakOf(buffer.mutableAudioBufferList, frames: n)
                if p > ctx.meter.pointee { ctx.meter.pointee = p }
                if let file { try? file.write(from: buffer) }
            }
            done += Int64(n); left -= Int64(n)
        }
    }
    func stop() {
        timer?.cancel(); timer = nil
        queue.sync { file = nil }     // closes the file
    }
    deinit { timer?.cancel() }
}
#endif

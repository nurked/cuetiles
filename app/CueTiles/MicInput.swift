import Foundation
import AVFoundation

/// Lock-free single-producer, single-consumer ring of mono Float samples, preallocated.
/// The producer is the mic's input callback, the consumer one bus engine's source node.
/// Positions only grow; the barrier calls order the sample writes before the position that publishes them.
final class MicRing {
    static let capacity = 16384                  // frames; a power of two
    private let mask = MicRing.capacity - 1
    private let data = UnsafeMutablePointer<Float>.allocate(capacity: MicRing.capacity)
    private let w = UnsafeMutablePointer<Int64>.allocate(capacity: 1)
    private let r = UnsafeMutablePointer<Int64>.allocate(capacity: 1)

    init() {
        data.initialize(repeating: 0, count: MicRing.capacity)
        w.initialize(to: 0); r.initialize(to: 0)
    }
    deinit { data.deallocate(); w.deallocate(); r.deallocate() }

    /// Producer side. Drops what does not fit.
    @inline(__always) func write(_ src: UnsafePointer<Float>, _ n: Int) {
        let wp = w.pointee                                   // only this thread writes w
        let rp = OSAtomicAdd64Barrier(0, r)
        let n = min(n, MicRing.capacity - Int(wp - rp))
        guard n > 0 else { return }
        for i in 0..<n { data[Int(wp + Int64(i)) & mask] = src[i] }
        OSAtomicAdd64Barrier(Int64(n), w)
    }

    /// Frames waiting to be read.
    var available: Int { Int(OSAtomicAdd64Barrier(0, w) - OSAtomicAdd64Barrier(0, r)) }

    /// Consumer side. Fills `dst` with `n` frames, silence where the ring runs dry. Returns false when it had nothing.
    @inline(__always) func read(_ dst: UnsafeMutablePointer<Float>, _ n: Int) -> Bool {
        let wp = OSAtomicAdd64Barrier(0, w)
        var rp = r.pointee                                   // only this thread writes r
        var avail = Int(wp - rp)
        // keep the delay short: if the two clocks drifted and too much piled up, skip to the newest 20 ms or so
        let keep = max(n, 1024)
        if avail > 4 * keep { rp = wp - Int64(keep); avail = keep }
        let k = min(n, avail)
        for i in 0..<k { dst[i] = data[Int(rp + Int64(i)) & mask] }
        if k < n { for i in k..<n { dst[i] = 0 } }
        OSAtomicAdd64Barrier(rp + Int64(k) - r.pointee, r)
        return k > 0
    }
}

#if targetEnvironment(macCatalyst)
import CoreAudio
import AudioToolbox

/// What the mic input callback needs. Built once per start; never changed while running.
final class MicContext {
    var unit: AudioUnit?
    let abl: UnsafeMutableAudioBufferListPointer
    let samples: UnsafeMutablePointer<Float>
    let rings: UnsafeMutableBufferPointer<Unmanaged<MicRing>>
    private let keep: [MicRing]
    let peak = PeakBox()
    static let maxFrames = 4096

    init(rings: [MicRing]) {
        keep = rings
        samples = .allocate(capacity: MicContext.maxFrames)
        samples.initialize(repeating: 0, count: MicContext.maxFrames)
        abl = AudioBufferList.allocate(maximumBuffers: 1)
        abl[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(MicContext.maxFrames * 4), mData: samples)
        self.rings = .allocate(capacity: rings.count)
        for (i, r) in rings.enumerated() { self.rings[i] = Unmanaged.passUnretained(r) }
    }
    deinit { samples.deallocate(); free(abl.unsafeMutablePointer); rings.deallocate() }
}

/// HAL input callback: fetch the mic's samples into the preallocated buffer and hand them to every ring.
private let micInput: AURenderCallback = { refCon, flags, ts, bus, frames, _ in
    let ctx = Unmanaged<MicContext>.fromOpaque(refCon).takeUnretainedValue()
    guard let unit = ctx.unit, Int(frames) <= MicContext.maxFrames else { return noErr }
    ctx.abl[0].mDataByteSize = frames * 4
    ctx.abl[0].mData = UnsafeMutableRawPointer(ctx.samples)
    let s = AudioUnitRender(unit, flags, ts, bus, frames, ctx.abl.unsafeMutablePointer)
    guard s == noErr else { return s }
    let p = peakOf(ctx.abl.unsafeMutablePointer, frames: frames)
    if p > ctx.peak.p.pointee { ctx.peak.p.pointee = p }
    for r in ctx.rings { r.takeUnretainedValue().write(ctx.samples, Int(frames)) }
    return noErr
}

/// The mic on the Mac: a HAL unit opened for input only, on the chosen input device.
final class MicInput {
    private var unit: AudioUnit?
    private(set) var ctx: MicContext?
    /// The sample rate the mic is delivered at. Rings of buses at another rate get nothing.
    private(set) var rate: Double = 0

    /// Ask for mono Float32 at `wantRate` (the Hall bus's rate). If the HAL unit will not convert to it,
    /// fall back to the device's own rate; `rate` says which one took.
    func start(device: AudioObjectID, wantRate: Double, rings: (Double) -> [MicRing]) throws {
        stop()
        for r in [wantRate, HAL.sampleRate(device)] where r > 0 {
            if (try? open(device: device, rate: r, rings: rings(r))) != nil { rate = r; return }
        }
        throw HALError("the mic could not be opened")
    }

    private func open(device: AudioObjectID, rate: Double, rings: [MicRing]) throws {
        guard let u = HAL.newHALUnit() else { throw HALError("no HAL unit") }
        func check(_ s: OSStatus) throws { if s != noErr { AudioComponentInstanceDispose(u); throw HALError("error \(s)") } }
        var on: UInt32 = 1, off: UInt32 = 0
        let size4 = UInt32(MemoryLayout<UInt32>.size)
        try check(AudioUnitSetProperty(u, kOutputUnitEnableIO, kAudioUnitScope_Input, 1, &on, size4))
        try check(AudioUnitSetProperty(u, kOutputUnitEnableIO, kAudioUnitScope_Output, 0, &off, size4))
        var dev = UInt32(device)
        try check(AudioUnitSetProperty(u, kOutputUnitCurrentDevice, kAudioUnitScope_Global, 0, &dev, size4))
        let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 1, interleaved: false)!
        var asbd = fmt.streamDescription.pointee
        try check(AudioUnitSetProperty(u, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 1, &asbd, UInt32(MemoryLayout<AudioStreamBasicDescription>.size)))
        var maxFrames = UInt32(MicContext.maxFrames)
        AudioUnitSetProperty(u, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, &maxFrames, size4)
        let ctx = MicContext(rings: rings)
        ctx.unit = u
        var cb = AURenderCallbackStruct(inputProc: micInput, inputProcRefCon: Unmanaged.passUnretained(ctx).toOpaque())
        try check(AudioUnitSetProperty(u, kOutputUnitSetInputCallback, kAudioUnitScope_Global, 0, &cb, UInt32(MemoryLayout<AURenderCallbackStruct>.size)))
        try check(AudioUnitInitialize(u))
        let s = AudioOutputUnitStart(u)
        if s != noErr { AudioUnitUninitialize(u); try check(s) }
        unit = u
        self.ctx = ctx
    }

    func stop() {
        if let u = unit {
            AudioOutputUnitStop(u)
            AudioUnitUninitialize(u)
            AudioComponentInstanceDispose(u)
        }
        unit = nil
        ctx = nil
        rate = 0
    }
    deinit { stop() }
}
#endif

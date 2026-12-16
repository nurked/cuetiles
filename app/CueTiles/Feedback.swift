import Foundation
import Accelerate

/// Finds a feedback howl in the mic: one steady, narrow note that stands far above everything else and stays put.
/// Speech and music move around; a howl sits on one frequency and grows. Fed with frames of `size` samples
/// (half overlapping); returns the howl's frequency once it has stayed in place for `need` frames in a row.
final class HowlFinder {
    static let size = 4096
    let rate: Double
    /// Frames in a row (about 43 ms apart at 48 kHz) the same note must hold.
    var need = 4
    private let setup: vDSP_DFT_Setup
    private var window = [Float](repeating: 0, count: HowlFinder.size)
    private var last = 0.0
    private var run = 0

    init(rate: Double) {
        self.rate = rate
        setup = vDSP_DFT_zrop_CreateSetup(nil, vDSP_Length(HowlFinder.size), .FORWARD)!
        vDSP_hann_window(&window, vDSP_Length(HowlFinder.size), Int32(vDSP_HANN_NORM))
    }
    deinit { vDSP_DFT_DestroySetup(setup) }

    func reset() { last = 0; run = 0 }

    /// The frequency of a howl in this frame, without the "stays put" rule. Nil for speech, music, noise, silence.
    func candidate(_ x: UnsafePointer<Float>) -> Double? {
        let n = HowlFinder.size, h = n / 2
        var w = [Float](repeating: 0, count: n)
        vDSP_vmul(x, 1, window, 1, &w, 1, vDSP_Length(n))
        var inR = [Float](repeating: 0, count: h), inI = [Float](repeating: 0, count: h)
        var outR = [Float](repeating: 0, count: h), outI = [Float](repeating: 0, count: h)
        for i in 0..<h { inR[i] = w[2 * i]; inI[i] = w[2 * i + 1] }
        vDSP_DFT_Execute(setup, inR, inI, &outR, &outI)
        var p = [Float](repeating: 0, count: h)                // power per bin
        for i in 0..<h { p[i] = outR[i] * outR[i] + outI[i] * outI[i] }
        let hz = rate / Double(n)
        let lo = max(2, Int(100 / hz)), hi = min(h - 8, Int(9000 / hz))
        guard hi > lo + 16 else { return nil }
        var k = lo, top: Float = 0, sum: Float = 0
        for i in lo...hi { sum += p[i]; if p[i] > top { top = p[i]; k = i } }
        // loud enough to matter: a sine at about -40 dBFS
        let scale = Float(n) * Float(n) / 4
        guard top / scale > 1e-4 * 0.25 else { return nil }
        // the note and its skirt hold nearly all the energy in the band: everything else is 20 dB or more below it
        var note: Float = 0
        for i in max(lo, k - 3)...min(hi, k + 3) { note += p[i] }
        let rest = max(sum - note, 1e-20)
        guard note / rest > 100 else { return nil }
        // narrow: six bins away it is at least 30 dB down
        guard p[k - 6] < top / 1000, p[k + 6] < top / 1000 else { return nil }
        let a = Double(p[k - 1]).squareRoot(), b = Double(p[k]).squareRoot(), c = Double(p[k + 1]).squareRoot()
        let d = a - 2 * b + c
        let off = d == 0 ? 0 : 0.5 * (a - c) / d
        return (Double(k) + off) * hz
    }

    func feed(_ x: UnsafePointer<Float>) -> Double? {
        guard let f = candidate(x) else { run = 0; last = 0; return nil }
        if last > 0, abs(f - last) / last < 0.015 { run += 1 } else { run = 1 }
        last = f
        if run >= need { run = 0; last = 0; return f }
        return nil
    }
}

/// The notches cut so far and which one to use next. Pure bookkeeping, the same on every platform.
struct Notches {
    struct Cut: Equatable { var hz: Double; var dB: Float }
    static let slots = 8
    private(set) var cuts: [Cut?] = Array(repeating: nil, count: Notches.slots)
    private var next = 0
    var list: [Cut] { cuts.compactMap { $0 } }

    /// A howl at `hz`: deepen the notch already near it, or open a new one (the oldest is reused when all are taken).
    /// Returns the slot that changed.
    @discardableResult mutating func add(_ hz: Double) -> Int {
        if let i = cuts.firstIndex(where: { $0.map { abs($0.hz - hz) / hz < 0.03 } ?? false }) {
            cuts[i]!.dB = max(-36, cuts[i]!.dB - 6)
            return i
        }
        let i = cuts.firstIndex(where: { $0 == nil }) ?? next
        if cuts[i] != nil { next = (i + 1) % Notches.slots }
        cuts[i] = Cut(hz: hz, dB: -12)
        return i
    }
    mutating func clear() { cuts = Array(repeating: nil, count: Notches.slots); next = 0 }
}

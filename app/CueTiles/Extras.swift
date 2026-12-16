import SwiftUI
import UIKit
import AVFoundation

func clock1(_ s: Double) -> String {
    let t = max(0, s)
    return "\(Int(t) / 60):" + String(format: "%04.1f", t - Double(Int(t) / 60 * 60))
}

// MARK: emoji entry — a text field that opens straight on the iPad's emoji keyboard
final class EmojiTextField: UITextField {
    override var textInputContextIdentifier: String? { "" }
    override var textInputMode: UITextInputMode? {
        UITextInputMode.activeInputModes.first { $0.primaryLanguage == "emoji" } ?? super.textInputMode
    }
}
struct EmojiField: UIViewRepresentable {
    @Binding var text: String
    func makeUIView(context: Context) -> EmojiTextField {
        let f = EmojiTextField()
        f.font = .systemFont(ofSize: 30)
        f.textAlignment = .center
        f.borderStyle = .roundedRect
        f.autocorrectionType = .no
        f.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        return f
    }
    func updateUIView(_ v: EmojiTextField, context: Context) { if v.text != text { v.text = text } }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    final class Coordinator: NSObject {
        let p: EmojiField
        init(_ p: EmojiField) { self.p = p }
        @objc func changed(_ f: UITextField) {
            // keep the last three characters, so one emoji, a pair, or a short number all fit
            let s = String((f.text ?? "").suffix(3))
            if f.text != s { f.text = s }
            p.text = s
        }
    }
}

// MARK: waveform
func loadPeaks(file: String, bins: Int = 800, done: @escaping ([Float]) -> Void) {
    DispatchQueue.global(qos: .userInitiated).async {
        var out = [Float](repeating: 0, count: bins)
        let url = Store.soundsDir.appendingPathComponent(file)
        if let f = try? AVAudioFile(forReading: url), f.length > 0,
           let buf = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: 65536) {
            let total = Double(f.length)
            var pos = 0.0
            while (try? f.read(into: buf)) != nil, buf.frameLength > 0, let ch = buf.floatChannelData {
                let n = Int(buf.frameLength), p = ch[0]
                var i = 0
                while i < n {
                    let b = min(bins - 1, Int((pos + Double(i)) / total * Double(bins)))
                    let a = abs(p[i]); if a > out[b] { out[b] = a }
                    i += 6
                }
                pos += Double(n)
            }
        }
        DispatchQueue.main.async { done(out) }
    }
}

// MARK: trim editor
struct TrimSheet: View {
    @Binding var tile: Tile
    var player: Player
    let th: Theme
    @Environment(\.dismiss) private var dismiss
    @State private var peaks: [Float] = []
    @State private var dragBase: Double? = nil

    private var dur: Double { max(0.1, tile.duration) }

    var body: some View {
        let c = th.rgb(tile.color).color
        NavigationStack {
            VStack(spacing: 22) {
                GeometryReader { g in
                    let w = g.size.width, h = g.size.height
                    let xs = CGFloat(tile.start / dur) * w, xe = CGFloat(tile.endTime / dur) * w
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 14).fill(Color.black.opacity(0.35))
                        if peaks.isEmpty {
                            ProgressView("Reading the sound…").frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            Canvas { ctx, size in
                                let n = peaks.count, bw = size.width / CGFloat(n)
                                for i in 0..<n {
                                    let x = CGFloat(i) * bw
                                    let inside = x >= xs && x <= xe
                                    let amp = max(1.5, CGFloat(min(1, peaks[i])) * (size.height - 16))
                                    ctx.fill(Path(CGRect(x: x, y: (size.height - amp) / 2, width: max(1, bw - 0.5), height: amp)),
                                             with: .color(inside ? c : Color.white.opacity(0.22)))
                                }
                            }
                        }
                        // playhead while auditioning
                        if let v = player.previewing, v.tileID == tile.id {
                            TimelineView(.periodic(from: .now, by: 0.05)) { _ in
                                Rectangle().fill(.white).frame(width: 2, height: h)
                                    .offset(x: CGFloat((tile.start + v.elapsed) / dur) * w)
                            }
                        }
                        handle(x: xs, h: h, label: "Start", flip: false)
                            .gesture(DragGesture(minimumDistance: 0)
                                .onChanged { d in
                                    if dragBase == nil { dragBase = tile.start }
                                    setStart((dragBase ?? 0) + Double(d.translation.width / w) * dur)
                                }.onEnded { _ in dragBase = nil })
                        handle(x: xe, h: h, label: "End", flip: true)
                            .gesture(DragGesture(minimumDistance: 0)
                                .onChanged { d in
                                    if dragBase == nil { dragBase = tile.endTime }
                                    setEnd((dragBase ?? dur) + Double(d.translation.width / w) * dur)
                                }.onEnded { _ in dragBase = nil })
                    }
                }
                .frame(minHeight: 240, maxHeight: .infinity)
                .padding(.horizontal, 30)

                HStack(alignment: .top) {
                    nudger("Start", clock1(tile.start)) { setStart(tile.start + $0) }
                    Spacer()
                    VStack(spacing: 4) {
                        Text("Plays").font(.system(size: 14)).foregroundStyle(.secondary)
                        Text(clock1(tile.length)).font(.system(size: 30, weight: .bold)).monospacedDigit()
                        Text("of " + clock1(tile.duration)).font(.system(size: 14)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    nudger("End", clock1(tile.endTime)) { setEnd(tile.endTime + $0) }
                }
                .padding(.horizontal, 30)

                HStack(spacing: 14) {
                    Button { player.audition(tile, offset: 0) } label: { Label(Player.choosesDevices ? "Play from start" : "Play from start, out loud", systemImage: "play.fill").lineLimit(1).fixedSize() }
                    Button { player.audition(tile, offset: max(0, tile.length - 3)) } label: { Label("Play the last 3 seconds", systemImage: "forward.end.fill").lineLimit(1).fixedSize() }
                    Button { player.stopPreview() } label: { Label("Stop", systemImage: "stop.fill").lineLimit(1).fixedSize() }
                    Spacer()
                    Button { tile.start = 0; tile.end = 0 } label: { Text("Reset trim").lineLimit(1).fixedSize() }.disabled(!tile.trimmed)
                }
                .buttonStyle(.bordered).controlSize(.large)
                .padding(.horizontal, 30)
            }
            .padding(.top, 20).padding(.bottom, 28)
            .background(Backdrop(th: th).ignoresSafeArea())
            .toolbarBackground(.hidden, for: .navigationBar)
            .navigationTitle("Trim: " + tile.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { player.stopPreview(); player.preloadTile(tile); dismiss() } } }
        }
        .preferredColorScheme(.dark)
        .tint(th.skin == .ios ? Color(hex: 0x7fb0ff) : th.accent)
        .statusBarHidden()
        .onAppear { loadPeaks(file: tile.file) { peaks = $0 } }
        .onDisappear { player.stopPreview() }
    }

    private func setStart(_ t: Double) { tile.start = (min(max(0, t), tile.endTime - 0.1) * 100).rounded() / 100 }
    private func setEnd(_ t: Double) {
        let e = (min(max(tile.start + 0.1, t), dur) * 100).rounded() / 100
        tile.end = e >= dur - 0.01 ? 0 : e
    }

    private func handle(x: CGFloat, h: CGFloat, label: String, flip: Bool) -> some View {
        ZStack(alignment: flip ? .topTrailing : .topLeading) {
            Rectangle().fill(.white).frame(width: 3, height: h).frame(maxWidth: .infinity, alignment: flip ? .trailing : .leading)
            Text(label).font(.system(size: 14, weight: .bold)).foregroundStyle(.black)
                .padding(.horizontal, 10).frame(height: 30).background(Capsule().fill(.white))
                .offset(y: flip ? h - 30 : 0)
        }
        .frame(width: 64, height: h)
        .contentShape(Rectangle().inset(by: -12))
        .offset(x: flip ? x - 64 + 1.5 : x - 1.5)
    }

    private func nudger(_ label: String, _ value: String, _ move: @escaping (Double) -> Void) -> some View {
        VStack(spacing: 8) {
            Text(label).font(.system(size: 14)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 24, weight: .semibold)).monospacedDigit()
            HStack(spacing: 6) {
                ForEach([-1.0, -0.1, 0.1, 1.0], id: \.self) { d in
                    Button { move(d) } label: {
                        Text((d > 0 ? "+" : "−") + (abs(d) < 1 ? "0.1" : "1") + " s")
                            .font(.system(size: 16, weight: .medium)).monospacedDigit()
                            .lineLimit(1).fixedSize().frame(minWidth: 52, minHeight: 30)
                    }
                }
            }.buttonStyle(.bordered)
        }
        .fixedSize()
    }
}

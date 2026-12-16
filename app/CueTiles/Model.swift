import Foundation

let appName = "CueTiles"

enum TileKind: String, Codable { case track, fx }
enum Again: String, Codable { case stop, fade, restart }
enum Badge: String, Codable { case num, emoji, none }
enum Skin: String, Codable, CaseIterable, Identifiable {
    case soft, ios, tron
    var id: String { rawValue }
    var label: String { self == .soft ? "Soft" : self == .ios ? "Old Pad" : "Tron" }
}

struct Tile: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var file: String          // file name inside Documents/Sounds
    var duration: Double      // length of the whole file
    var kind: TileKind = .track
    var color: Int = 0
    var volume: Double = 1    // 0...1.5
    var loop = false
    var again: Again = .stop
    var fadeIn: Double = 0
    var fadeOut: Double = 0
    var badge: Badge = .num
    var emoji = "🎵"
    var pos: Int = 0          // cell index, row-major
    var start: Double = 0     // trim: seconds cut from the beginning
    var end: Double = 0       // trim: where playback ends, 0 = end of file
    var key: Int? = nil       // a key set by hand: its HID usage (physical position), used when the deck's keys are set by hand

    var endTime: Double { end > 0 ? min(end, duration) : duration }
    /// What actually plays, after trimming.
    var length: Double { max(0.05, endTime - start) }
    var trimmed: Bool { start > 0.001 || (end > 0 && end < duration - 0.001) }
}

struct Board: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var cols = 6
    var rows = 4
    var tiles: [Tile] = []
    var enabled = true        // shown in the top bar
    var autoplay = false      // play through: when a track ends the next one on the deck starts, round and round
    var keysByHand = false    // false: the keyboard follows the grid; true: only tiles with a key set by hand respond

    var cells: Int { cols * rows }
    func tile(at p: Int) -> Tile? { tiles.first { $0.pos == p } }
    func firstFree() -> Int? { (0..<cells).first { tile(at: $0) == nil } }
    /// 1-based number of a tile in reading order
    func number(of id: UUID) -> Int {
        (tiles.sorted { $0.pos < $1.pos }.firstIndex { $0.id == id } ?? 0) + 1
    }
}

/// A named selection of decks that can be switched on in one tap.
struct DeckSet: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var boards: [UUID]
}

struct Library: Codable {
    var boards: [Board]
    var skin: Skin = .soft
    var xfOn = true
    var xfSec = 3.0
    var master = 0.85
    var sets: [DeckSet] = []
    var seeded: [String] = []  // bundled starter files already offered, so they are never re-added
    // sound: outputs (buses), the mixer and the mic
    var outputs: [Output] = Output.defaults
    var sends: [Send] = Send.defaults(for: Output.defaults)
    var micLevel = 0.8
    var micDeviceUID: String? = nil   // nil = the system's input (Mac only)
    var duckOn = false
    var duckAmount: DuckAmount = .little
    /// Set only on a playback surface's library shown on a control surface. Such a library is never saved;
    /// never read from library.json either (it is not decoded).
    var remoteOf: String? = nil

    /// This device's own sound settings (outputs, mixer, mic), taken from another library.
    mutating func takeSound(from l: Library) {
        outputs = l.outputs; sends = l.sends; micLevel = l.micLevel; micDeviceUID = l.micDeviceUID
        duckOn = l.duckOn; duckAmount = l.duckAmount
    }
}

// MARK: sound model

/// Where a sound comes from, as far as the mixer is concerned.
enum Source: String, Codable, CaseIterable, Identifiable {
    case tracks, effects, mic, previews
    var id: String { rawValue }
    var label: String {
        switch self { case .tracks: "Tracks"; case .effects: "Effects"; case .mic: "Mic"; case .previews: "Previews" }
    }
}

enum DuckAmount: String, Codable, CaseIterable, Identifiable {
    case little, lot
    var id: String { rawValue }
    var label: String { self == .little ? "A little" : "A lot" }
    var dB: Double { self == .little ? -6 : -14 }
}

/// An output is a named direction ("bus"), not a device. Hall and Preview always exist.
struct Output: Identifiable, Codable, Equatable {
    enum Fixed: String, Codable { case hall, preview }
    static let hallID = UUID(uuidString: "00000000-0000-0000-0000-00000000A11A")!
    static let previewID = UUID(uuidString: "00000000-0000-0000-0000-00000000B22B")!
    /// Special device values.
    static let toFile = "@file"
    static let nowhere = "@nowhere"
    /// Special fallback value.
    static let stopAndTell = "@stop"

    var id = UUID()
    var name: String
    var fixed: Fixed? = nil
    var deviceUID: String? = nil     // nil = the system's output; or toFile, nowhere, or a device UID
    var deviceName: String? = nil    // remembered so a missing device can still be named
    var fallback: String = Output.stopAndTell   // stopAndTell, nowhere, or a device UID
    var fallbackName: String? = nil
    var level = 1.0

    static var defaults: [Output] {
        [Output(id: hallID, name: "Hall", fixed: .hall), Output(id: previewID, name: "Preview", fixed: .preview)]
    }
}

/// One cell of the mixer: how much of a source goes into an output.
struct Send: Codable, Equatable {
    var source: Source
    var output: UUID
    var on: Bool
    var level: Double

    /// Hall carries tracks, effects and the mic; Preview carries previews; any other output carries nothing.
    static func initial(_ s: Source, _ o: Output) -> Send {
        let on = (o.fixed == .hall && s != .previews) || (o.fixed == .preview && s == .previews)
        return Send(source: s, output: o.id, on: on, level: on ? 1 : 0.8)
    }
    static func defaults(for outs: [Output]) -> [Send] { outs.flatMap { o in Source.allCases.map { initial($0, o) } } }
}

/// Everything the audio side needs from the library.
struct SoundSetup: Equatable {
    var outputs: [Output]
    var sends: [Send]
    var master: Double
    var micLevel: Double
    var micDeviceUID: String?
    var duckOn: Bool
    var duckAmount: DuckAmount

    func send(_ s: Source, _ o: UUID) -> Send? { sends.first { $0.source == s && $0.output == o } }
    /// Effective send level, 0 when switched off.
    func level(_ s: Source, _ o: UUID) -> Double { guard let x = send(s, o), x.on else { return 0 }; return x.level }
}

extension Library {
    var sound: SoundSetup {
        SoundSetup(outputs: outputs, sends: sends, master: master, micLevel: micLevel, micDeviceUID: micDeviceUID, duckOn: duckOn, duckAmount: duckAmount)
    }
    /// Hall and Preview always exist, every (source, output) pair has a send, and no send points at a removed output.
    mutating func normalizeSound() {
        if !outputs.contains(where: { $0.fixed == .hall }) { outputs.insert(Output.defaults[0], at: 0) }
        if !outputs.contains(where: { $0.fixed == .preview }) {
            let i = (outputs.firstIndex { $0.fixed == .hall } ?? -1) + 1
            outputs.insert(Output.defaults[1], at: i)
        }
        sends.removeAll { s in !outputs.contains { $0.id == s.output } }
        for o in outputs { for s in Source.allCases where !sends.contains(where: { $0.source == s && $0.output == o.id }) {
            sends.append(Send.initial(s, o))
        } }
    }
    func send(_ s: Source, _ o: UUID) -> Send { sends.first { $0.source == s && $0.output == o } ?? Send(source: s, output: o, on: false, level: 0.8) }
    mutating func setSend(_ s: Source, _ o: UUID, on: Bool? = nil, level: Double? = nil) {
        if let i = sends.firstIndex(where: { $0.source == s && $0.output == o }) {
            if let on { sends[i].on = on }
            if let level { sends[i].level = level }
        } else {
            sends.append(Send(source: s, output: o, on: on ?? false, level: level ?? 0.8))
        }
    }
    mutating func addOutput() -> UUID {
        var n = outputs.count - 1
        var name = "Output \(n)"
        while outputs.contains(where: { $0.name == name }) { n += 1; name = "Output \(n)" }
        let o = Output(name: name, level: 0.8)
        outputs.append(o)
        sends += Source.allCases.map { Send.initial($0, o) }
        return o.id
    }
    mutating func removeOutput(_ id: UUID) {
        guard let o = outputs.first(where: { $0.id == id }), o.fixed == nil else { return }
        outputs.removeAll { $0.id == id }
        sends.removeAll { $0.output == id }
    }
}

extension Output {
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        self.init(name: try c.decodeIfPresent(String.self, forKey: .name) ?? "Output")
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        fixed = try c.decodeIfPresent(Fixed.self, forKey: .fixed)
        deviceUID = try c.decodeIfPresent(String.self, forKey: .deviceUID)
        deviceName = try c.decodeIfPresent(String.self, forKey: .deviceName)
        fallback = try c.decodeIfPresent(String.self, forKey: .fallback) ?? Output.stopAndTell
        fallbackName = try c.decodeIfPresent(String.self, forKey: .fallbackName)
        level = try c.decodeIfPresent(Double.self, forKey: .level) ?? 1
    }
}
extension Send {
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        self.init(source: try c.decode(Source.self, forKey: .source), output: try c.decode(UUID.self, forKey: .output),
                  on: try c.decodeIfPresent(Bool.self, forKey: .on) ?? false, level: try c.decodeIfPresent(Double.self, forKey: .level) ?? 0.8)
    }
}

// Tolerant decoding: a library saved by an older build still loads after fields are added.
extension Tile {
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        self.init(title: try c.decode(String.self, forKey: .title), file: try c.decode(String.self, forKey: .file),
                  duration: try c.decode(Double.self, forKey: .duration))
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        kind = try c.decodeIfPresent(TileKind.self, forKey: .kind) ?? .track
        color = try c.decodeIfPresent(Int.self, forKey: .color) ?? 0
        volume = try c.decodeIfPresent(Double.self, forKey: .volume) ?? 1
        loop = try c.decodeIfPresent(Bool.self, forKey: .loop) ?? false
        again = try c.decodeIfPresent(Again.self, forKey: .again) ?? .stop
        fadeIn = try c.decodeIfPresent(Double.self, forKey: .fadeIn) ?? 0
        fadeOut = try c.decodeIfPresent(Double.self, forKey: .fadeOut) ?? 0
        badge = try c.decodeIfPresent(Badge.self, forKey: .badge) ?? .num
        emoji = try c.decodeIfPresent(String.self, forKey: .emoji) ?? "🎵"
        pos = try c.decodeIfPresent(Int.self, forKey: .pos) ?? 0
        start = try c.decodeIfPresent(Double.self, forKey: .start) ?? 0
        end = try c.decodeIfPresent(Double.self, forKey: .end) ?? 0
        key = try c.decodeIfPresent(Int.self, forKey: .key)
    }
}
extension Board {
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        self.init(name: try c.decode(String.self, forKey: .name))
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        cols = try c.decodeIfPresent(Int.self, forKey: .cols) ?? 6
        rows = try c.decodeIfPresent(Int.self, forKey: .rows) ?? 4
        tiles = try c.decodeIfPresent([Tile].self, forKey: .tiles) ?? []
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        autoplay = try c.decodeIfPresent(Bool.self, forKey: .autoplay) ?? false
        keysByHand = try c.decodeIfPresent(Bool.self, forKey: .keysByHand) ?? false
    }
}
extension Library {
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        self.init(boards: try c.decode([Board].self, forKey: .boards))
        skin = try c.decodeIfPresent(Skin.self, forKey: .skin) ?? .soft
        xfOn = try c.decodeIfPresent(Bool.self, forKey: .xfOn) ?? true
        xfSec = try c.decodeIfPresent(Double.self, forKey: .xfSec) ?? 3
        master = try c.decodeIfPresent(Double.self, forKey: .master) ?? 0.85
        sets = try c.decodeIfPresent([DeckSet].self, forKey: .sets) ?? []
        seeded = try c.decodeIfPresent([String].self, forKey: .seeded) ?? []
        // a library saved before outputs existed gets Hall and Preview with the default sends, on the system output
        outputs = (try? c.decodeIfPresent([Output].self, forKey: .outputs)) ?? Output.defaults
        sends = (try? c.decodeIfPresent([Send].self, forKey: .sends)) ?? []
        micLevel = try c.decodeIfPresent(Double.self, forKey: .micLevel) ?? 0.8
        micDeviceUID = try c.decodeIfPresent(String.self, forKey: .micDeviceUID)
        duckOn = try c.decodeIfPresent(Bool.self, forKey: .duckOn) ?? false
        duckAmount = (try? c.decodeIfPresent(DuckAmount.self, forKey: .duckAmount)) ?? .little
        normalizeSound()
    }
}

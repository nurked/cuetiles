import Foundation
import UIKit
import CryptoKit
import Network
import Security

// Linking one install (a control surface) to another (the playback surface). The wire format is written down in
// PROTOCOL.md next to the app; keep the two in step.

enum Link {
    static let version = 1
    static let serviceType = "_cuetiles._tcp"
    static let firstPort: UInt16 = 7400
    static let lastPort: UInt16 = 7410
    /// The largest message a playback surface accepts from a client.
    static let maxIncoming = 65_536
    /// The largest message a control surface accepts (a snapshot of a big library).
    static let maxSnapshot = 16 * 1024 * 1024
    static let maxPeers = 16

    private static let ud = UserDefaults.standard

    static var support: URL {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    /// linked.json (devices linked to this playback surface), hashes.json, the last snapshot seen as a control surface.
    static var linkDir: URL {
        let u = support.appendingPathComponent("Link", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    /// Copies of a playback surface's sounds, kept for preview: Remote/<surface id>/<sha256>.<ext>. Never backed up.
    static let remoteDir: URL = support.appendingPathComponent("Remote", isDirectory: true)
    /// Make the folder for one surface's copies, with the whole Remote folder kept out of backups.
    static func prepareRemote(_ surface: String) {
        let fm = FileManager.default
        if !fm.fileExists(atPath: remoteDir.path) {
            try? fm.createDirectory(at: remoteDir, withIntermediateDirectories: true)
            var u = remoteDir, v = URLResourceValues()
            v.isExcludedFromBackup = true
            try? u.setResourceValues(v)
        }
        try? fm.createDirectory(at: remoteDir.appendingPathComponent(surface, isDirectory: true), withIntermediateDirectories: true)
    }

    /// This install's own id, the same whether it serves or controls.
    static var installID: String {
        if let s = ud.string(forKey: "installID") { return s }
        let s = UUID().uuidString
        ud.set(s, forKey: "installID")
        return s
    }
    /// The name other devices see. Kept per device.
    static var deviceName: String {
        get {
            let s = ud.string(forKey: "deviceName")?.trimmingCharacters(in: .whitespaces) ?? ""
            return s.isEmpty ? defaultName : s
        }
        set { ud.set(String(newValue.prefix(60)), forKey: "deviceName") }
    }
    #if targetEnvironment(macCatalyst)
    /// The name from System Settings, Sharing. The call is hidden from Mac Catalyst headers, so it is looked up by name.
    static func computerName() -> String? {
        typealias Fn = @convention(c) (CFAllocator?, UnsafeMutablePointer<CFStringEncoding>?) -> Unmanaged<CFString>?
        guard let lib = dlopen("/System/Library/Frameworks/SystemConfiguration.framework/SystemConfiguration", RTLD_NOW),
              let sym = dlsym(lib, "SCDynamicStoreCopyComputerName") else { return nil }
        let n = unsafeBitCast(sym, to: Fn.self)(nil, nil)?.takeRetainedValue() as String?
        return n.flatMap { $0.isEmpty ? nil : $0 }
    }
    #endif
    static var defaultName: String {
        #if targetEnvironment(macCatalyst)
        // The computer's own name. Not ProcessInfo.hostName: that asks the network, and on some networks the
        // answer is the internet provider's name for this address.
        var h = Link.computerName() ?? ""
        if h.isEmpty, !["mac", "ipad", "iphone"].contains(UIDevice.current.name.lowercased()) { h = UIDevice.current.name }
        if h.isEmpty {
            var buf = [CChar](repeating: 0, count: 256)
            if gethostname(&buf, 255) == 0 { h = String(cString: buf) }
            if let dot = h.firstIndex(of: ".") { h = String(h[..<dot]) }
        }
        h = h.replacingOccurrences(of: "-", with: " ")
        return h.isEmpty || h == "localhost" ? "Mac" : h
        #else
        return UIDevice.current.name
        #endif
    }
    static var kind: String {
        #if targetEnvironment(macCatalyst)
        return "mac"
        #else
        return UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
        #endif
    }
    /// "this Mac", "this iPad", "this iPhone"
    static var here: String { kind == "mac" ? "this Mac" : kind == "ipad" ? "this iPad" : "this iPhone" }
    static func kindLabel(_ k: String) -> String {
        switch k { case "mac": "Mac"; case "ipad": "iPad"; case "iphone": "iPhone"; case "browser": "A browser"; default: "A device" }
    }

    /// The host name for the browser page address: the Bonjour (.local) name of this machine.
    static var localHost: String {
        #if targetEnvironment(macCatalyst)
        // The Mac's own .local name. Not ProcessInfo.hostName: on some networks that is the internet provider's name.
        typealias Fn = @convention(c) (OpaquePointer?) -> Unmanaged<CFString>?
        if let lib = dlopen("/System/Library/Frameworks/SystemConfiguration.framework/SystemConfiguration", RTLD_NOW),
           let sym = dlsym(lib, "SCDynamicStoreCopyLocalHostName"),
           let n = unsafeBitCast(sym, to: Fn.self)(nil)?.takeRetainedValue() as String?, !n.isEmpty {
            return n.lowercased() + ".local"
        }
        #endif
        var h = ProcessInfo.processInfo.hostName.lowercased()
        if h.isEmpty { h = "localhost" }
        if !h.contains(".") { h += ".local" }
        return h
    }

    static func json(_ o: [String: Any]) -> Data? {
        guard JSONSerialization.isValidJSONObject(o) else { return nil }
        return try? JSONSerialization.data(withJSONObject: o)
    }
    static func parse(_ d: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
    }
    static func randomHex(_ bytes: Int) -> String {
        var b = [UInt8](repeating: 0, count: bytes)
        if SecRandomCopyBytes(kSecRandomDefault, bytes, &b) != errSecSuccess { for i in b.indices { b[i] = UInt8.random(in: 0...255) } }
        return b.map { String(format: "%02x", $0) }.joined()
    }
    static func randomCode() -> String {
        var g = SystemRandomNumberGenerator()
        return String(format: "%06d", Int.random(in: 0...999_999, using: &g))
    }
    static func isSHA(_ s: String) -> Bool {
        s.count == 64 && s.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
    /// A file extension safe to use in a file name: letters and digits only, at most 8.
    static func safeExt(_ e: String) -> String {
        let s = String(e.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(8))
        return s.isEmpty ? "bin" : s
    }
    static func mime(_ ext: String) -> String {
        switch ext.lowercased() {
        case "aac": "audio/aac"
        case "m4a", "mp4": "audio/mp4"
        case "mp3": "audio/mpeg"
        case "wav": "audio/wav"
        case "aif", "aiff": "audio/aiff"
        case "caf": "audio/x-caf"
        case "flac": "audio/flac"
        case "ogg": "audio/ogg"
        default: "application/octet-stream"
        }
    }
    /// "today", "yesterday", "3 days ago"
    static func lastSeen(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "today" }
        if cal.isDateInYesterday(d) { return "yesterday" }
        let n = cal.dateComponents([.day], from: cal.startOfDay(for: d), to: cal.startOfDay(for: Date())).day ?? 0
        if n < 14 { return "\(n) days ago" }
        return d.formatted(date: .abbreviated, time: .omitted)
    }
    static func bytes(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }
}

/// How a link runs: the interface its connection uses.
enum Via: String, Equatable {
    case cable, wifi, unknown
    var label: String { self == .cable ? "By cable" : self == .wifi ? "By Wi-Fi" : "Linked" }

    static func of(_ path: NWPath?) -> Via {
        guard let p = path else { return .unknown }
        let used = p.availableInterfaces.first { p.usesInterfaceType($0.type) }
        if let n = used?.name, n.hasPrefix("awdl") || n.hasPrefix("llw") { return .wifi }     // direct Wi-Fi
        if p.usesInterfaceType(.wifi) || p.usesInterfaceType(.cellular) { return .wifi }
        if p.usesInterfaceType(.wiredEthernet) || p.usesInterfaceType(.other) { return .cable }
        return .unknown
    }
    static func of(_ interfaces: [NWInterface]) -> Via {
        if interfaces.contains(where: { $0.type == .wifi || $0.name.hasPrefix("awdl") }) { return .wifi }
        if interfaces.contains(where: { $0.type == .wiredEthernet || $0.type == .other }) { return .cable }
        return .unknown
    }
}

// MARK: the library on the wire

struct WireFile: Codable, Equatable, Hashable {
    var sha256: String
    var bytes: Int64
    var ext: String
}

struct WireTile: Codable {
    var id: UUID
    var title: String
    var pos: Int
    var color: Int
    var kind: String          // "track" | "effect"
    var badge: String         // "num" | "emoji" | "none"
    var emoji: String
    var key: Int?
    var duration: Double
    var start: Double
    var end: Double
    var volume: Double
    var loop: Bool
    var fadeIn: Double
    var fadeOut: Double
    var again: String         // "stop" | "fade" | "restart"
    var file: WireFile?
}

struct WireDeck: Codable {
    var id: UUID
    var name: String
    var cols: Int
    var rows: Int
    var enabled: Bool
    var playThrough: Bool
    var keysByHand: Bool
    var tiles: [WireTile]
}

struct WireCrossfade: Codable { var on: Bool; var seconds: Double }

struct WireLibrary: Codable {
    var decks: [WireDeck]
    var skin: String
    var master: Double
    var crossfade: WireCrossfade
}

extension Library {
    /// The library as a snapshot; `files` maps a tile's file name to its identity.
    func wire(files: [String: WireFile]) -> WireLibrary {
        WireLibrary(
            decks: boards.map { b in
                WireDeck(id: b.id, name: b.name, cols: b.cols, rows: b.rows, enabled: b.enabled, playThrough: b.autoplay, keysByHand: b.keysByHand,
                         tiles: b.tiles.map { t in
                    WireTile(id: t.id, title: t.title, pos: t.pos, color: t.color, kind: t.kind == .fx ? "effect" : "track",
                             badge: t.badge.rawValue, emoji: t.emoji, key: t.key, duration: t.duration, start: t.start, end: t.end,
                             volume: t.volume, loop: t.loop, fadeIn: t.fadeIn, fadeOut: t.fadeOut, again: t.again.rawValue, file: files[t.file])
                })
            },
            skin: skin.rawValue, master: master, crossfade: WireCrossfade(on: xfOn, seconds: xfSec))
    }

    /// A playback surface's library as this device shows it. A tile's `file` becomes the full path of its local copy
    /// (which may not exist yet), or "" when the surface sent no file for it.
    init(wire w: WireLibrary, path: (WireFile) -> String, surface: String) {
        self.init(boards: w.decks.map { d in
            var b = Board(name: d.name, cols: max(1, min(12, d.cols)), rows: max(1, min(12, d.rows)))
            b.id = d.id; b.enabled = d.enabled; b.autoplay = d.playThrough; b.keysByHand = d.keysByHand
            b.tiles = d.tiles.map { x in
                var t = Tile(title: x.title, file: x.file.map(path) ?? "", duration: max(0, x.duration))
                t.id = x.id; t.pos = x.pos; t.color = x.color; t.kind = x.kind == "effect" ? .fx : .track
                t.badge = Badge(rawValue: x.badge) ?? .num; t.emoji = x.emoji; t.key = x.key
                t.start = x.start; t.end = x.end; t.volume = max(0, min(1.5, x.volume)); t.loop = x.loop
                t.fadeIn = x.fadeIn; t.fadeOut = x.fadeOut; t.again = Again(rawValue: x.again) ?? .stop
                return t
            }
            return b
        })
        skin = Skin(rawValue: w.skin) ?? .soft
        master = max(0, min(1, w.master))
        xfOn = w.crossfade.on; xfSec = w.crossfade.seconds
        remoteOf = surface
    }
}

// MARK: file identity

/// SHA-256 of each sound file, computed off the main thread and remembered by name, size and modification date
/// (in Application Support/Link/hashes.json), so a file is hashed once, not at every launch.
final class FileHasher {
    static let shared = FileHasher()
    struct Entry: Codable { var size: Int64; var mtime: Double; var sha: String }

    private var cache: [String: Entry] = [:]          // main thread only
    private var busy = false
    private var waiting: [() -> Void] = []
    private let q = DispatchQueue(label: "cuetiles.hash", qos: .utility)
    private var url: URL { Link.linkDir.appendingPathComponent("hashes.json") }

    private init() {
        if let d = try? Data(contentsOf: url), let c = try? JSONDecoder().decode([String: Entry].self, from: d) { cache = c }
    }

    private static func stat(_ u: URL) -> (Int64, Double)? {
        guard let a = try? FileManager.default.attributesOfItem(atPath: u.path) else { return nil }
        let size = (a[.size] as? NSNumber)?.int64Value ?? 0
        let m = (a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        return (size, m)
    }

    /// Identities of the named files in Sounds that are known now. Files not hashed yet are hashed in the
    /// background, and `later` is called on the main thread once they are.
    func files(_ names: Set<String>, later: @escaping () -> Void) -> [String: WireFile] {
        var out: [String: WireFile] = [:], todo: [(String, URL, Int64, Double)] = []
        for n in names where !n.isEmpty && !n.hasPrefix("/") {
            let u = Store.soundURL(n)
            guard let (size, m) = FileHasher.stat(u) else { continue }
            if let e = cache[n], e.size == size, e.mtime == m {
                if !e.sha.isEmpty { out[n] = WireFile(sha256: e.sha, bytes: size, ext: Link.safeExt(u.pathExtension)) }   // "" = unreadable, not tried again
            }
            else { todo.append((n, u, size, m)) }
        }
        guard !todo.isEmpty else { return out }
        waiting.append(later)
        if !busy {
            busy = true
            q.async { [weak self] in
                var got: [String: Entry] = [:]
                for (n, u, size, m) in todo { got[n] = Entry(size: size, mtime: m, sha: FileHasher.sha256(of: u) ?? "") }
                DispatchQueue.main.async {
                    guard let self else { return }
                    for (k, v) in got { self.cache[k] = v }
                    // forget files that are gone, so the cache does not grow for ever
                    self.cache = self.cache.filter { FileManager.default.fileExists(atPath: Store.soundURL($0.key).path) }
                    if let d = try? JSONEncoder().encode(self.cache) { try? d.write(to: self.url, options: .atomic) }
                    self.busy = false
                    let w = self.waiting; self.waiting = []
                    for f in w { f() }
                }
            }
        }
        return out
    }

    /// Reads the file in 1 MB pieces; never loads it whole.
    static func sha256(of url: URL) -> String? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        var hasher = SHA256()
        while true {
            let more: Bool = autoreleasepool {
                guard let d = try? h.read(upToCount: 1 << 20), !d.isEmpty else { return false }
                hasher.update(data: d)
                return true
            }
            if !more { break }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

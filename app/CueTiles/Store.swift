import Foundation
import Observation
import AVFoundation
import UIKit

enum ImportMode { case add(Int?), replace(UUID) }

@Observable final class Store {
    var lib: Library { didSet { scheduleSave(); onLibChange?() } }
    /// While this device is a control surface, `lib` holds the playback surface's library and this device's own
    /// library waits here untouched. Only this one (with the sound settings from `lib`) is ever saved.
    private(set) var localLib: Library?
    @ObservationIgnored private var localCur = 0
    var showingRemote: Bool { localLib != nil }
    /// Called after every change of `lib` (the playback-surface server sends a new snapshot).
    @ObservationIgnored var onLibChange: (() -> Void)?
    var cur = 0
    var editing = false
    var selected: UUID?
    var showImporter = false
    var importMode: ImportMode = .add(nil)
    var notice: String?
    /// Files are being copied in ("Importing 3 files"); shown as a line on the playing screen.
    var busy: String?
    var showSettings = false
    /// "Assign keys on this deck": a tile is picked, the next key pressed becomes its key.
    var assigning = false
    var assignSel: UUID?
    /// A tile's Edit panel is waiting for a key press for this tile.
    var keyWait: UUID?

    @ObservationIgnored private var saveWork: DispatchWorkItem?

    static let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    static let soundsDir = docs.appendingPathComponent("Sounds", isDirectory: true)
    static let libURL = docs.appendingPathComponent("library.json")

    init() {
        try? FileManager.default.createDirectory(at: Store.soundsDir, withIntermediateDirectories: true)
        if let d = try? Data(contentsOf: Store.libURL), let l = try? JSONDecoder().decode(Library.self, from: d), !l.boards.isEmpty {
            lib = l
            if lib.seeded.isEmpty {   // library from the first build: the starter tracks are already in place
                lib.seeded = Store.bundled().map { $0.lastPathComponent }.filter { !$0.hasPrefix("sfx-") && FileManager.default.fileExists(atPath: Store.soundsDir.appendingPathComponent($0).path) }
            }
        } else {
            // A library file that is there but cannot be read is never overwritten silently: keep a copy first.
            if FileManager.default.fileExists(atPath: Store.libURL.path) {
                let keep = Store.docs.appendingPathComponent("library-not-read-\(Int(Date().timeIntervalSince1970)).json")
                try? FileManager.default.copyItem(at: Store.libURL, to: keep)
            }
            lib = Store.seed()
        }
        syncBundled()
        fixCur()
        save()
        NotificationCenter.default.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: nil) { [weak self] _ in self?.save() }
        if Instance.replacedAnother { notice = "Another copy of \(appName) was open on \(Link.here). It has been closed, so only this one runs." }
    }

    // MARK: decks that are switched on
    var visible: [Int] { lib.boards.indices.filter { lib.boards[$0].enabled } }
    func fixCur() {
        if lib.boards.isEmpty { lib.boards.append(Board(name: "Deck 1")) }
        if !lib.boards.contains(where: { $0.enabled }) { lib.boards[0].enabled = true }
        if cur >= lib.boards.count || !lib.boards[cur].enabled { cur = visible.first ?? 0; selected = nil }
    }
    func useSet(_ s: DeckSet) {
        for i in lib.boards.indices { lib.boards[i].enabled = s.boards.contains(lib.boards[i].id) }
        fixCur()
    }
    func saveSet(_ name: String) {
        lib.sets.append(DeckSet(name: name, boards: lib.boards.filter { $0.enabled }.map { $0.id }))
    }
    func moveBoards(from: IndexSet, to: Int) {
        let id = lib.boards[min(cur, lib.boards.count - 1)].id
        lib.boards.move(fromOffsets: from, toOffset: to)
        cur = lib.boards.firstIndex { $0.id == id } ?? 0
    }

    // MARK: sounds that ship inside the app
    static func bundled() -> [URL] {
        var urls: [URL] = []
        for ext in ["aac", "m4a", "mp3", "wav"] { urls += Bundle.main.urls(forResourcesWithExtension: ext, subdirectory: nil) ?? [] }
        return urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }
    private static func emoji(for title: String) -> String {
        let t = title.lowercased()
        let map: [(String, String)] = [("trombone", "🎺"), ("wow", "😮"), ("ooh", "😮"), ("applause", "👏"), ("cheer", "🙌"), ("clap", "👏"), ("drum", "🥁"), ("rimshot", "🥁"),
            ("blower", "🥳"), ("ta-da", "🎉"), ("tada", "🎉"), ("fanfare", "🎉"), ("horn", "📣"), ("boing", "🤸"), ("fart", "💨"), ("whistle", "🎢"), ("slip", "🍌"), ("scratch", "💿"),
            ("cricket", "🦗"), ("laugh", "😂"), ("bell", "🔔"), ("magic", "✨")]
        return map.first { t.contains($0.0) }?.1 ?? "🔊"
    }
    /// Bundled sounds that this library has never seen land on the "Demo music" deck (tracks) or the "Effects" deck (files named sfx-…).
    private func syncBundled() {
        let fresh = Store.bundled().filter { !lib.seeded.contains($0.lastPathComponent) }
        guard !fresh.isEmpty else { return }
        let firstRun = lib.boards.isEmpty
        func deck(_ name: String, _ cols: Int, _ rows: Int) -> Int {
            if let i = lib.boards.firstIndex(where: { $0.name == name }) { return i }
            var b = Board(name: name, cols: cols, rows: rows)
            b.enabled = firstRun || name == "Effects"      // an existing library does not get a demo deck pushed into its top bar
            lib.boards.append(b)
            return lib.boards.count - 1
        }
        for u in fresh {
            let name = u.lastPathComponent
            let dst = Store.soundsDir.appendingPathComponent(name)
            if !FileManager.default.fileExists(atPath: dst.path) { try? FileManager.default.copyItem(at: u, to: dst) }
            guard FileManager.default.fileExists(atPath: dst.path) else { continue }      // not copied (disk full): try again next launch
            lib.seeded.append(name)
            guard let d = Store.duration(of: dst) else { continue }
            let fx = name.hasPrefix("sfx-")
            let bi = fx ? deck("Effects", 5, 4) : deck("Demo music", 4, 3)
            if lib.boards[bi].firstFree() == nil, lib.boards[bi].rows < 6 { lib.boards[bi].rows += 1 }
            guard let p = lib.boards[bi].firstFree() else { continue }
            var title = u.deletingPathExtension().lastPathComponent
            if fx { title = String(title.dropFirst(4)) }
            var t = Tile(title: title, file: name, duration: d)
            if fx { t.kind = .fx; t.again = .restart; t.badge = .emoji; t.emoji = Store.emoji(for: title) }
            t.color = lib.boards[bi].tiles.count % 8; t.pos = p
            lib.boards[bi].tiles.append(t)
        }
        if firstRun {
            lib.boards.sort { ($0.name == "Demo music" ? 0 : 1) < ($1.name == "Demo music" ? 0 : 1) }
            lib.sets = [DeckSet(name: "Demo", boards: lib.boards.map { $0.id })]
        }
    }

    // MARK: persistence
    private func scheduleSave() {
        saveWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.save() }
        saveWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: w)
    }
    func save() {
        // what goes to library.json: this device's own library, never a playback surface's
        var l: Library
        if let own = localLib { l = own; l.takeSound(from: lib) } else { l = lib }
        guard l.remoteOf == nil else { return }
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted]
        if let d = try? enc.encode(l) { try? d.write(to: Store.libURL, options: .atomic) }
    }

    // MARK: a playback surface's library, shown on this control surface
    /// Show a playback surface's library (a fresh snapshot). The first time, this device's own library is set aside.
    func showRemote(_ r: Library) {
        let keep: UUID? = localLib != nil && cur < lib.boards.count ? lib.boards[cur].id : nil
        if localLib == nil {
            localLib = lib; localCur = cur
            editing = false; selected = nil; keyWait = nil; assigning = false; assignSel = nil
        }
        var l = r
        l.takeSound(from: lib)          // this device's outputs and mixer still drive its preview
        lib = l
        cur = keep.flatMap { id in lib.boards.firstIndex { $0.id == id } } ?? (visible.first ?? 0)
        fixCur()
    }
    /// Back to this device's own library, as it was, with any change to its sound settings kept.
    func showLocal() {
        guard var l = localLib else { return }
        l.takeSound(from: lib)
        localLib = nil
        assigning = false; assignSel = nil; keyWait = nil; selected = nil
        lib = l
        cur = localCur
        fixCur()
        save()
    }
    /// A tile's sound file: a name inside Documents/Sounds, or the full path of a copy from a playback surface.
    static func soundURL(_ file: String) -> URL {
        file.hasPrefix("/") ? URL(fileURLWithPath: file) : soundsDir.appendingPathComponent(file)
    }

    // MARK: lookups
    var board: Board { lib.boards[min(cur, lib.boards.count - 1)] }
    var selectedIndex: (Int, Int)? {
        guard let id = selected, cur < lib.boards.count,
              let ti = lib.boards[cur].tiles.firstIndex(where: { $0.id == id }) else { return nil }
        return (cur, ti)
    }

    // MARK: grid
    /// Move a tile to a cell; if the cell is taken the two tiles swap.
    func place(_ id: UUID, at p: Int) {
        guard let i = lib.boards[cur].tiles.firstIndex(where: { $0.id == id }) else { return }
        let old = lib.boards[cur].tiles[i].pos
        if old == p { return }
        if let j = lib.boards[cur].tiles.firstIndex(where: { $0.pos == p }) { lib.boards[cur].tiles[j].pos = old }
        lib.boards[cur].tiles[i].pos = p
    }

    func setGrid(cols: Int, rows: Int) {
        var b = lib.boards[cur]
        if b.tiles.count > cols * rows {
            notice = "This deck has \(b.tiles.count) tiles, and a \(cols) × \(rows) grid only holds \(cols * rows). Remove some tiles first."
            return
        }
        var taken = Set<Int>(), late: [Int] = []
        for i in b.tiles.indices.sorted(by: { b.tiles[$0].pos < b.tiles[$1].pos }) {
            let r = b.tiles[i].pos / b.cols, k = b.tiles[i].pos % b.cols, p = r * cols + k
            if r < rows && k < cols && !taken.contains(p) { b.tiles[i].pos = p; taken.insert(p) } else { late.append(i) }
        }
        for i in late { var p = 0; while taken.contains(p) { p += 1 }; b.tiles[i].pos = p; taken.insert(p) }
        b.cols = cols; b.rows = rows
        lib.boards[cur] = b
    }

    /// Move a tile to another deck; it lands in the first free cell there.
    func moveTile(_ id: UUID, toBoard j: Int) {
        guard j >= 0, j < lib.boards.count,
              let bi = lib.boards.firstIndex(where: { $0.tiles.contains { $0.id == id } }), bi != j,
              let ti = lib.boards[bi].tiles.firstIndex(where: { $0.id == id }) else { return }
        if lib.boards[j].firstFree() == nil, lib.boards[j].rows < 6 { lib.boards[j].rows += 1 }
        guard let p = lib.boards[j].firstFree() else {
            notice = "\"\(lib.boards[j].name)\" is full. Free a cell there or make its grid bigger first."
            return
        }
        var t = lib.boards[bi].tiles.remove(at: ti)
        t.pos = p
        lib.boards[j].tiles.append(t)
        if selected == id { selected = nil }
    }

    // MARK: play-through decks
    /// How early the next tile should start for a tile tapped on its deck (0 = the deck does not play through).
    func autoLead(for t: Tile, in b: Board) -> Double {
        guard b.autoplay, t.kind == .track, !t.loop else { return 0 }
        return lib.xfOn ? lib.xfSec : 0.05
    }
    /// The track that follows `id` on its deck, in reading order, wrapping round to the first.
    func autoNext(after id: UUID) -> (Tile, Board)? {
        guard let b = lib.boards.first(where: { $0.autoplay && $0.tiles.contains { $0.id == id } }) else { return nil }
        let order = b.tiles.filter { $0.kind == .track }.sorted { $0.pos < $1.pos }
        guard order.count > 1, let i = order.firstIndex(where: { $0.id == id }) else { return nil }
        return (order[(i + 1) % order.count], b)
    }

    func removeSelected() {
        guard let (bi, ti) = selectedIndex else { return }
        selected = nil
        lib.boards[bi].tiles.remove(at: ti)
    }
    func addBoard() {
        lib.boards.append(Board(name: "Deck \(lib.boards.count + 1)", cols: 5, rows: 4))
        cur = lib.boards.count - 1; selected = nil
    }
    func deleteBoard() {
        guard lib.boards.count > 1 else { notice = "This is the only deck, so it can't be deleted."; return }
        selected = nil
        let i = cur
        let id = lib.boards[i].id
        lib.boards.remove(at: i)
        for k in lib.sets.indices { lib.sets[k].boards.removeAll { $0 == id } }
        cur = max(0, i - 1)
        fixCur()
    }
    func moveBoard(_ d: Int) {
        let j = cur + d
        guard j >= 0, j < lib.boards.count else { return }
        lib.boards.swapAt(cur, j); cur = j
    }

    // MARK: import
    static func duration(of url: URL) -> Double? {
        guard let f = try? AVAudioFile(forReading: url), f.fileFormat.sampleRate > 0 else { return nil }
        return Double(f.length) / f.fileFormat.sampleRate
    }

    /// Copy a picked file into Documents/Sounds. Returns (stored name, duration) or nil if it can't be read as audio.
    /// Never on the main thread: a big file, or one iCloud has to fetch first, can take a long time.
    private static func ingest(_ url: URL) -> (String, Double)? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let name = String(UUID().uuidString.prefix(8)) + "-" + url.lastPathComponent
        let dst = Store.soundsDir.appendingPathComponent(name)
        var copied = false
        var err: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &err) { u in
            copied = (try? FileManager.default.copyItem(at: u, to: dst)) != nil
        }
        guard copied else { return nil }
        guard let d = Store.duration(of: dst) else { try? FileManager.default.removeItem(at: dst); return nil }
        return (name, d)
    }

    /// Copy the picked files in the background, then place them. `done` runs on the main thread afterwards.
    func handleImport(_ urls: [URL], done: @escaping () -> Void = {}) {
        guard !urls.isEmpty else { return }
        let mode = importMode
        let sorted = urls.sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending })
        busy = "Importing \(sorted.count) file\(sorted.count == 1 ? "" : "s"). The tiles keep working meanwhile."
        DispatchQueue.global(qos: .userInitiated).async {
            let got = sorted.map { ($0, Store.ingest($0)) }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.busy = nil
                self.place(got, mode)
                done()
            }
        }
    }

    private func place(_ got: [(URL, (String, Double)?)], _ mode: ImportMode) {
        var bad: [String] = []
        switch mode {
        case .replace(let id):
            guard let (url, r) = got.first else { return }
            guard let (name, d) = r else { notice = "Can't read \"\(url.lastPathComponent)\" as audio."; return }
            for bi in lib.boards.indices { if let ti = lib.boards[bi].tiles.firstIndex(where: { $0.id == id }) {
                // a new file: the old trim points mean nothing in it
                lib.boards[bi].tiles[ti].file = name; lib.boards[bi].tiles[ti].duration = d
                lib.boards[bi].tiles[ti].start = 0; lib.boards[bi].tiles[ti].end = 0 } }
        case .add(let want):
            var prefer = want
            var bi = min(cur, lib.boards.count - 1)
            var added = 0, newBoards = 0
            for (url, r) in got {
                guard let (name, d) = r else { bad.append(url.lastPathComponent); continue }
                // find a cell: the tapped one, then the first free; grow the grid, then spill to a new board
                var p: Int? = nil
                if let w = prefer, lib.boards[bi].tile(at: w) == nil, w < lib.boards[bi].cells { p = w }
                prefer = nil
                if p == nil { p = lib.boards[bi].firstFree() }
                if p == nil, lib.boards[bi].rows < 6 { lib.boards[bi].rows += 1; p = lib.boards[bi].firstFree() }
                if p == nil {
                    lib.boards.append(Board(name: "Deck \(lib.boards.count + 1)", cols: 6, rows: 4))
                    bi = lib.boards.count - 1; newBoards += 1; p = 0
                }
                var t = Tile(title: url.deletingPathExtension().lastPathComponent, file: name, duration: d)
                t.pos = p ?? 0
                t.color = (lib.boards[bi].tiles.count) % 8
                if d < 20 { t.kind = .fx; t.again = .restart }
                lib.boards[bi].tiles.append(t)
                added += 1
            }
            var msg: [String] = []
            if newBoards > 0 { msg.append("The current deck was full, so \(newBoards) new deck\(newBoards > 1 ? "s were" : " was") added for the rest.") }
            if !bad.isEmpty { msg.append("Could not read as audio: " + bad.joined(separator: ", ") + ".") }
            if !msg.isEmpty { notice = "Imported \(added) file\(added == 1 ? "" : "s"). " + msg.joined(separator: " ") }
        }
    }

    // MARK: first launch — an empty library; syncBundled() then fills it with the demo music and the effects
    private static func seed() -> Library { Library(boards: []) }
}

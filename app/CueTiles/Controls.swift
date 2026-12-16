import SwiftUI
import UIKit
import GameController

// MARK: per-device settings — kept in UserDefaults, never in the library

enum ShowKeys: String, CaseIterable, Identifiable {
    case connected, always, never
    var id: String { rawValue }
    var label: String {
        switch self { case .connected: "When a keyboard is connected"; case .always: "Always"; case .never: "Never" }
    }
}

/// Light or dark version of the skin, or whichever the system is in.
enum Appearance: String, CaseIterable, Identifiable {
    case light, dark, system
    var id: String { rawValue }
    var label: String { switch self { case .light: "Light"; case .dark: "Dark"; case .system: "Same as the system" } }
    var scheme: ColorScheme? { switch self { case .light: .light; case .dark: .dark; case .system: nil } }
}

enum FKeys: String, CaseIterable, Identifiable {
    case decks, tiles, nothing
    var id: String { rawValue }
    var label: String {
        switch self { case .decks: "Switch to deck 1 to 12"; case .tiles: "Play tiles 1 to 12"; case .nothing: "Nothing" }
    }
}

@Observable final class Prefs {
    static let shared = Prefs()
    @ObservationIgnored private let ud = UserDefaults.standard

    /// A plain tap on a touch screen plays in the hall (true) or does nothing (false).
    var tapPlays: Bool { didSet { ud.set(tapPlays, forKey: "tapPlays") } }
    var keysOn: Bool { didSet { ud.set(keysOn, forKey: "keysOn") } }
    var showKeys: ShowKeys { didSet { ud.set(showKeys.rawValue, forKey: "showKeys") } }
    var fKeys: FKeys { didSet { ud.set(fKeys.rawValue, forKey: "fKeys") } }
    var appearance: Appearance { didSet { ud.set(appearance.rawValue, forKey: "appearance") } }
    /// Cut feedback howls out of the mic by itself (Mac).
    var micGuard: Bool { didSet { ud.set(micGuard, forKey: "micGuard") } }
    /// What is printed on each key, as last seen from a real key press, by HID usage.
    private(set) var labels: [Int: String]
    /// A hardware keyboard is attached. On the Mac there always is one.
    private(set) var keyboardConnected: Bool

    private init() {
        tapPlays = ud.object(forKey: "tapPlays") as? Bool ?? true
        keysOn = ud.object(forKey: "keysOn") as? Bool ?? true
        showKeys = ShowKeys(rawValue: ud.string(forKey: "showKeys") ?? "") ?? .connected
        appearance = Appearance(rawValue: ud.string(forKey: "appearance") ?? "") ?? .dark
        micGuard = ud.object(forKey: "micGuard") as? Bool ?? true
        fKeys = FKeys(rawValue: ud.string(forKey: "fKeys") ?? "") ?? .decks
        var l: [Int: String] = [:]
        for (k, v) in (ud.dictionary(forKey: "keyLabels") as? [String: String]) ?? [:] { if let i = Int(k) { l[i] = v } }
        labels = l
        #if targetEnvironment(macCatalyst)
        keyboardConnected = true
        #else
        keyboardConnected = GCKeyboard.coalesced != nil
        let nc = NotificationCenter.default
        nc.addObserver(forName: .GCKeyboardDidConnect, object: nil, queue: .main) { [weak self] _ in self?.keyboardConnected = true }
        nc.addObserver(forName: .GCKeyboardDidDisconnect, object: nil, queue: .main) { [weak self] _ in self?.keyboardConnected = GCKeyboard.coalesced != nil }
        #endif
    }

    /// Tiles show their key in the badge place.
    var keysOnTiles: Bool {
        keysOn && (showKeys == .always || (showKeys == .connected && keyboardConnected))
    }

    /// iOS and Mac Catalyst have no clean way to turn a HID usage into the character printed on the key in the
    /// current layout. So whenever a key is pressed we remember what it typed (ignoring modifiers, uppercased)
    /// for that physical key, per device. Until a key has been pressed once, its US QWERTY label is shown.
    func remember(_ usage: Int, _ chars: String?) {
        // one printable character; arrows and function keys type private-use characters, which are skipped
        guard let c = chars, c.count == 1, let ch = c.first, !ch.isWhitespace, !ch.isNewline,
              ch.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) && !(0xF700...0xF8FF).contains($0.value) }) else { return }
        let up = c.uppercased()
        guard labels[usage] != up else { return }
        labels[usage] = up
        ud.set(Dictionary(uniqueKeysWithValues: labels.map { (String($0.key), $0.value) }), forKey: "keyLabels")
    }
}

// MARK: keys by physical position

enum KeyMap {
    /// The keyboard's four rows, laid over the deck's grid: number row, Q to P, A to ;, Z to /.
    static let rows: [[UIKeyboardHIDUsage]] = [
        [.keyboard1, .keyboard2, .keyboard3, .keyboard4, .keyboard5, .keyboard6, .keyboard7, .keyboard8, .keyboard9, .keyboard0],
        [.keyboardQ, .keyboardW, .keyboardE, .keyboardR, .keyboardT, .keyboardY, .keyboardU, .keyboardI, .keyboardO, .keyboardP],
        [.keyboardA, .keyboardS, .keyboardD, .keyboardF, .keyboardG, .keyboardH, .keyboardJ, .keyboardK, .keyboardL, .keyboardSemicolon],
        [.keyboardZ, .keyboardX, .keyboardC, .keyboardV, .keyboardB, .keyboardN, .keyboardM, .keyboardComma, .keyboardPeriod, .keyboardSlash],
    ]
    static let us = ["1234567890", "QWERTYUIOP", "ASDFGHJKL;", "ZXCVBNM,./"]
    static let fKeys: [UIKeyboardHIDUsage] = [.keyboardF1, .keyboardF2, .keyboardF3, .keyboardF4, .keyboardF5, .keyboardF6,
                                              .keyboardF7, .keyboardF8, .keyboardF9, .keyboardF10, .keyboardF11, .keyboardF12]
    static let esc = UIKeyboardHIDUsage.keyboardEscape.rawValue
    static let space = UIKeyboardHIDUsage.keyboardSpacebar.rawValue

    /// The key that sits over grid cell (row, column), if any.
    static func grid(_ r: Int, _ c: Int) -> Int? {
        guard r >= 0, r < rows.count, c >= 0, c < rows[r].count else { return nil }
        return rows[r][c].rawValue
    }
    /// Keys that have a fixed job and cannot be given to a tile.
    static func reserved(_ u: Int) -> Bool {
        u == esc || u == space || fKeys.contains { $0.rawValue == u } || modifiers.contains(u)
    }
    static let modifiers: Set<Int> = Set([UIKeyboardHIDUsage.keyboardLeftShift, .keyboardRightShift, .keyboardLeftControl, .keyboardRightControl,
                                          .keyboardLeftAlt, .keyboardRightAlt, .keyboardLeftGUI, .keyboardRightGUI, .keyboardCapsLock].map { $0.rawValue })

    private static let named: [Int: String] = [
        UIKeyboardHIDUsage.keyboardReturnOrEnter.rawValue: "↩", UIKeyboardHIDUsage.keyboardTab.rawValue: "⇥",
        UIKeyboardHIDUsage.keyboardDeleteOrBackspace.rawValue: "⌫", UIKeyboardHIDUsage.keyboardLeftArrow.rawValue: "←",
        UIKeyboardHIDUsage.keyboardRightArrow.rawValue: "→", UIKeyboardHIDUsage.keyboardUpArrow.rawValue: "↑",
        UIKeyboardHIDUsage.keyboardDownArrow.rawValue: "↓", UIKeyboardHIDUsage.keyboardHyphen.rawValue: "-",
        UIKeyboardHIDUsage.keyboardEqualSign.rawValue: "=", UIKeyboardHIDUsage.keyboardOpenBracket.rawValue: "[",
        UIKeyboardHIDUsage.keyboardCloseBracket.rawValue: "]", UIKeyboardHIDUsage.keyboardQuote.rawValue: "'",
        UIKeyboardHIDUsage.keyboardBackslash.rawValue: "\\", UIKeyboardHIDUsage.keyboardGraveAccentAndTilde.rawValue: "`",
    ]

    /// What to print for a key: what the user's key typed when last pressed, else its US QWERTY label.
    static func label(_ u: Int) -> String {
        if let l = Prefs.shared.labels[u] { return l }
        for (r, row) in rows.enumerated() { if let c = row.firstIndex(where: { $0.rawValue == u }) {
            let s = us[r]; return String(s[s.index(s.startIndex, offsetBy: c)])
        } }
        return named[u] ?? "?"
    }
}

/// Shift is held: seen by the key catcher, or reported by the GameController keyboard.
func shiftIsDown() -> Bool {
    if KeyCatcherView.shiftHeld { return true }
    guard let k = GCKeyboard.coalesced?.keyboardInput else { return false }
    return k.button(forKeyCode: .leftShift)?.isPressed == true || k.button(forKeyCode: .rightShift)?.isPressed == true
}

// MARK: which tile owns which key

extension Store {
    /// The key that plays a tile on its deck, or nil.
    func keyUsage(_ t: Tile, in b: Board) -> Int? {
        if b.keysByHand { return t.key }
        return KeyMap.grid(t.pos / max(1, b.cols), t.pos % max(1, b.cols))
    }
    /// The tile on the current deck that a key plays.
    func tileID(forKey u: Int) -> UUID? {
        let b = board
        return b.tiles.first { keyUsage($0, in: b) == u }?.id
    }
    private func boardIndex(of id: UUID) -> Int? { lib.boards.firstIndex { $0.tiles.contains { $0.id == id } } }

    /// Switch a deck between following the grid and keys set by hand. Going to by hand starts from the grid keys,
    /// so nothing changes until a key is set; going back to the grid clears the keys set by hand.
    func setKeysByHand(_ on: Bool, board i: Int? = nil) {
        let bi = i ?? cur
        guard bi < lib.boards.count else { return }
        var b = lib.boards[bi]
        if on {
            guard !b.keysByHand else { return }
            if !b.tiles.contains(where: { $0.key != nil }) {
                for k in b.tiles.indices { b.tiles[k].key = KeyMap.grid(b.tiles[k].pos / max(1, b.cols), b.tiles[k].pos % max(1, b.cols)) }
            }
            b.keysByHand = true
        } else {
            for k in b.tiles.indices { b.tiles[k].key = nil }
            b.keysByHand = false
        }
        lib.boards[bi] = b
    }
    /// Give a key to a tile; any other tile on the deck that had it loses it. The deck goes to keys set by hand.
    func setKey(_ u: Int?, for id: UUID) {
        guard let bi = boardIndex(of: id) else { return }
        setKeysByHand(true, board: bi)
        var b = lib.boards[bi]
        for k in b.tiles.indices {
            if b.tiles[k].id == id { b.tiles[k].key = u }
            else if let u, b.tiles[k].key == u { b.tiles[k].key = nil }
        }
        lib.boards[bi] = b
    }

    // assigning keys on a deck
    func startAssigning() {
        setKeysByHand(true)
        editing = false; selected = nil; keyWait = nil
        showSettings = false
        assignSel = board.tiles.sorted { $0.pos < $1.pos }.first?.id
        assigning = true
    }
    func finishAssigning() { assigning = false; assignSel = nil }
    /// The key goes to the picked tile, then the next tile in grid order is ready.
    func assignPressed(_ u: Int) {
        guard let id = assignSel else { return }
        setKey(u, for: id)
        let order = board.tiles.sorted { $0.pos < $1.pos }
        if let i = order.firstIndex(where: { $0.id == id }), !order.isEmpty { assignSel = order[(i + 1) % order.count].id }
    }
}

// MARK: actions — the one place taps, flicks, clicks, keys (and later control surfaces) go through

struct Actions {
    let store: Store
    let player: Player

    private func find(_ id: UUID) -> (Tile, Board)? {
        for b in store.lib.boards { if let t = b.tiles.first(where: { $0.id == id }) { return (t, b) } }
        return nil
    }
    /// Linked as a control surface: the hall is on the playback surface, so hall actions go there as commands.
    private var remote: LinkClient? { store.showingRemote ? LinkClient.shared : nil }
    /// What plays in the hall: here, or on the playback surface this device is linked to.
    var hallVoices: [UUID: Voice] { remote?.hall ?? player.voices }
    enum PreviewHere { case yes, noCopy, noPlace }
    /// Whether a tile can be previewed on this device. Linked: only when its sound is copied here. An iPad on its
    /// own has one sound output, the one the hall hears, so there is no private place to preview and it is not offered.
    func previewHere(_ t: Tile) -> PreviewHere {
        if let r = remote { return r.hasCopy(t.file) ? .yes : .noCopy }
        return Player.choosesDevices ? .yes : .noPlace
    }
    func canPreview(_ t: Tile) -> Bool { previewHere(t) == .yes }

    /// Play in the hall, with the tile's own rule for a second play (stop, fade, restart).
    func playTile(id: UUID) {
        guard let (t, b) = find(id) else { return }
        if let r = remote { r.play(id); return }
        player.tap(t, xfOn: store.lib.xfOn, xfSec: store.lib.xfSec, autoLead: store.autoLead(for: t, in: b))
    }
    /// Preview a tile; previewing the tile that is already previewing stops it. Always on this device.
    func previewTile(id: UUID) {
        if player.previewing?.tileID == id { player.stopPreview(); return }
        guard let (t, _) = find(id), canPreview(t) else { return }
        player.preview(t)
    }
    func stopPreview() { player.stopPreview() }
    /// Stop one tile in the hall.
    func stopTile(id: UUID) {
        if let r = remote { r.stopTile(id); return }
        player.stop(id: id)
    }
    /// Stops what plays in the hall. A preview is left alone.
    func stopAll() {
        if let r = remote { r.stopAll(); return }
        player.stopAll()
    }
    func fadeOut() {
        if let r = remote { r.fadeOut(); return }
        player.fadeAll(3)
    }
    /// The n-th deck that is switched on, in top-bar order (0-based).
    func showDeck(index n: Int) {
        let v = store.visible
        guard n >= 0, n < v.count else { return }
        store.cur = v[n]; store.selected = nil
        if store.assigning { store.finishAssigning() }
    }
    /// The n-th tile of the current deck in grid order (0-based).
    func playTile(number n: Int) {
        let order = store.board.tiles.sorted { $0.pos < $1.pos }
        guard n >= 0, n < order.count else { return }
        playTile(id: order[n].id)
    }

    /// A tap or a click on a tile in playback. Shift previews. On the Mac a click always plays;
    /// on a touch screen the per-device "A tap" setting decides.
    func tilePressed(id: UUID, shift: Bool) {
        if store.assigning { store.assignSel = id; return }
        if shift { previewTile(id: id); return }
        #if targetEnvironment(macCatalyst)
        playTile(id: id)
        #else
        if Prefs.shared.tapPlays { playTile(id: id) }
        #endif
    }

    /// Keys may play tiles now: keyboard control on, on the playback screen, nothing in front of it.
    var keysLive: Bool {
        Prefs.shared.keysOn && !store.editing && !store.showSettings && !store.showImporter
            && store.notice == nil && !store.assigning && store.keyWait == nil
    }

    /// One key press (the first, not a repeat; no Command, Control or Option). Returns whether it was used.
    func keyPressed(_ u: Int, shift: Bool) -> Bool {
        if let id = store.keyWait {                       // a tile's Edit panel waits for its key
            if u == KeyMap.esc { store.keyWait = nil }
            else if !KeyMap.reserved(u) { store.setKey(u, for: id); store.keyWait = nil }
            return true
        }
        if store.assigning {
            if u == KeyMap.esc { store.finishAssigning() }
            else if !KeyMap.reserved(u) { store.assignPressed(u) }
            return true
        }
        guard keysLive else { return false }
        if u == KeyMap.esc { stopAll(); stopPreview(); return true }
        if u == KeyMap.space { fadeOut(); return true }
        if let n = KeyMap.fKeys.firstIndex(where: { $0.rawValue == u }) {
            switch Prefs.shared.fKeys {
            case .decks: showDeck(index: n)
            case .tiles: playTile(number: n)
            case .nothing: return false
            }
            return true
        }
        guard let id = store.tileID(forKey: u) else { return false }
        if shift { previewTile(id: id) } else { playTile(id: id) }
        return true
    }
}

// MARK: the key catcher — a first-responder view behind the playback screen

/// SwiftUI's onKeyPress needs focus and is not dependable for this, so a plain UIView takes first responder
/// while keys are wanted and reads physical key positions from UIPress. It never takes first responder away
/// from a text field, and anything it does not use goes on up the responder chain.
struct KeyCatcher: UIViewRepresentable {
    let actions: Actions
    /// Keys are wanted now (playback with keyboard control on, assigning keys, or a tile waiting for its key).
    let wants: Bool

    func makeUIView(context: Context) -> KeyCatcherView {
        let v = KeyCatcherView()
        v.actions = actions
        v.backgroundColor = .clear
        return v
    }
    func updateUIView(_ v: KeyCatcherView, context: Context) {
        v.actions = actions
        v.wants = wants
    }
}

final class KeyCatcherView: UIView {
    static var shiftHeld = false
    var actions: Actions?
    var wants = false { didSet { if wants && !oldValue { DispatchQueue.main.async { [weak self] in self?.claim() } } } }
    private var used = Set<Int>()           // keys whose press we used, so their release is ours too and a repeat is ignored
    private var timer: Timer?

    override var canBecomeFirstResponder: Bool { true }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        timer?.invalidate(); timer = nil
        guard window != nil else { return }
        claim()
        // take first responder back after a text field or a sheet let it go
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.claim() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func claim() {
        guard wants, window != nil, !isFirstResponder else { return }
        if UIResponder.current is UITextInput { return }    // someone is typing
        becomeFirstResponder()
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var pass = Set<UIPress>()
        for p in presses {
            guard let key = p.key else { pass.insert(p); continue }
            let u = key.keyCode.rawValue
            KeyCatcherView.shiftHeld = key.modifierFlags.contains(.shift) || key.keyCode == .keyboardLeftShift || key.keyCode == .keyboardRightShift
            if KeyMap.modifiers.contains(u) { pass.insert(p); continue }
            if used.contains(u) { continue }                                        // held key: no repeat
            if !key.modifierFlags.intersection([.command, .control, .alternate]).isEmpty { pass.insert(p); continue }
            Prefs.shared.remember(u, key.charactersIgnoringModifiers)
            if let a = actions, a.keyPressed(u, shift: key.modifierFlags.contains(.shift)) { used.insert(u) }
            else { pass.insert(p) }
        }
        if !pass.isEmpty { super.pressesBegan(pass, with: event) }
    }
    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        super.pressesEnded(release(presses), with: event)
    }
    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        super.pressesCancelled(release(presses), with: event)
    }
    /// Forget the keys that went up; return the presses that were not ours.
    private func release(_ presses: Set<UIPress>) -> Set<UIPress> {
        var pass = Set<UIPress>()
        for p in presses {
            guard let key = p.key else { pass.insert(p); continue }
            let u = key.keyCode.rawValue
            if key.keyCode == .keyboardLeftShift || key.keyCode == .keyboardRightShift { KeyCatcherView.shiftHeld = false }
            if used.remove(u) == nil { pass.insert(p) }
        }
        return pass
    }
}

extension UIResponder {
    private static weak var found: UIResponder?
    /// The current first responder, if any.
    static var current: UIResponder? {
        found = nil
        UIApplication.shared.sendAction(#selector(trapFirstResponder), to: nil, from: nil, for: nil)
        return found
    }
    @objc private func trapFirstResponder() { UIResponder.found = self }
}

/// Let go of a text field so the next key press reaches the key catcher.
func endTyping() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}

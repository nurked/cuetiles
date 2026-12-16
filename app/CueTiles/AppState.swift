import Foundation
import UIKit

// MARK: one copy at a time (Mac)

/// Only one copy of the app runs on a Mac. A copy that starts tells the copy that is already running to save and
/// quit, waits for it to go, and only then opens its sound outputs and its network ports. So there are never two
/// playback surfaces with the same name on the network, and never two copies writing one deck file.
/// On an iPad the system already allows only one.
enum Instance {
    /// This copy closed an older one when it started; said once on the playing screen.
    private(set) static var replacedAnother = false
    #if targetEnvironment(macCatalyst)
    private static let note = "net.intelligentforge.cuetiles.takeover" as CFString
    private static var file: URL { Link.support.appendingPathComponent("running.pid") }
    private static func alive(_ pid: Int32) -> Bool { kill(pid, 0) == 0 || errno == EPERM }
    private static func holder() -> Int32? {
        (try? String(contentsOf: file, encoding: .utf8)).flatMap { Int32($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }

    /// Call first thing at launch, before the library is read and before any sound or network is opened.
    static func claim() {
        guard ProcessInfo.processInfo.environment["CUETEST"] == nil else { return }
        let me = getpid()
        let old = holder()
        try? "\(me)".write(to: file, atomically: true, encoding: .utf8)
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterAddObserver(center, nil, { _, _, _, _, _ in Instance.asked() }, note, nil, .deliverImmediately)
        guard let old, old != me, alive(old) else { return }
        CFNotificationCenterPostNotification(center, CFNotificationName(note), nil, nil, true)
        let until = Date().addingTimeInterval(4)
        while alive(old), Date() < until { usleep(50_000) }
        replacedAnother = true
    }
    /// A newer copy has started: save, close the outputs (a recording is finished properly), and go.
    private static func asked() {
        guard let h = holder(), h != getpid() else { return }
        NotificationCenter.default.post(name: UIApplication.willTerminateNotification, object: nil)
        exit(0)
    }
    #else
    static func claim() {}
    #endif
}

// MARK: what this device is doing

/// The app as a whole is in exactly one of these. It is worked out in one place from the link and the library,
/// and `faults` names any combination that must never happen, so a test (or a log line) can catch it.
///
///   onItsOwn ──let control surfaces link──▶ playbackSurface ──switch off──▶ onItsOwn
///   onItsOwn / playbackSurface ──link to a surface──▶ linking ──code accepted──▶ controlling
///   controlling ──link drops──▶ linkDown ──comes back──▶ controlling
///   controlling / linkDown ──play here instead, forget, removed by the surface──▶ onItsOwn (or playbackSurface)
enum AppMode: Equatable {
    case onItsOwn                // its own decks, its own sound, nobody linked to it and it accepts no one
    case playbackSurface         // its own decks and sound; control surfaces may link (the Mac by default)
    case linking                 // a link is saved and being brought up; the surface's decks may show from last time
    case controlling             // shows a playback surface's decks; hall actions go there; previews play here
    case linkDown                // as controlling, but the surface cannot be reached: hall actions are refused, and said so

    static func now(_ store: Store) -> AppMode {
        let c = LinkClient.shared
        if c.active {
            switch c.phase {
            case .linked: return .controlling
            case .lost: return .linkDown
            default: return .linking
            }
        }
        return LinkServer.shared.status == .on ? .playbackSurface : .onItsOwn
    }

    /// Combinations that must never be true. Empty when all is well.
    static func faults(_ store: Store, _ player: Player) -> [String] {
        let c = LinkClient.shared, s = LinkServer.shared
        var f: [String] = []
        if c.active && s.status == .on { f.append("serving while it is a control surface itself") }
        if !c.active && store.showingRemote { f.append("showing a playback surface's decks without a link") }
        if store.showingRemote && !player.voices.isEmpty { f.append("its own hall sound plays while it shows another surface's decks") }
        if store.showingRemote && store.editing { f.append("editing decks that belong to another surface") }
        if c.canCommand && c.phase != .linked { f.append("offers hall actions without a link") }
        if !store.showingRemote && !c.hall.isEmpty { f.append("remembers a remote hall while on its own") }
        if !Player.hasMic && player.micOn { f.append("the mic is on where there is no mic to send") }
        return f
    }
}

import Foundation
import Network
import Observation

/// The playback surface this device is linked to. Kept per device in UserDefaults ("link").
struct SavedLink: Codable, Equatable {
    var surface: String
    var name: String
    var host: String
    var http: UInt16
    var ws: UInt16
    var token: String?
}

/// Whether sounds are copied to this device for preview. Kept per device.
enum CopyWhen: String, CaseIterable, Identifiable {
    case asap, cable, never
    var id: String { rawValue }
    var label: String {
        switch self { case .asap: "As soon as linked"; case .cable: "Only by cable"; case .never: "Never, no preview here" }
    }
}

/// A playback surface seen by Bonjour.
struct FoundSurface: Identifiable, Equatable {
    var id: String
    var name: String
    var decks: Int
    var ws: UInt16
    var via: Via
    var endpoint: NWEndpoint
}

/// One WebSocket connection from this device to a playback surface. Runs on the main queue.
final class WSSession {
    let conn: NWConnection
    var onReady: (() -> Void)?
    var onMessage: (([String: Any]) -> Void)?
    var onClose: (() -> Void)?
    var onPath: (() -> Void)?
    private(set) var ready = false
    private(set) var closed = false
    var lastHeard = Date()
    var lastSent = Date()
    private var pending = 0

    init(host: String, port: UInt16) {
        let o = NWProtocolWebSocket.Options()
        o.autoReplyPing = true
        o.maximumMessageSize = Link.maxSnapshot
        let p = NWParameters.tcp
        p.includePeerToPeer = true
        p.defaultProtocolStack.applicationProtocols.insert(o, at: 0)
        // By URL, not by host and port: a WebSocket to a bare IP address given as host and port never opens.
        if let u = URL(string: "ws://\(LinkClient.urlHost(host)):\(port)/") { conn = NWConnection(to: .url(u), using: p) }
        else { conn = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port) ?? 7401, using: p) }
    }
    var via: Via { Via.of(conn.currentPath) }

    func start() {
        conn.stateUpdateHandler = { [weak self] st in
            guard let self else { return }
            switch st {
            case .ready:
                self.ready = true
                self.lastHeard = Date()
                self.onReady?()
                self.receive()
            case .failed, .cancelled: self.close()     // the caller retries on its own clock
            case .waiting(let e):
                // "connection refused": the Mac is there but the app is not listening yet. Give up at once so the
                // next try comes soon, instead of sitting here for six seconds. Any other wait may still come good.
                if case .posix(let code) = e, code == .ECONNREFUSED { self.close() }
            default: break               // the clock below decides
            }
        }
        conn.pathUpdateHandler = { [weak self] _ in self?.onPath?() }
        conn.start(queue: .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            guard let self, !self.ready else { return }
            self.close()
        }
    }

    private func receive() {
        conn.receiveMessage { [weak self] data, ctx, _, error in
            guard let self, !self.closed else { return }
            if error != nil { self.close(); return }
            let meta = ctx?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata
            if meta?.opcode == .close || (data == nil && meta == nil) { self.close(); return }
            self.lastHeard = Date()
            if meta?.opcode == .text, let data, let m = Link.parse(data) { self.onMessage?(m) }
            if !self.closed { self.receive() }
        }
    }

    func send(_ o: [String: Any]) {
        guard ready, !closed, let d = Link.json(o) else { return }
        if pending > 32 { close(); return }
        pending += 1
        lastSent = Date()
        let meta = NWProtocolWebSocket.Metadata(opcode: .text)
        let ctx = NWConnection.ContentContext(identifier: "cuetiles", metadata: [meta])
        conn.send(content: d, contentContext: ctx, isComplete: true, completion: .contentProcessed { [weak self] _ in self?.pending -= 1 })
    }

    func close() {
        guard !closed else { return }
        closed = true
        conn.stateUpdateHandler = nil; conn.pathUpdateHandler = nil
        conn.cancel()
        let f = onClose
        onClose = nil; onMessage = nil; onReady = nil; onPath = nil
        f?()
    }
}

/// Looks for playback surfaces with Bonjour, including over a cable and direct Wi-Fi.
@Observable final class SurfaceBrowser {
    private(set) var found: [FoundSurface] = []
    @ObservationIgnored var onChange: (([FoundSurface]) -> Void)?
    @ObservationIgnored private var b: NWBrowser?

    func start() {
        guard b == nil else { return }
        let p = NWParameters()
        p.includePeerToPeer = true
        let br = NWBrowser(for: .bonjourWithTXTRecord(type: Link.serviceType, domain: nil), using: p)
        br.browseResultsChangedHandler = { [weak self] results, _ in self?.update(results) }
        br.stateUpdateHandler = { [weak self] st in
            if case .failed = st { self?.b = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self?.start() } }
        }
        br.start(queue: .main)
        b = br
    }
    func stop() {
        b?.browseResultsChangedHandler = nil; b?.stateUpdateHandler = nil
        b?.cancel(); b = nil
    }

    private func update(_ rs: Set<NWBrowser.Result>) {
        var byID: [String: FoundSurface] = [:]
        for r in rs {
            guard case .service(let svc, _, _, _) = r.endpoint else { continue }
            var id = "", name = svc, decks = 0, ws: UInt16 = 0
            if case .bonjour(let txt) = r.metadata {
                id = txt["id"] ?? ""
                if let n = txt["name"], !n.isEmpty { name = n }
                decks = Int(txt["decks"] ?? "") ?? 0
                ws = UInt16(txt["ws"] ?? "") ?? 0
                guard txt["v"] == "\(Link.version)" else { continue }
            }
            guard ws > 0, !id.isEmpty, id != Link.installID else { continue }
            let f = FoundSurface(id: id, name: name, decks: decks, ws: ws, via: Via.of(r.interfaces), endpoint: r.endpoint)
            if let old = byID[id], old.via == .cable { continue }        // the same surface seen twice: a cable wins
            byID[id] = f
        }
        found = byID.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        onChange?(found)
    }

    /// Find the address behind a Bonjour service: connect to it once and read where the connection went.
    /// The ordinary network or the cable is tried first, with an IPv4 address when there is one, because that
    /// address still works for the next connection and for copying sounds. Direct Wi-Fi is the last resort.
    static func resolve(_ ep: NWEndpoint, done: @escaping (String?, UInt16) -> Void) {
        let tries: [(direct: Bool, v4: Bool, wait: Double)] = [(false, true, 2.5), (false, false, 2.5), (true, false, 5)]
        func attempt(_ i: Int) {
            guard i < tries.count else { done(nil, 0); return }
            let t = tries[i]
            let p = NWParameters.tcp
            p.includePeerToPeer = t.direct
            if t.v4, let ip = p.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options { ip.version = .v4 }
            let c = NWConnection(to: ep, using: p)
            var finished = false
            func finish(_ h: String?, _ port: UInt16) {
                if finished { return }
                finished = true
                c.stateUpdateHandler = nil
                c.cancel()
                if let h { done(h, port) } else { attempt(i + 1) }
            }
            c.stateUpdateHandler = { st in
                switch st {
                case .ready:
                    if case .hostPort(let h, let port) = c.currentPath?.remoteEndpoint { finish(LinkClient.hostString(h), port.rawValue) }
                    else { finish(nil, 0) }
                case .failed: finish(nil, 0)
                default: break
                }
            }
            c.start(queue: .main)
            DispatchQueue.main.asyncAfter(deadline: .now() + t.wait) { finish(nil, 0) }
        }
        attempt(0)
    }
}

/// The control surface's side of linking: the link to one playback surface, what plays there, and the copies of
/// its sounds kept here for preview. Everything here runs on the main thread (Network.framework objects are started
/// on the main queue; URLSession results hop to it).
@Observable final class LinkClient {
    static let shared = LinkClient()

    enum Phase: Equatable { case none, connecting, linked, lost, removed }
    enum Pair: Equatable { case idle, connecting, needCode, wrongCode(Int), linked, failed(String) }
    enum Target { case found(FoundSurface), address(String) }

    private(set) var link: SavedLink?
    /// "Use this device on its own": the link is kept but not used.
    private(set) var paused: Bool
    private(set) var phase: Phase = .none { didSet { if phase != oldValue { phaseAt = Date(); if slow { slow = false } } } }
    @ObservationIgnored private var phaseAt = Date()
    /// Linking has taken more than a moment. A link that comes up at once after launch needs no words on screen.
    private(set) var slow = false
    private(set) var via: Via = .unknown
    /// What plays in the hall on the playback surface, as it last said.
    private(set) var hall: [UUID: Voice] = [:]
    private(set) var master = 0.85
    private(set) var micOn = false
    /// The playback surface has a mic it can send to the hall, and what went wrong with it last, if anything.
    private(set) var micCan = false
    private(set) var micProblem: String?
    /// What `hall` shows is from before the link dropped; it may have changed since.
    private(set) var hallStale = false
    /// A hall action that did not get through, in plain words. Shown on the playing screen for a few seconds.
    private(set) var problem: String?
    @ObservationIgnored private var problemAt = Date()
    /// Commands sent and thrown away since launch; read by tests.
    @ObservationIgnored private(set) var sent = 0
    @ObservationIgnored private(set) var dropped = 0
    /// Copies: how many of the playback surface's sounds are on this device.
    private(set) var have = 0
    private(set) var of = 0
    private(set) var copies: Set<String> = []
    private(set) var pair: Pair = .idle
    /// The surface being linked in the sheet.
    private(set) var pairName = ""
    var copyWhen: CopyWhen {
        didSet { LinkClient.ud.set(copyWhen.rawValue, forKey: "copySounds"); refreshCopies() }
    }

    /// This device shows the playback surface's library and sends it commands.
    var active: Bool { link != nil && !paused && phase != .removed }
    var surfaceName: String { link?.name ?? "the playback surface" }
    func hasCopy(_ file: String) -> Bool { copies.contains(file) }

    @ObservationIgnored private weak var store: Store?
    @ObservationIgnored private var player: Player?
    @ObservationIgnored private var main: WSSession?
    @ObservationIgnored private var pairing: WSSession?
    @ObservationIgnored private var pairTarget: SavedLink?
    @ObservationIgnored private var attempt = 0
    @ObservationIgnored private var retry: DispatchWorkItem?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var wire: WireLibrary?
    @ObservationIgnored private var downloads: [String: URLSessionTask] = [:]
    @ObservationIgnored private var failures: [String: Int] = [:]
    @ObservationIgnored private var copyHeld = false
    @ObservationIgnored private var seek: SurfaceBrowser?
    @ObservationIgnored private var resolving = false
    @ObservationIgnored private var nextID = 0
    @ObservationIgnored private var reported = (-1, -1)
    @ObservationIgnored private lazy var session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 20
        c.timeoutIntervalForResource = 60 * 30
        c.waitsForConnectivity = false
        c.httpMaximumConnectionsPerHost = 2
        return URLSession(configuration: c)
    }()
    private static let ud = UserDefaults.standard

    private init() {
        if let d = LinkClient.ud.data(forKey: "link"), let l = try? JSONDecoder().decode(SavedLink.self, from: d) { link = l }
        paused = LinkClient.ud.bool(forKey: "linkPaused")
        // "Only by cable" is gone: no network runs over the cable between an iPad and a Mac, so it never copied.
        let cw = CopyWhen(rawValue: LinkClient.ud.string(forKey: "copySounds") ?? "") ?? .asap
        copyWhen = cw == .cable ? .never : cw
    }

    func attach(store s: Store, player p: Player) {
        guard store == nil else { return }
        store = s; player = p
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.heartbeat() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        if active {
            loadCachedSnapshot()
            connect()
        }
    }

    private func saveLink() {
        if let link, let d = try? JSONEncoder().encode(link) { LinkClient.ud.set(d, forKey: "link") } else { LinkClient.ud.removeObject(forKey: "link") }
        LinkClient.ud.set(paused, forKey: "linkPaused")
    }

    // MARK: addresses

    static func hostString(_ h: NWEndpoint.Host) -> String {
        switch h {
        case .name(let n, _): return n
        case .ipv4(let a): return String("\(a)".prefix { $0 != "%" })     // the system adds %en0, which no connection accepts
        case .ipv6(let a): return "\(a)"
        @unknown default: return "\(h)"
        }
    }
    /// The host as it goes into a URL: an IPv6 address in brackets, its zone written %25.
    static func urlHost(_ h: String) -> String {
        h.contains(":") ? "[" + h.replacingOccurrences(of: "%", with: "%25") + "]" : h
    }
    /// "host", "host:port", "[v6]:port", "http://host:port/" → host and HTTP port.
    static func parseAddress(_ raw: String) -> (String, UInt16)? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for p in ["http://", "https://"] where s.lowercased().hasPrefix(p) { s = String(s.dropFirst(p.count)) }
        if let i = s.firstIndex(of: "/") { s = String(s[..<i]) }
        guard !s.isEmpty else { return nil }
        if s.hasPrefix("[") {
            guard let end = s.firstIndex(of: "]") else { return nil }
            let host = String(s[s.index(after: s.startIndex)..<end])
            let rest = s[s.index(after: end)...]
            let port = rest.hasPrefix(":") ? UInt16(rest.dropFirst()) : Link.firstPort
            guard let port else { return nil }
            return (host.replacingOccurrences(of: "%25", with: "%"), port)
        }
        let parts = s.split(separator: ":", omittingEmptySubsequences: false)
        if parts.count == 2 { guard let p = UInt16(parts[1]), !parts[0].isEmpty else { return nil }; return (String(parts[0]), p) }
        return (s, Link.firstPort)
    }
    private static func safeID(_ s: String) -> String {
        String(s.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }.prefix(64))
    }

    // MARK: linking (the sheet)

    func beginPairing(_ t: Target) {
        cancelPairing()
        pair = .connecting
        switch t {
        case .found(let f):
            SurfaceBrowser.resolve(f.endpoint) { [weak self] host, port in
                guard let self, self.pair == .connecting else { return }
                guard let host else { self.pair = .failed("\(f.name) did not answer. Check that \(appName) is open there."); return }
                self.openPairing(SavedLink(surface: LinkClient.safeID(f.id), name: f.name, host: host, http: port, ws: f.ws))
            }
        case .address(let a):
            guard let (host, port) = LinkClient.parseAddress(a),
                  let url = URL(string: "http://\(LinkClient.urlHost(host)):\(port)/info") else {
                pair = .failed("That does not look like an address. Try something like macbook-pro.local or 192.168.1.20.")
                return
            }
            session.dataTask(with: url) { [weak self] data, _, _ in
                let m = data.flatMap(Link.parse)
                DispatchQueue.main.async {
                    guard let self, self.pair == .connecting else { return }
                    guard let m, (m["v"] as? NSNumber)?.intValue == Link.version, let id = m["id"] as? String,
                          let ws = (m["ws"] as? NSNumber)?.intValue, ws > 0, ws < 65536 else {
                        self.pair = .failed("No \(appName) playback surface answered at \(a).")
                        return
                    }
                    let name = String(((m["name"] as? String) ?? host).prefix(60))
                    self.openPairing(SavedLink(surface: LinkClient.safeID(id), name: name, host: host, http: port, ws: UInt16(ws)))
                }
            }.resume()
        }
    }

    private func openPairing(_ t: SavedLink) {
        var t = t
        if link?.surface == t.surface { t.token = link?.token }      // known here: no code needed
        pairTarget = t
        pairName = t.name
        let s = WSSession(host: t.host, port: t.ws)
        pairing = s
        s.onReady = { [weak self, weak s] in self?.hello(s, token: t.token) }
        s.onMessage = { [weak self] m in self?.pairMessage(m) }
        s.onClose = { [weak self] in
            guard let self else { return }
            self.pairing = nil
            if self.pair != .linked && self.pair != .idle {
                self.pair = .failed("The link to \(t.name) closed. Check that \(appName) is open there and try again.")
            }
        }
        s.start()
    }

    func enterCode(_ c: String) { pairing?.send(["t": "code", "code": c]) }

    func cancelPairing() {
        pairing?.onClose = nil
        pairing?.close()
        pairing = nil
        pairTarget = nil
        pair = .idle
    }

    private func hello(_ s: WSSession?, token: String?) {
        var o: [String: Any] = ["t": "hello", "v": Link.version, "device": ["id": Link.installID, "name": Link.deviceName, "kind": Link.kind]]
        if let token { o["token"] = token }
        s?.send(o)
    }

    private func pairMessage(_ m: [String: Any]) {
        guard let t = m["t"] as? String else { return }
        switch t {
        case "ping": pairing?.send(["t": "pong"])
        case "needCode": if case .wrongCode = pair {} else { pair = .needCode }
        case "denied":
            if (m["why"] as? String) == "wait" {
                pair = .failed("Too many wrong codes were tried on \(pairName). Wait a minute, then try again.")
            } else if (m["why"] as? String) == "code" {
                if case .wrongCode(let n) = pair { pair = .wrongCode(n + 1) } else { pair = .wrongCode(1) }
            } else {
                pair = .failed("The playback surface did not let this device link.")
            }
        case "linked":
            guard var l = pairTarget, let s = pairing, let token = m["token"] as? String, !token.isEmpty else { return }
            l.token = token
            if let sf = m["surface"] as? [String: Any] {
                if let n = sf["name"] as? String, !n.isEmpty { l.name = String(n.prefix(60)) }
            }
            adopt(s, l)
            pair = .linked
        default: break
        }
    }

    /// The pairing connection becomes the link.
    private func adopt(_ s: WSSession, _ l: SavedLink) {
        let old = main
        main = nil
        old?.onClose = nil
        old?.close()
        retry?.cancel(); retry = nil
        if link?.surface != l.surface {
            cancelDownloads()
            wire = nil
            hall = [:]; hallStale = false
        }
        link = l
        paused = false
        saveLink()
        pairing = nil; pairTarget = nil
        copyHeld = false
        failures = [:]
        main = s
        wireUp(s)
        phase = .linked
        attempt = 0
        via = s.via
        stopSeeking()
        LinkServer.shared.refresh()
    }

    private func wireUp(_ s: WSSession) {
        s.onMessage = { [weak self] m in self?.message(m) }
        s.onClose = { [weak self] in self?.lost() }
        s.onPath = { [weak self, weak s] in
            guard let self, let s, self.main === s else { return }
            self.via = s.via
            self.refreshCopies()
        }
    }

    // MARK: the link

    private func connect() {
        guard let l = link, active, main == nil else { return }
        if phase != .lost { phase = .connecting }
        let s = WSSession(host: l.host, port: l.ws)
        main = s
        s.onReady = { [weak self, weak s] in self?.hello(s, token: l.token) }
        wireUp(s)
        s.start()
    }

    /// The connection went: keep the library and the copies, forget what was playing, try again by itself.
    private func lost() {
        main = nil
        guard active else { return }
        if !hall.isEmpty { hallStale = true }
        phase = .lost
        cancelDownloads()
        let delays = [0.5, 1, 2, 3]
        let d = delays[min(attempt, delays.count - 1)]
        attempt += 1
        if attempt >= 3 { startSeeking() }
        retry?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.connect() }
        retry = w
        DispatchQueue.main.asyncAfter(deadline: .now() + d, execute: w)
    }

    /// The surface may have a new address: look for it by its id with Bonjour.
    private func startSeeking() {
        guard seek == nil else { return }
        let b = SurfaceBrowser()
        b.onChange = { [weak self] found in
            guard let self, !self.resolving, let l = self.link, let f = found.first(where: { $0.id == l.surface }) else { return }
            self.resolving = true
            SurfaceBrowser.resolve(f.endpoint) { [weak self] host, port in
                guard let self else { return }
                self.resolving = false
                guard let host, var l = self.link, l.surface == f.id else { return }
                if l.host != host || l.ws != f.ws || l.http != port {
                    l.host = host; l.ws = f.ws; if port > 0 { l.http = port }
                    self.link = l
                    self.saveLink()
                }
            }
        }
        b.start()
        seek = b
    }
    private func stopSeeking() { seek?.stop(); seek = nil }

    private func heartbeat() {
        let now = Date()
        if problem != nil, now.timeIntervalSince(problemAt) > 5 { problem = nil }
        let s = phase == .connecting && now.timeIntervalSince(phaseAt) > 2.5
        if s != slow { slow = s }
        // while the link is down nobody tells us a tile ended: one that must be over by now is not left at -0:00
        if hallStale, hall.values.contains(where: { !$0.loop && $0.remaining <= 0 }) { hall = hall.filter { $0.value.loop || $0.value.remaining > 0 } }
        for s in [main, pairing].compactMap({ $0 }) {
            if now.timeIntervalSince(s.lastHeard) > (s.ready ? 4 : 6) { s.close(); continue }
            if s.ready, now.timeIntervalSince(s.lastSent) >= 1 { s.send(["t": "ping"]) }
        }
    }

    private func message(_ m: [String: Any]) {
        guard let t = m["t"] as? String else { return }
        switch t {
        case "ping": main?.send(["t": "pong"])
        case "linked":
            if let tok = m["token"] as? String, !tok.isEmpty, link?.token != tok { link?.token = tok; saveLink() }
            if let sf = m["surface"] as? [String: Any], let n = sf["name"] as? String, !n.isEmpty, link?.name != n { link?.name = String(n.prefix(60)); saveLink() }
            phase = .linked
            problem = nil
            attempt = 0
            via = main?.via ?? .unknown
            stopSeeking()
            reported = (-1, -1)
            refreshCopies()
        case "needCode":
            // the playback surface removed this device: back to this device's own library
            let s = main; main = nil; s?.onClose = nil; s?.close()
            phase = .removed
            hall = [:]; hallStale = false
            cancelDownloads()
            stopSeeking()
            store?.showLocal()
            player?.stopPreview()
            LinkServer.shared.refresh()
        case "snapshot":
            guard let lib = m["library"], let d = try? JSONSerialization.data(withJSONObject: lib),
                  let w = try? JSONDecoder().decode(WireLibrary.self, from: d) else { return }
            wire = w
            if let l = link { try? d.write(to: Link.linkDir.appendingPathComponent("snapshot-\(l.surface).json"), options: .atomic) }
            apply()
        case "state": state(m)
        case "ack": ack(m)
        default: break        // pong
        }
    }

    private func loadCachedSnapshot() {
        guard let l = link, let d = try? Data(contentsOf: Link.linkDir.appendingPathComponent("snapshot-\(l.surface).json")),
              let w = try? JSONDecoder().decode(WireLibrary.self, from: d) else { return }
        wire = w
        apply()
    }

    private func copyPath(_ f: WireFile, _ surface: String) -> String {
        guard Link.isSHA(f.sha256) else { return "" }
        return Link.remoteDir.appendingPathComponent(surface, isDirectory: true)
            .appendingPathComponent("\(f.sha256).\(Link.safeExt(f.ext))").path
    }

    private func apply() {
        guard let store, let l = link, let w = wire, active else { return }
        if !store.showingRemote { player?.stopAll() }      // this device's own hall sound has no Stop button from here on
        store.showRemote(Library(wire: w, path: { [unowned self] f in self.copyPath(f, l.surface) }, surface: l.surface))
        if !hall.isEmpty {
            hall = hall.filter { id, _ in store.lib.boards.contains { $0.tiles.contains { $0.id == id } } }
        }
        refreshCopies()
    }

    private func tile(_ id: UUID) -> Tile? {
        for b in store?.lib.boards ?? [] { if let t = b.tiles.first(where: { $0.id == id }) { return t } }
        return nil
    }

    private func state(_ m: [String: Any]) {
        guard store?.showingRemote == true else { return }
        if let v = (m["master"] as? NSNumber)?.doubleValue, v != master { master = v }
        if let mic = m["mic"] as? [String: Any] {
            if let on = mic["on"] as? Bool, on != micOn { micOn = on }
            let can = mic["can"] as? Bool ?? true
            if can != micCan { micCan = can }
            let p = mic["problem"] as? String
            if p != micProblem { micProblem = p }
        }
        if hallStale { hallStale = false }
        let now = Date()
        var next: [UUID: Voice] = [:]
        var changed = false
        for h in m["hall"] as? [[String: Any]] ?? [] {
            guard let s = h["tile"] as? String, let id = UUID(uuidString: s), let t = tile(id) else { continue }
            let length = max(0.1, (h["length"] as? NSNumber)?.doubleValue ?? t.length)
            let elapsed = max(0, (h["elapsed"] as? NSNumber)?.doubleValue ?? 0)
            let fading = h["fading"] as? Bool ?? false
            var v = hall[id]
            if v == nil || abs(v!.duration - length) > 0.01 {
                var x = Tile(title: t.title, file: "", duration: length)
                x.color = t.color; x.loop = t.loop
                x.kind = (h["kind"] as? String) == "effect" ? .fx : .track
                v = Voice(tile: x, source: x.kind == .fx ? .effects : .tracks)
                changed = true
            }
            if v!.stopping != fading { changed = true }
            v!.stopping = fading
            v!.started = now.addingTimeInterval(-elapsed)     // the tiles count on from here by themselves
            next[id] = v
        }
        if changed || next.count != hall.count { hall = next }
    }

    private func flash(_ text: String) { problem = text; problemAt = Date() }
    /// A reply to a command. A refusal is said on screen; nothing is ever dropped silently.
    private func ack(_ m: [String: Any]) {
        guard (m["ok"] as? Bool) == false else { return }
        if let text = m["text"] as? String, !text.isEmpty { flash("\(surfaceName): \(text)"); return }
        switch m["why"] as? String {
        case "tile": flash("That tile is not on \(surfaceName) any more.")
        case "link": flash("\(surfaceName) did not accept that. Link this device again.")
        case "mic": flash("\(surfaceName) has no mic to send to the hall.")
        default: flash("\(surfaceName) could not do that.")
        }
    }

    // MARK: commands

    /// Send a hall action. False when it could not go: the link is down, still coming up, or has been silent
    /// for too long to trust (a tap sent into a stalled link would arrive late, all at once). The screen says so.
    @discardableResult private func command(_ t: String, _ extra: [String: Any] = [:]) -> Bool {
        guard phase == .linked, let s = main, s.ready, Date().timeIntervalSince(s.lastHeard) < 3 else {
            dropped += 1
            flash(phase == .connecting ? "Still linking to \(surfaceName). The hall did not get that."
                                       : "The link to \(surfaceName) is down. The hall did not get that.")
            return false
        }
        sent += 1
        nextID += 1
        var o = extra
        o["t"] = t
        o["id"] = "c\(nextID)"
        s.send(o)
        return true
    }
    @discardableResult func play(_ id: UUID) -> Bool { command("play", ["tile": id.uuidString]) }
    @discardableResult func stopTile(_ id: UUID) -> Bool { command("stopTile", ["tile": id.uuidString]) }
    @discardableResult func stopAll() -> Bool { command("stopAll") }
    @discardableResult func fadeOut() -> Bool { command("fadeOut") }
    func setMaster(_ v: Double) { if command("master", ["value": max(0, min(1, v))]) { master = v } }
    func setMic(_ on: Bool) { command("mic", ["on": on]) }
    /// Try to reach the playback surface now instead of waiting for the next try. Also looks for it afresh on the
    /// network, in case its address changed.
    func retryNow() {
        guard active, phase != .linked else { return }
        retry?.cancel(); retry = nil
        let s = main; main = nil; s?.onClose = nil; s?.close()
        attempt = 0
        stopSeeking(); startSeeking()
        phaseAt = Date()
        connect()
    }
    /// The hall can be reached right now.
    var canCommand: Bool { phase == .linked && main?.ready == true }

    // MARK: choices on This device

    func forget() {
        cancelPairing()
        retry?.cancel(); retry = nil
        let s = main; main = nil; s?.onClose = nil; s?.close()
        cancelDownloads()
        stopSeeking()
        if let l = link { try? FileManager.default.removeItem(at: Link.linkDir.appendingPathComponent("snapshot-\(l.surface).json")) }
        link = nil; paused = false; wire = nil
        hall = [:]; hallStale = false; phase = .none; have = 0; of = 0; copies = []
        saveLink()
        player?.stopPreview()
        store?.showLocal()
        LinkServer.shared.refresh()
    }
    /// Keep the link, but play on this device with its own library.
    func useOnItsOwn() {
        retry?.cancel(); retry = nil
        let s = main; main = nil; s?.onClose = nil; s?.close()
        cancelDownloads()
        stopSeeking()
        paused = true
        hall = [:]; hallStale = false; phase = .none
        saveLink()
        player?.stopPreview()
        store?.showLocal()
        LinkServer.shared.refresh()
    }
    func useAgain() {
        guard link != nil else { return }
        paused = false
        if phase == .removed { phase = .none }
        saveLink()
        LinkServer.shared.refresh()
        loadCachedSnapshot()
        connect()
    }
    /// Remove every copy. They are copied again the next time this device links (or the app opens).
    func removeCopies() {
        cancelDownloads()
        try? FileManager.default.removeItem(at: Link.remoteDir)
        copyHeld = true
        refreshCopies()
    }
    /// Size and count of the copies on this device. Off the main thread.
    static func copiesOnDisk(_ done: @escaping (Int64, Int) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            var bytes: Int64 = 0, n = 0
            if let e = FileManager.default.enumerator(at: Link.remoteDir, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]) {
                for case let u as URL in e {
                    guard let v = try? u.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]), v.isRegularFile == true else { continue }
                    bytes += Int64(v.fileSize ?? 0); n += 1
                }
            }
            DispatchQueue.main.async { done(bytes, n) }
        }
    }

    // MARK: copies for preview

    private var mayCopy: Bool {
        !copyHeld && (copyWhen == .asap || (copyWhen == .cable && via == .cable))
    }

    /// Count what is here, tell the playback surface, and fetch what is missing, two at a time.
    func refreshCopies() {
        guard let l = link, let w = wire, active else {
            if have != 0 { have = 0 }; if of != 0 { of = 0 }
            return
        }
        var all: [String: WireFile] = [:]
        for d in w.decks { for t in d.tiles { if let f = t.file, Link.isSHA(f.sha256) { all[f.sha256] = f } } }
        Link.prepareRemote(l.surface)
        var present = Set<String>(), missing: [WireFile] = []
        for f in all.values {
            let p = copyPath(f, l.surface)
            if FileManager.default.fileExists(atPath: p) { present.insert(p) } else { missing.append(f) }
        }
        if present != copies { copies = present }
        if have != present.count { have = present.count }
        if of != all.count { of = all.count }
        if phase == .linked, reported != (have, of) {
            reported = (have, of)
            main?.send(["t": "copy", "have": have, "of": of])
        }
        guard phase == .linked, mayCopy, let token = l.token else { return }
        for f in missing.sorted(by: { $0.bytes < $1.bytes }) where downloads.count < 2 && downloads[f.sha256] == nil && failures[f.sha256, default: 0] < 3 {
            download(f, l, token)
        }
    }

    private func download(_ f: WireFile, _ l: SavedLink, _ token: String) {
        guard let url = URL(string: "http://\(LinkClient.urlHost(l.host)):\(l.http)/sound/\(f.sha256)?token=\(token)") else { return }
        let dest = URL(fileURLWithPath: copyPath(f, l.surface))
        let sha = f.sha256
        let task = session.downloadTask(with: url) { [weak self] tmp, resp, _ in
            // off the main thread: check the bytes are what the snapshot promised, then keep them
            var ok = false
            if let tmp, (resp as? HTTPURLResponse)?.statusCode == 200, FileHasher.sha256(of: tmp) == sha {
                try? FileManager.default.removeItem(at: dest)
                ok = (try? FileManager.default.moveItem(at: tmp, to: dest)) != nil
            }
            DispatchQueue.main.async {
                guard let self, self.downloads[sha] != nil else { return }
                self.downloads[sha] = nil
                if !ok { self.failures[sha, default: 0] += 1 }
                self.refreshCopies()
            }
        }
        downloads[sha] = task
        task.resume()
    }

    private func cancelDownloads() {
        for t in downloads.values { t.cancel() }
        downloads = [:]
    }

    /// The words for the link, with its glyph and tone: ● By cable, ◐ Copying sounds, 7 of 34, ○ Link lost, trying again.
    var summary: (glyph: String, tone: OutputState.Tone, words: String) {
        if link == nil { return ("○", .warn, "Not linked") }
        if paused { return ("○", .warn, "Not in use, this device plays on its own") }
        switch phase {
        case .linked:
            if copyWhen != .never && of > 0 && have < of && mayCopy { return ("◐", .warn, "Copying sounds, \(have) of \(of)") }
            return ("●", .ok, via.label)
        case .connecting: return ("◐", .warn, "Linking")
        case .lost: return ("○", .danger, "Link lost, trying again")
        case .removed: return ("○", .danger, "\(surfaceName) removed this device")
        case .none: return ("○", .warn, "Not linked")
        }
    }
}

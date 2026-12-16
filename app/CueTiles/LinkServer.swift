import Foundation
import Network
import Observation

/// A control surface this playback surface has let in. Kept in Application Support/Link/linked.json.
struct LinkedDevice: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var kind: String
    var token: String
    var linked: Date
    var lastSeen: Date
    var mayCopy = true

    init(id: String, name: String, kind: String, token: String) {
        self.id = id; self.name = name; self.kind = kind; self.token = token; linked = Date(); lastSeen = Date()
    }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "A device"
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? ""
        token = try c.decode(String.self, forKey: .token)
        linked = try c.decodeIfPresent(Date.self, forKey: .linked) ?? Date()
        lastSeen = try c.decodeIfPresent(Date.self, forKey: .lastSeen) ?? Date()
        mayCopy = try c.decodeIfPresent(Bool.self, forKey: .mayCopy) ?? true
    }
}

/// One WebSocket client. Main thread only.
final class WSPeer {
    let conn: NWConnection
    var device: String?          // set by hello
    var name = "", kind = ""
    var linked = false
    var asking = false           // was told to enter the code, has not yet
    var wrong = 0
    var pending = 0              // sends not yet handed to the network
    var lastHeard = Date(), lastSent = Date()
    var via: Via = .unknown
    var have: Int?, of: Int?
    init(_ c: NWConnection) { conn = c }
}

/// The playback surface's side of linking: the HTTP and WebSocket listeners, Bonjour, pairing, snapshots, state
/// and commands. Every Network.framework object here runs on the main queue, so its callbacks are already on the
/// main thread when they touch this object; only HTTP exchanges run on their own queue (see LinkHTTP.swift).
@Observable final class LinkServer {
    static let shared = LinkServer()

    enum Status: Equatable { case off, starting, on, failed(String) }
    struct Live: Equatable { var via: Via; var have: Int?; var of: Int? }

    private(set) var status: Status = .off
    private(set) var httpPort: UInt16 = 0
    private(set) var wsPort: UInt16 = 0
    private(set) var devices: [LinkedDevice] = []
    private(set) var code: String
    /// The name of a device that is at its "enter the code" step right now, so the main screen can show the code.
    private(set) var asking: String?
    /// Devices connected now, by device id.
    private(set) var live: [String: Live] = [:]
    /// The per-device switch "Let control surfaces link". On by default on the Mac, off on iPad and iPhone.
    private(set) var wanted: Bool

    var browserPage: String { "http://\(Link.localHost):\(httpPort == 0 ? Link.firstPort : httpPort)" }

    @ObservationIgnored private weak var store: Store?
    @ObservationIgnored private var player: Player?
    @ObservationIgnored private var http: NWListener?
    @ObservationIgnored private var ws: NWListener?
    @ObservationIgnored private var gen = 0
    @ObservationIgnored private var peers: [ObjectIdentifier: WSPeer] = [:]
    @ObservationIgnored private let box = ServeBox()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var ticks = 0
    @ObservationIgnored private var rev = 0
    @ObservationIgnored private var snapshot: Data?
    @ObservationIgnored private var snapWork: DispatchWorkItem?
    @ObservationIgnored private var lastSig = ""
    @ObservationIgnored private var lastState = Date.distantPast
    @ObservationIgnored private var seq = 0
    @ObservationIgnored private var advertised = ""
    private static let ud = UserDefaults.standard
    private var devicesURL: URL { Link.linkDir.appendingPathComponent("linked.json") }

    private init() {
        #if targetEnvironment(macCatalyst)
        let def = true
        #else
        let def = false
        #endif
        wanted = LinkServer.ud.object(forKey: "linkServerOn") as? Bool ?? def
        if let c = LinkServer.ud.string(forKey: "linkCode"), c.count == 6 { code = c } else {
            code = Link.randomCode(); LinkServer.ud.set(code, forKey: "linkCode")
        }
        if let d = try? Data(contentsOf: devicesURL) {
            let dec = JSONDecoder(); dec.dateDecodingStrategy = .secondsSince1970
            devices = (try? dec.decode([LinkedDevice].self, from: d)) ?? []
        }
        pushTokens()
    }

    func attach(store s: Store, player p: Player) {
        guard store == nil else { return }
        store = s; player = p
        s.onLibChange = { [weak self] in self?.libraryChanged() }
        refresh()
    }

    func setWanted(_ on: Bool) {
        wanted = on
        LinkServer.ud.set(on, forKey: "linkServerOn")
        refresh()
    }
    func newCode() {
        code = Link.randomCode()
        LinkServer.ud.set(code, forKey: "linkCode")
    }

    /// Start or stop the listeners to match the switch. Never while this device is a control surface itself.
    func refresh() {
        let should = wanted && store != nil && !LinkClient.shared.active
        if should && ws == nil && http == nil { start(Link.firstPort) }
        else if !should && (ws != nil || http != nil || status != .off) { stop() }
    }

    // MARK: listeners

    private func params(websocket: Bool) -> NWParameters {
        let p = NWParameters.tcp
        p.includePeerToPeer = true
        p.allowLocalEndpointReuse = true       // opened again right after a quit, it gets the same ports back
        if websocket {
            let o = NWProtocolWebSocket.Options()
            o.autoReplyPing = true
            o.maximumMessageSize = Link.maxIncoming
            p.defaultProtocolStack.applicationProtocols.insert(o, at: 0)
        }
        return p
    }

    /// Try the pair (base, base+1); if either port is taken, the next pair up, until 7410.
    private func start(_ base: UInt16) {
        cancelListeners()
        guard base + 1 <= Link.lastPort, let wp = NWEndpoint.Port(rawValue: base + 1) else {
            status = .failed("Ports \(Link.firstPort) to \(Link.lastPort) are all in use by other apps.")
            return
        }
        status = .starting
        gen += 1
        let g = gen
        guard let l = try? NWListener(using: params(websocket: true), on: wp) else { start(base + 2); return }
        ws = l
        l.newConnectionHandler = { [weak self] c in self?.accept(c) }
        l.stateUpdateHandler = { [weak self] st in
            guard let self, g == self.gen else { return }
            switch st {
            case .ready: self.startHTTP(base, g)
            case .failed: self.start(base + 2)
            default: break
            }
        }
        l.start(queue: .main)
    }

    private func startHTTP(_ base: UInt16, _ g: Int) {
        guard let hp = NWEndpoint.Port(rawValue: base), let l = try? NWListener(using: params(websocket: false), on: hp) else { start(base + 2); return }
        http = l
        if !LinkServer.testing { l.service = service(ws: base + 1) }      // a test never shows up on the network as a surface
        l.newConnectionHandler = { [weak self] c in
            guard let self else { c.cancel(); return }
            HTTPExchange.serve(c, box: self.box)
        }
        l.stateUpdateHandler = { [weak self] st in
            guard let self, g == self.gen else { return }
            switch st {
            case .ready:
                self.httpPort = base; self.wsPort = base + 1
                self.status = .on
                self.stayAwake(true)
                self.pushInfo()
                self.startTimer()
                self.libraryChanged()
            case .failed:
                if self.status == .on { self.stop(); self.start(Link.firstPort) }     // e.g. the network went away
                else { self.start(base + 2) }
            default: break
            }
        }
        l.start(queue: .main)
    }

    private func txt(ws: UInt16) -> [String: String] {
        ["v": "\(Link.version)", "id": Link.installID, "name": String(Link.deviceName.prefix(60)), "ws": "\(ws)",
         "decks": "\(store?.lib.boards.filter { $0.enabled }.count ?? 0)"]
    }
    private func service(ws: UInt16) -> NWListener.Service {
        let t = txt(ws: ws)
        advertised = t.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ";")
        return NWListener.Service(name: String(Link.deviceName.prefix(60)), type: Link.serviceType, domain: nil, txtRecord: NWTXTRecord(t))
    }
    /// The name or the deck count changed: advertise again.
    static let testing = ProcessInfo.processInfo.environment["CUETEST"] != nil
    private func readvertise() {
        guard let l = http, status == .on, !LinkServer.testing else { return }
        let t = txt(ws: wsPort).sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ";")
        if t != advertised { l.service = service(ws: wsPort) }
    }
    func nameChanged() { readvertise(); pushInfo() }

    private func cancelListeners() {
        gen += 1
        ws?.newConnectionHandler = nil; ws?.stateUpdateHandler = nil; ws?.cancel(); ws = nil
        http?.newConnectionHandler = nil; http?.stateUpdateHandler = nil; http?.cancel(); http = nil
    }

    /// A playback surface that falls asleep mid-event drops every control surface. Held while it serves.
    @ObservationIgnored private var awake: NSObjectProtocol?
    private func stayAwake(_ on: Bool) {
        if on, awake == nil {
            awake = ProcessInfo.processInfo.beginActivity(options: [.idleSystemSleepDisabled, .userInitiated], reason: "CueTiles is a playback surface")
        } else if !on, let a = awake { ProcessInfo.processInfo.endActivity(a); awake = nil }
    }

    private func stop() {
        stayAwake(false)
        cancelListeners()
        for p in Array(peers.values) { drop(p) }
        timer?.invalidate(); timer = nil
        status = .off
        httpPort = 0; wsPort = 0
        live = [:]
    }

    private func pushInfo() {
        let o: [String: Any] = ["v": Link.version, "id": Link.installID, "name": Link.deviceName, "ws": Int(wsPort)]
        box.set(info: Link.json(o) ?? Data("{}".utf8), name: Link.deviceName)
    }
    private func pushTokens() { box.set(tokens: Set(devices.filter { $0.mayCopy }.map { $0.token })) }
    private func saveDevices() {
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .secondsSince1970; enc.outputFormatting = [.prettyPrinted]
        if let d = try? enc.encode(devices) { try? d.write(to: devicesURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
        pushTokens()
    }

    // MARK: devices

    func remove(_ id: String) {
        devices.removeAll { $0.id == id }
        saveDevices()
        for p in peers.values where p.device == id { drop(p) }
        live[id] = nil
    }
    func setMayCopy(_ id: String, _ on: Bool) {
        guard let i = devices.firstIndex(where: { $0.id == id }) else { return }
        devices[i].mayCopy = on
        saveDevices()
    }
    var linkedNow: Int { live.count }

    // MARK: connections

    private func accept(_ c: NWConnection) {
        guard peers.count < Link.maxPeers else { c.cancel(); return }
        let p = WSPeer(c)
        peers[ObjectIdentifier(p)] = p
        c.stateUpdateHandler = { [weak self, weak p] st in
            guard let self, let p else { return }
            switch st {
            case .ready:
                p.via = Via.of(c.currentPath)
                p.lastHeard = Date()
                self.receive(p)
            case .failed, .cancelled: self.drop(p)
            default: break
            }
        }
        c.pathUpdateHandler = { [weak self, weak p] path in
            guard let self, let p else { return }
            p.via = Via.of(path)
            self.updateLive(p)
        }
        c.start(queue: .main)
    }

    private func drop(_ p: WSPeer) {
        guard peers.removeValue(forKey: ObjectIdentifier(p)) != nil else { return }
        p.conn.stateUpdateHandler = nil; p.conn.pathUpdateHandler = nil
        p.conn.cancel()
        if p.asking { p.asking = false; updateAsking() }
        if let id = p.device, p.linked {
            if !peers.values.contains(where: { $0.device == id && $0.linked }) { live[id] = nil }
            if let i = devices.firstIndex(where: { $0.id == id }) { devices[i].lastSeen = Date(); saveDevices() }
        }
    }

    private func updateAsking() {
        let n = peers.values.first { $0.asking }?.name
        if asking != n { asking = n }
    }

    private func updateLive(_ p: WSPeer) {
        guard p.linked, let id = p.device else { return }
        let l = Live(via: p.via, have: p.have, of: p.of)
        if live[id] != l { live[id] = l }
    }

    private func receive(_ p: WSPeer) {
        p.conn.receiveMessage { [weak self, weak p] data, ctx, _, error in
            guard let self, let p, self.peers[ObjectIdentifier(p)] != nil else { return }
            if error != nil { self.drop(p); return }
            let meta = ctx?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata
            if meta?.opcode == .close || (data == nil && meta == nil) { self.drop(p); return }
            p.lastHeard = Date()
            if meta?.opcode == .text, let data { self.handle(p, data) }
            if self.peers[ObjectIdentifier(p)] != nil { self.receive(p) }
        }
    }

    private func send(_ p: WSPeer, _ o: [String: Any]) {
        guard let d = Link.json(o) else { return }
        sendData(p, d)
    }
    /// Never waits: a client that does not keep up is dropped.
    private func sendData(_ p: WSPeer, _ d: Data) {
        if p.pending > 32 { drop(p); return }
        p.pending += 1
        p.lastSent = Date()
        let meta = NWProtocolWebSocket.Metadata(opcode: .text)
        let ctx = NWConnection.ContentContext(identifier: "cuetiles", metadata: [meta])
        p.conn.send(content: d, contentContext: ctx, isComplete: true, completion: .contentProcessed { [weak p] _ in p?.pending -= 1 })
    }
    private func close(_ p: WSPeer) {
        let meta = NWProtocolWebSocket.Metadata(opcode: .close)
        meta.closeCode = .protocolCode(.normalClosure)
        let ctx = NWConnection.ContentContext(identifier: "close", metadata: [meta])
        p.conn.send(content: nil, contentContext: ctx, isComplete: true, completion: .contentProcessed { [weak self, weak p] _ in
            if let self, let p { self.drop(p) }
        })
    }

    // MARK: messages

    private func handle(_ p: WSPeer, _ data: Data) {
        guard let m = Link.parse(data), let t = m["t"] as? String else { return }
        switch t {
        case "ping": send(p, ["t": "pong"])
        case "pong": break
        case "hello": hello(p, m)
        case "code": codeEntered(p, m)
        case "copy":
            guard p.linked else { return }
            p.have = (m["have"] as? NSNumber)?.intValue; p.of = (m["of"] as? NSNumber)?.intValue
            updateLive(p)
        default: command(p, t, m)
        }
    }

    private static func clean(_ s: Any?, _ max: Int) -> String {
        String(((s as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(max))
    }

    private func hello(_ p: WSPeer, _ m: [String: Any]) {
        guard (m["v"] as? NSNumber)?.intValue == Link.version else {
            send(p, ["t": "denied", "why": "version"]); close(p); return
        }
        let d = m["device"] as? [String: Any] ?? [:]
        let id = LinkServer.clean(d["id"], 64)
        guard !id.isEmpty else { send(p, ["t": "denied", "why": "device"]); close(p); return }
        p.device = id
        p.name = LinkServer.clean(d["name"], 60); if p.name.isEmpty { p.name = "A device" }
        p.kind = LinkServer.clean(d["kind"], 16)
        let token = LinkServer.clean(m["token"], 128)
        if !token.isEmpty, let i = devices.firstIndex(where: { $0.token == token }) {
            devices[i].id = id; devices[i].name = p.name; devices[i].kind = p.kind; devices[i].lastSeen = Date()
            saveDevices()
            welcome(p, devices[i])
        } else {
            send(p, ["t": "needCode"])
            p.asking = true; updateAsking()
        }
    }

    /// Wrong codes are counted across all connections. After five, nobody can try for a while, and the wait
    /// doubles each time, so the six digits cannot be guessed by trying them all.
    @ObservationIgnored private var wrongCodes = 0
    @ObservationIgnored private var lockedUntil = Date.distantPast
    @ObservationIgnored private var lockSeconds = LinkServer.testing ? 2.0 : 30.0

    private func codeEntered(_ p: WSPeer, _ m: [String: Any]) {
        guard let id = p.device, !p.linked else { return }
        guard Date() >= lockedUntil else { send(p, ["t": "denied", "why": "wait"]); return }
        let given = LinkServer.clean(m["code"], 12)
        if given == code {
            wrongCodes = 0; lockSeconds = LinkServer.testing ? 2 : 30
            let d = LinkedDevice(id: id, name: p.name, kind: p.kind, token: Link.randomHex(32))
            devices.removeAll { $0.id == id }
            devices.append(d)
            saveDevices()
            welcome(p, d)
            if !LinkServer.testing { newCode() }       // a code is good for one device
        } else {
            p.wrong += 1
            wrongCodes += 1
            if wrongCodes >= 5 {
                wrongCodes = 0
                lockedUntil = Date().addingTimeInterval(lockSeconds)
                lockSeconds = min(lockSeconds * 2, 900)
            }
            send(p, ["t": "denied", "why": "code"])
            if p.wrong >= 5 { close(p) }
        }
    }

    private func welcome(_ p: WSPeer, _ d: LinkedDevice) {
        p.linked = true
        p.asking = false; updateAsking()
        send(p, ["t": "linked", "token": d.token, "surface": ["id": Link.installID, "name": Link.deviceName]])
        updateLive(p)
        if let s = snapshot { sendData(p, s) } else { buildSnapshot() }
        send(p, stateMessage())
    }

    private func command(_ p: WSPeer, _ t: String, _ m: [String: Any]) {
        let id = LinkServer.clean(m["id"], 64)
        func ack(_ ok: Bool, _ why: String? = nil, _ text: String? = nil) {
            var o: [String: Any] = ["t": "ack", "id": id, "ok": ok]
            if let why { o["why"] = why }
            if let text { o["text"] = text }
            send(p, o)
        }
        guard p.linked else { ack(false, "link"); return }
        guard let store, let player else { ack(false, "busy"); return }
        let actions = Actions(store: store, player: player)
        func tile() -> UUID? {
            guard let s = m["tile"] as? String, s.count <= 64, let u = UUID(uuidString: s),
                  store.lib.boards.contains(where: { $0.tiles.contains { $0.id == u } }) else { return nil }
            return u
        }
        switch t {
        case "play":
            guard let u = tile() else { ack(false, "tile"); return }
            // a play that failed here is told to the device that asked, not only shown on this screen
            let before = player.lastError
            player.lastError = nil
            actions.playTile(id: u)
            if let e = player.lastError { ack(false, "play", e) } else { player.lastError = before; ack(true) }
        case "stopTile":
            guard let u = tile() else { ack(false, "tile"); return }
            // a short fade, the same as a tap on the chip on this screen; a hard cut clicks
            if let v = player.voices[u] { player.fadeOut(v, 0.3) }
            ack(true)
        case "stopAll": actions.stopAll(); ack(true)
        case "fadeOut": actions.fadeOut(); ack(true)
        case "master":
            guard let v = (m["value"] as? NSNumber)?.doubleValue, v.isFinite else { ack(false, "value"); return }
            store.lib.master = max(0, min(1, v)); ack(true)
        case "mic":
            guard let on = m["on"] as? Bool else { ack(false, "value"); return }
            guard Player.hasMic, !on || !player.inputDevices.isEmpty else { ack(false, "mic"); return }
            player.setMic(on); ack(true)
        default: ack(false, "unknown")
        }
        sendStateIfChanged()
    }

    // MARK: snapshot

    private func libraryChanged() {
        guard status == .on else { return }
        snapWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.buildSnapshot() }
        snapWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: w)
    }

    private func buildSnapshot() {
        guard let store, status == .on, !store.showingRemote else { return }
        let lib = store.lib
        let names = Set(lib.boards.flatMap { $0.tiles.map { $0.file } })
        let files = FileHasher.shared.files(names) { [weak self] in self?.libraryChanged() }
        var bySHA: [String: URL] = [:]
        for (n, f) in files { bySHA[f.sha256] = Store.soundURL(n) }
        box.set(files: bySHA)
        guard let wire = try? JSONEncoder().encode(lib.wire(files: files)),
              let obj = try? JSONSerialization.jsonObject(with: wire) else { return }
        rev += 1
        guard let d = Link.json(["t": "snapshot", "rev": rev, "library": obj]) else { return }
        snapshot = d
        for p in peers.values where p.linked { sendData(p, d) }
        readvertise()
    }

    // MARK: state

    private func startTimer() {
        timer?.invalidate()
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        ticks += 1
        if ticks % 10 == 0 { heartbeat() }
        sendStateIfChanged()
    }

    private func heartbeat() {
        let now = Date()
        for p in Array(peers.values) {
            if now.timeIntervalSince(p.lastHeard) > 4 { drop(p); continue }
            if now.timeIntervalSince(p.lastSent) >= 1 { send(p, ["t": "ping"]) }
        }
    }

    /// Right away when something starts, stops or fades; about 5 times a second while anything plays.
    private func sendStateIfChanged() {
        guard let store, let player, peers.values.contains(where: { $0.linked }) else { return }
        let sig = player.voices.values.map { "\($0.tileID)\($0.stopping)" }.sorted().joined()
            + "|\(store.lib.master)|\(player.micOn)|\(player.micProblem ?? "")|\(player.inputDevices.count)|" + store.lib.outputs.map { "\($0.id)\(player.outputStates[$0.id].map { "\($0)" } ?? "")" }.joined()
        let now = Date()
        guard sig != lastSig || (!player.voices.isEmpty && now.timeIntervalSince(lastState) >= 0.2) else { return }
        lastSig = sig
        lastState = now
        let m = stateMessage()
        guard let d = Link.json(m) else { return }
        for p in peers.values where p.linked { sendData(p, d) }
    }

    private func stateMessage() -> [String: Any] {
        seq += 1
        guard let store, let player else { return ["t": "state", "seq": seq] }
        let hall: [[String: Any]] = player.voices.values.sorted { $0.started < $1.started }.map { v in
            let deck = store.lib.boards.first { $0.tiles.contains { $0.id == v.tileID } }?.id.uuidString
            return ["tile": v.tileID.uuidString, "deck": deck ?? NSNull(), "elapsed": v.elapsed, "length": v.duration,
                    "fading": v.stopping, "kind": v.kind == .fx ? "effect" : "track"]
        }
        let outs: [[String: Any]] = store.lib.outputs.map { o in
            let s = player.outputStates[o.id]
            let tone = s.map { $0.tone == .ok ? "ok" : $0.tone == .warn ? "warn" : "stopped" } ?? "ok"
            return ["id": o.id.uuidString, "name": o.name, "state": tone, "device": s?.device ?? ""]
        }
        var mic: [String: Any] = ["on": player.micOn, "level": Double(player.inputLevel), "can": Player.hasMic && !player.inputDevices.isEmpty]
        if let p = player.micProblem { mic["problem"] = p }
        return ["t": "state", "seq": seq, "at": Int64(Date().timeIntervalSince1970 * 1000), "hall": hall,
                "master": store.lib.master, "mic": mic, "outputs": outs]
    }
}

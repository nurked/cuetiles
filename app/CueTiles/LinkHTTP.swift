import Foundation
import Network

/// What the HTTP side may read from its own queue: valid tokens, the files it may serve, /info.
/// Written on the main thread by LinkServer, read under a lock.
final class ServeBox {
    private let lock = NSLock()
    private var tokens = Set<String>()        // tokens that may download sounds
    private var files: [String: URL] = [:]    // sha256 -> file in Sounds
    private var infoJSON = Data("{}".utf8)
    private var pageName = appName
    private var open = 0

    func set(tokens t: Set<String>) { lock.lock(); tokens = t; lock.unlock() }
    func set(files f: [String: URL]) { lock.lock(); files = f; lock.unlock() }
    func set(info: Data, name: String) { lock.lock(); infoJSON = info; pageName = name; lock.unlock() }
    func valid(_ t: String) -> Bool { lock.lock(); defer { lock.unlock() }; return !t.isEmpty && tokens.contains(t) }
    func file(_ sha: String) -> URL? { lock.lock(); defer { lock.unlock() }; return files[sha] }
    var info: Data { lock.lock(); defer { lock.unlock() }; return infoJSON }
    var name: String { lock.lock(); defer { lock.unlock() }; return pageName }
    /// Count an HTTP connection in; false when there are already too many.
    func enter() -> Bool { lock.lock(); defer { lock.unlock() }; if open >= Link.maxPeers { return false }; open += 1; return true }
    func leave() { lock.lock(); open = max(0, open - 1); lock.unlock() }
}

/// One HTTP/1.1 exchange: read the request head, answer, close. GET only; `Connection: close` always.
/// Runs entirely on its own serial queue and touches nothing but the ServeBox.
final class HTTPExchange {
    static let queue = DispatchQueue(label: "cuetiles.http", qos: .userInitiated)
    private static let maxHead = 16 * 1024
    private static let chunk = 256 * 1024

    private let c: NWConnection
    private let box: ServeBox
    private var head = Data()
    private var done = false
    private var file: FileHandle?

    static func serve(_ c: NWConnection, box: ServeBox) {
        guard box.enter() else { c.cancel(); return }
        HTTPExchange(c, box).start()
    }
    private init(_ c: NWConnection, _ box: ServeBox) { self.c = c; self.box = box }

    private func start() {
        c.stateUpdateHandler = { [self] st in
            switch st {
            case .failed, .cancelled: finish()
            default: break
            }
        }
        c.start(queue: HTTPExchange.queue)
        // a client that never finishes its request does not hold a slot for ever
        HTTPExchange.queue.asyncAfter(deadline: .now() + 15) { [weak self] in
            guard let self, !self.done, self.file == nil else { return }
            self.c.cancel()
        }
        read()
    }

    private func finish() {
        guard !done else { return }
        done = true
        try? file?.close(); file = nil
        c.stateUpdateHandler = nil
        box.leave()
    }

    private func read() {
        c.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [self] data, _, complete, error in
            if done { return }
            if let data { head.append(data) }
            if let r = head.range(of: Data("\r\n\r\n".utf8)) {
                handle(head.subdata(in: 0..<r.lowerBound))
                return
            }
            if head.count > HTTPExchange.maxHead { reply(400, "Bad Request"); return }
            if error != nil || complete { c.cancel(); return }
            read()
        }
    }

    private func handle(_ raw: Data) {
        let lines = String(decoding: raw, as: UTF8.self).components(separatedBy: "\r\n")
        let parts = (lines.first ?? "").split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 2 else { reply(400, "Bad Request"); return }
        let method = String(parts[0]), target = String(parts[1])
        var headers: [String: String] = [:]
        for l in lines.dropFirst() {
            guard let i = l.firstIndex(of: ":") else { continue }
            headers[l[..<i].trimmingCharacters(in: .whitespaces).lowercased()] = l[l.index(after: i)...].trimmingCharacters(in: .whitespaces)
        }
        guard method == "GET" else { reply(400, "Only GET is answered here."); return }
        let comps = URLComponents(string: target)
        let path = comps?.percentEncodedPath ?? target
        let token = comps?.queryItems?.first { $0.name == "token" }?.value ?? ""

        if path == "/" || path == "/index.html" {
            send(200, "text/html; charset=utf-8", Data(WebPage.html(name: box.name).utf8))
        } else if path == "/info" {
            send(200, "application/json", box.info)
        } else if path.hasPrefix("/sound/") {
            let name = String(path.dropFirst("/sound/".count)).lowercased()
            guard Link.isSHA(name) else { reply(404, "Not Found"); return }
            guard box.valid(token) else { reply(401, "A valid token is needed."); return }
            guard let url = box.file(name) else { reply(404, "Not Found"); return }
            sendFile(url, range: headers["range"])
        } else {
            reply(404, "Not Found")
        }
    }

    private static func status(_ code: Int) -> String {
        switch code {
        case 200: "OK"; case 206: "Partial Content"; case 400: "Bad Request"; case 401: "Unauthorized"
        case 404: "Not Found"; case 416: "Range Not Satisfiable"; default: "Error"
        }
    }
    private static func header(_ code: Int, _ type: String, _ length: Int64, extra: [String] = []) -> Data {
        var h = "HTTP/1.1 \(code) \(status(code))\r\nContent-Type: \(type)\r\nContent-Length: \(length)\r\n"
        h += "Connection: close\r\nAccess-Control-Allow-Origin: *\r\n"
        for e in extra { h += e + "\r\n" }
        return Data((h + "\r\n").utf8)
    }

    private func reply(_ code: Int, _ text: String) {
        send(code, "text/plain; charset=utf-8", Data((text + "\n").utf8))
    }
    private func send(_ code: Int, _ type: String, _ body: Data, extra: [String] = ["Cache-Control: no-store"]) {
        var d = HTTPExchange.header(code, type, Int64(body.count), extra: extra)
        d.append(body)
        c.send(content: d, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [self] _ in c.cancel() })
    }

    /// The file in 256 KB pieces, each sent after the one before has gone. A single `Range: bytes=` range is honoured.
    private func sendFile(_ url: URL, range: String?) {
        guard let h = try? FileHandle(forReadingFrom: url), let size = (try? h.seekToEnd()).map(Int64.init) else { reply(404, "Not Found"); return }
        var from: Int64 = 0, to: Int64 = size - 1, code = 200
        var extra = ["Accept-Ranges: bytes", "Cache-Control: private, max-age=31536000, immutable"]
        if let r = range {
            guard let (a, b) = HTTPExchange.parseRange(r, size: size) else {
                try? h.close()
                send(416, "text/plain; charset=utf-8", Data(), extra: ["Content-Range: bytes */\(size)"])
                return
            }
            from = a; to = b; code = 206
            extra.append("Content-Range: bytes \(a)-\(b)/\(size)")
        }
        file = h
        try? h.seek(toOffset: UInt64(max(0, from)))
        let length = size == 0 ? 0 : to - from + 1
        let head = HTTPExchange.header(code, Link.mime(url.pathExtension), length, extra: extra)
        c.send(content: head, isComplete: false, completion: .contentProcessed { [self] e in
            if e != nil { c.cancel(); return }
            pump(left: length)
        })
    }
    private func pump(left: Int64) {
        guard let h = file else { c.cancel(); return }
        if left <= 0 {
            c.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [self] _ in c.cancel() })
            return
        }
        let n = Int(min(left, Int64(HTTPExchange.chunk)))
        let d = autoreleasepool { (try? h.read(upToCount: n)) ?? Data() }
        if d.isEmpty { c.cancel(); return }       // the file shrank under us
        c.send(content: d, isComplete: false, completion: .contentProcessed { [self] e in
            if e != nil { c.cancel(); return }
            pump(left: left - Int64(d.count))
        })
    }

    /// "bytes=a-b", "bytes=a-", "bytes=-n" (one range only) → inclusive byte positions.
    static func parseRange(_ s: String, size: Int64) -> (Int64, Int64)? {
        guard size > 0, s.hasPrefix("bytes="), !s.contains(",") else { return nil }
        let r = s.dropFirst(6).split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        guard r.count == 2 else { return nil }
        if r[0].isEmpty {
            guard let n = Int64(r[1]), n > 0 else { return nil }
            return (max(0, size - n), size - 1)
        }
        guard let a = Int64(r[0]), a < size else { return nil }
        let b = r[1].isEmpty ? size - 1 : min(Int64(r[1]) ?? -1, size - 1)
        guard b >= a else { return nil }
        return (a, b)
    }
}

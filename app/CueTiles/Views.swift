import SwiftUI
import UniformTypeIdentifiers

func clock(_ s: Double) -> String {
    let t = max(0, Int(s.rounded(.up)))
    return "\(t / 60):" + String(format: "%02d", t % 60)
}

struct RootView: View {
    @Bindable var store: Store
    var player: Player
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let th = Theme(store.lib.skin, light: scheme == .light)
        let actions = Actions(store: store, player: player)
        VStack(spacing: 0) {
            TopBar(store: store, player: player, th: th, showSettings: $store.showSettings)
            if store.assigning {
                HStack(spacing: 14) {
                    Text("Click a tile, then press a key. Esc to finish.").font(th.font(16, .medium)).foregroundStyle(th.dim)
                    Spacer()
                    Button("Done") { store.finishAssigning() }.buttonStyle(Btn(th: th, height: 44, size: 16))
                }
                .padding(.horizontal, 24).padding(.top, 12)
            }
            HStack(spacing: 0) {
                GridView(store: store, player: player, th: th)
                if store.editing {
                    Inspector(store: store, player: player, th: th).frame(width: isPhone ? 300 : 372)
                }
            }
            NoticeStrip(store: store, player: player, th: th)
            BottomBar(store: store, player: player, th: th)
        }
        .background(KeyCatcher(actions: actions, wants: store.keyWait != nil || store.assigning || actions.keysLive).frame(width: 1, height: 1))
        .background(Backdrop(th: th).ignoresSafeArea())
        .fileImporter(isPresented: $store.showImporter, allowedContentTypes: [.audio], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result {
                store.handleImport(urls) { player.preload(store.lib) }
            }
        }
        .sheet(isPresented: $store.showSettings) { SettingsSheet(store: store, player: player, th: th) }
        .alert(appName, isPresented: Binding(get: { store.notice != nil }, set: { if !$0 { store.notice = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(store.notice ?? "") }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            // a Mac window cannot be made smaller than the bars need
            for case let ws as UIWindowScene in UIApplication.shared.connectedScenes {
                ws.sizeRestrictions?.minimumSize = CGSize(width: 900, height: 620)
                // tests only: pin the window to one size, to look at the layout at that size
                if LinkServer.testing, let v = ProcessInfo.processInfo.environment["CUESIZE"]?.split(separator: "x").compactMap({ Double($0) }), v.count == 2 {
                    ws.sizeRestrictions?.minimumSize = CGSize(width: v[0], height: v[1]); ws.sizeRestrictions?.maximumSize = CGSize(width: v[0], height: v[1])
                }
            }
            // tests only: open on Settings or in Edit, to look at those layouts without a tap
            if LinkServer.testing, let show = ProcessInfo.processInfo.environment["CUESHOW"] {
                if show == "settings" { store.showSettings = true }
                if show.hasPrefix("edit") { store.editing = true }
                if show == "edit-tile" { store.selected = store.board.tiles.first?.id }
                // "play" or "play-effects": two tiles sounding (silently: the test engine renders offline), for screenshots
                if show.hasPrefix("play") {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                        let b = store.lib.boards
                        if show == "play-effects", b.count > 1 { store.cur = 1 }
                        for t in b.first?.tiles.dropFirst().prefix(show == "play" ? 2 : 1) ?? [] { player.tap(t, xfOn: true, xfSec: 60) }
                        if show == "play-effects", b.count > 1, let fx = b[1].tiles.dropFirst(2).first { player.tap(fx, xfOn: false, xfSec: 0) }
                    }
                }
            }
            if LinkServer.testing, let k = ProcessInfo.processInfo.environment["CUESKIN"], let skin = Skin(rawValue: k) { store.lib.skin = skin }
            LinkClient.shared.attach(store: store, player: player)     // first: a linked device does not serve
            LinkServer.shared.attach(store: store, player: player)
            player.apply(store.lib.sound)
            player.preload(store.lib)
            player.forgetUnused(store.lib)
            player.onNearEnd = { id in
                guard let (next, b) = store.autoNext(after: id) else { return }
                let lead = store.autoLead(for: next, in: b)
                var n = next
                if store.lib.xfOn { n.fadeIn = max(n.fadeIn, lead) }      // fade through: the next one comes in while the old one goes out
                player.tap(n, xfOn: store.lib.xfOn, xfSec: lead, autoLead: lead)
            }
        }
        .onChange(of: store.lib.sound) { _, s in player.apply(s) }
    }
}

// MARK: top bar
struct TopBar: View {
    @Bindable var store: Store
    var player: Player
    let th: Theme
    @Binding var showSettings: Bool

    var body: some View {
        HStack(spacing: 10) {
            Text(appName).font(th.font(isPhone ? 16 : 21, .bold)).foregroundStyle(th.skin == .tron ? th.accent : th.text).padding(.trailing, 10).lineLimit(1).fixedSize()
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: th.skin == .ios ? 0 : 6) {
                    ForEach(store.visible, id: \.self) { i in
                        let b = store.lib.boards[i]
                        let hall = Actions(store: store, player: player).hallVoices
                        let live = b.tiles.filter { hall[$0.id] != nil }.count
                        Button {
                            store.cur = i; store.selected = nil
                            if store.assigning { store.finishAssigning() }
                        } label: {
                            HStack(spacing: 8) {
                                if b.autoplay { Image(systemName: "repeat").font(.system(size: 14, weight: .bold)) }
                                Text(b.name)
                                if live > 0 && i != store.cur { Text("▶ \(live)").font(th.font(15)).foregroundStyle(th.light ? th.warn : Color(hex: 0xffd27a)) }
                            }
                        }
                        .buttonStyle(TabStyle(th: th, on: i == store.cur, editing: store.editing))
                        .dropDestination(for: String.self) { items, _ in
                            // in Edit, dropping a tile on a deck's name moves it to that deck
                            guard store.editing, let s = items.first, let id = UUID(uuidString: s) else { return false }
                            store.moveTile(id, toBoard: i); return true
                        }
                    }
                    if store.editing {
                        Button { store.addBoard() } label: { Image(systemName: "plus") }
                            .buttonStyle(TabStyle(th: th, on: false, editing: true))
                    }
                }
            }
            Spacer(minLength: 8)
            if !store.showingRemote {       // a playback surface's library is changed there, not here
                Button(store.editing ? "Done" : "Edit") {
                    store.editing.toggle(); store.selected = nil; store.keyWait = nil
                    if store.assigning { store.finishAssigning() }
                }.buttonStyle(Btn(th: th, lit: store.editing, tint: th.editTint))
            }
            Button("Settings") { showSettings = true }.buttonStyle(Btn(th: th))
        }
        .padding(.horizontal, isPhone ? 8 : 24).frame(height: isPhone ? 46 : 78)
        .background(BarBack(th: th, editing: store.editing).ignoresSafeArea(edges: .top))
    }
}

struct TabStyle: ButtonStyle {
    let th: Theme; let on: Bool; let editing: Bool
    func makeBody(configuration: Configuration) -> some View {
        let label = configuration.label.font(th.font(isPhone ? 15 : 19)).lineLimit(1).padding(.horizontal, isPhone ? 12 : 20).frame(height: isPhone ? 34 : th.skin == .ios ? 46 : 54)
        switch th.skin {
        case .soft:
            label.foregroundStyle(on ? th.text : th.dim)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill((th.light ? th.ink.color : Color.white).opacity(on ? (th.light ? 0.1 : 0.16) : 0)))
        case .ios:
            label.foregroundStyle(on || !th.light ? .white : th.text)
                .background { ZStack { on ? th.accent : Color(hex: th.light ? 0xe4e6ea : 0x3a3b40); on ? AnyView(Color.black.opacity(0.15)) : AnyView(Theme.gloss) } }
                .overlay(Rectangle().stroke(th.light ? Color(hex: 0x8a8d95) : .black, lineWidth: 1))
        case .tron:
            label.foregroundStyle(on ? th.text : th.dim)
                .overlay(alignment: .bottom) {
                    if on { Rectangle().fill(editing ? th.editTint : th.accent).frame(height: 3).shadow(color: editing ? th.editTint : th.accent, radius: 8) }
                }
        }
    }
}

// MARK: bottom bar
struct BottomBar: View {
    @Bindable var store: Store
    var player: Player
    let th: Theme
    @State private var width: CGFloat = 0
    private var actions: Actions { Actions(store: store, player: player) }
    /// The sound facts sit in the bar on the Mac, and on an iPad only when the bar is wide enough.
    private var showFacts: Bool { Player.choosesDevices }       // an iPad has nothing to choose there

    var body: some View {
        // Narrow window (a Mac window can be any size): the sound facts get a row of their own, buttons lose
        // some padding, and nothing is ever cut to "Crossf…".
        let twoRows = showFacts && !store.editing && !store.showingRemote && width < 1500
        let tight = width < 1150
        let bh: CGFloat = isPhone ? 38 : tight ? 56 : 68, bp: CGFloat = isPhone ? 11 : tight ? 13 : 20, bs: CGFloat = isPhone ? 14 : tight ? 16 : 18
        VStack(alignment: .leading, spacing: 8) {
        if twoRows {
            ScrollView(.horizontal, showsIndicators: false) { SoundFacts(store: store, player: player, th: th) }
        }
        HStack(spacing: tight ? 10 : 14) {
            if store.editing {
                Text(store.selected == nil ? "Tap a tile to edit · hold and drag it to any cell · tap + to add sounds" : "Tap any cell to move this tile there, or hold and drag it")
                    .font(th.font(isPhone ? 13 : 16, .medium)).foregroundStyle(th.dim).lineLimit(2)
                Spacer()
                Button {
                    store.importMode = .add(nil); store.showImporter = true
                } label: { Label("Import from Files", systemImage: "plus") }
                    .buttonStyle(Btn(th: th, lit: true, tint: th.skin == .tron ? th.editTint : th.accent, height: isPhone ? 38 : 62)).fixedSize()
            } else if store.showingRemote {
                LinkedBar(store: store, player: player, th: th)
            } else {
                NowPlaying(player: player, th: th)
                if showFacts && !twoRows { SoundFacts(store: store, player: player, th: th).padding(.trailing, 8) }
                HStack(spacing: 10) {
                    if !isPhone { Text("Master").font(th.font(15, .medium)).foregroundStyle(th.dim).lineLimit(1).fixedSize() }
                    Slider(value: $store.lib.master, in: 0...1).frame(width: isPhone ? 90 : tight ? 110 : 150).accessibilityLabel("Master").tint(th.skin == .tron || th.light ? th.accent : .white)
                }
                Button { store.lib.xfOn.toggle() } label: {
                    HStack(spacing: 10) {
                        Text("Crossfade")
                        if th.skin == .ios {
                            Circle().fill(store.lib.xfOn ? Color(hex: 0x35d02a) : Color(hex: 0x2a2a2a)).frame(width: 15, height: 15)
                                .overlay(Circle().stroke(.black, lineWidth: 1))
                                .shadow(color: store.lib.xfOn ? Color(hex: 0x50ff3c) : .clear, radius: 6)
                        }
                    }
                }
                .buttonStyle(Btn(th: th, lit: store.lib.xfOn && th.skin != .ios, tint: th.skin == .tron ? th.editTint : th.accent, height: bh, size: bs, dimmed: !store.lib.xfOn, pad: bp)).fixedSize()
                if player.previewing != nil {
                    Button("Stop preview") { actions.stopPreview() }.buttonStyle(Btn(th: th, height: bh, size: bs, pad: bp)).fixedSize()
                }
                Button("Fade out") { actions.fadeOut() }.buttonStyle(Btn(th: th, height: bh, size: bs, pad: bp)).fixedSize()
                Button("Stop all") { actions.stopAll() }.buttonStyle(Btn(th: th, lit: true, tint: th.danger, height: bh, size: isPhone ? 15 : tight ? 18 : 21, pad: bp)).fixedSize()
            }
        }
        }
        .padding(.horizontal, isPhone ? 8 : tight ? 16 : 24).padding(.vertical, twoRows ? 10 : 0).frame(height: twoRows ? (tight ? 122 : 136) : isPhone ? 52 : 100)
        .background(BarBack(th: th).ignoresSafeArea(edges: .bottom))
        .background(GeometryReader { g in
            Color.clear.onAppear { width = g.size.width }.onChange(of: g.size.width) { _, w in width = w }
        })
    }
}

struct NowPlaying: View {
    var player: Player
    let th: Theme
    /// The code is shown only when the person at this screen asks for it, not whenever any device on the network knocks.
    @State private var showCode = false
    var body: some View {
        let vs = player.voices.values.sorted { $0.started < $1.started }
        ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 10) {
            if let who = LinkServer.shared.asking {
                HStack(spacing: 10) {
                    Text(showCode ? "\(who) wants to link. Code" : "\(who) wants to link.").font(th.font(18, .medium)).foregroundStyle(th.text)
                    if showCode {
                        Text(LinkServer.shared.code).font(th.font(22, .bold)).monospacedDigit().kerning(4).foregroundStyle(th.accent)
                    } else {
                        Button("Show the code") { showCode = true }.buttonStyle(Btn(th: th, height: 44, size: 16))
                    }
                }
                .lineLimit(1).fixedSize()
                .onDisappear { showCode = false }
            } else if vs.isEmpty {
                Text("Nothing playing. Tap a tile.").font(th.font(isPhone ? 14 : 18, .medium)).foregroundStyle(th.dim).lineLimit(1).fixedSize()
            }
            VoiceChips(voices: vs, th: th) { player.fadeOut($0, 0.3) }      // a brushed chip fades quickly instead of cutting
        }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// What is playing, one chip per sound. Tapping a chip stops that sound.
struct VoiceChips: View {
    let voices: [Voice]
    let th: Theme
    var height: CGFloat = isPhone ? 36 : 54
    let tap: (Voice) -> Void
    var body: some View {
        ForEach(voices, id: \.tileID) { v in
            let c = th.rgb(v.color)
            Button { tap(v) } label: {
                HStack(spacing: 12) {
                    Text(v.title).lineLimit(1).frame(maxWidth: isPhone ? 120 : 200, alignment: .leading)
                    TimelineView(.periodic(from: .now, by: 0.2)) { _ in
                        Text(v.loop && v.duration <= 0 ? "" : "-" + clock(v.remaining)).monospacedDigit().font(th.font(height > 50 ? 20 : 17))
                    }
                }
                .font(th.font(isPhone ? 13 : 16)).foregroundStyle(th.skin == .tron && th.light ? th.text : .white)
                .padding(.horizontal, isPhone ? 10 : 14).frame(height: height).fixedSize()
                .background(RoundedRectangle(cornerRadius: th.btnRadius, style: .continuous)
                    .fill(th.skin == .tron ? (th.light ? c.mix(RGB(0xffffff), 0.8) : c.mix(th.dark, 0.75)).color : c.color)
                    .overlay(RoundedRectangle(cornerRadius: th.btnRadius, style: .continuous).stroke(th.skin == .tron ? c.color : .clear, lineWidth: 1.5)))
                .opacity(v.stopping ? 0.5 : 1)
            }.buttonStyle(.plain)
        }
    }
}

// MARK: grid
struct GridView: View {
    @Bindable var store: Store
    var player: Player
    let th: Theme

    var body: some View {
        let b = store.board
        VStack(spacing: isPhone ? 7 : 14) {
            ForEach(0..<b.rows, id: \.self) { r in
                HStack(spacing: isPhone ? 7 : 14) {
                    ForEach(0..<b.cols, id: \.self) { k in
                        cell(b, r * b.cols + k).frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
        .padding(.horizontal, isPhone ? 8 : 24).padding(.vertical, isPhone ? 7 : 18)
        .id("\(b.id)-\(b.cols)x\(b.rows)")
    }

    @ViewBuilder private func cell(_ b: Board, _ p: Int) -> some View {
        if let t = b.tile(at: p) {
            let showKey = !store.editing && (store.assigning || Prefs.shared.keysOnTiles)
            let a = Actions(store: store, player: player)
            let can = a.previewHere(t)
            let note: String? = can == .noCopy ? (LinkClient.shared.copyWhen == .never ? nil : "No copy yet, hall only") : nil
            let tile = TileView(tile: t, number: b.number(of: t.id), th: th, voice: a.hallVoices[t.id],
                                selected: store.editing ? store.selected == t.id : store.assigning && store.assignSel == t.id,
                                editing: store.editing,
                                previewing: player.previewing?.tileID == t.id,
                                keyLabel: showKey ? (store.keyUsage(t, in: b).map(KeyMap.label) ?? "") : nil,
                                note: note)
            if store.editing {
                tile
                    .onTapGesture {
                        if let s = store.selected, s != t.id { store.place(s, at: p) }
                        else { store.selected = store.selected == t.id ? nil : t.id }
                    }
                    .draggable(t.id.uuidString)
                    .dropDestination(for: String.self) { items, _ in drop(items, p) }
            } else {
                PlayCell(th: th, flicks: !store.assigning, downText: can == .yes ? "Preview here" : can == .noCopy ? "No copy on this device yet" : nil,
                         onTap: { a.tilePressed(id: t.id, shift: shiftIsDown()) },
                         onUp: { a.playTile(id: t.id) },
                         onDown: { a.previewTile(id: t.id) }) { tile }
            }
        } else if store.editing {
            RoundedRectangle(cornerRadius: th.radius, style: .continuous)
                .fill(th.light ? th.ink.color.opacity(0.06) : th.skin == .tron ? Color.black.opacity(0.25) : th.skin == .ios ? Color.black.opacity(0.28) : Color.white.opacity(0.08))
                .overlay {
                    if th.skin == .tron { RoundedRectangle(cornerRadius: th.radius).stroke(th.accent.opacity(0.25), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])) }
                }
                .overlay { if store.selected == nil { Image(systemName: "plus").font(.system(size: 30, weight: .medium)).foregroundStyle(th.text.opacity(0.4)) } }
                .contentShape(Rectangle())
                .onTapGesture {
                    if let s = store.selected { store.place(s, at: p) }
                    else { store.importMode = .add(p); store.showImporter = true }
                }
                .dropDestination(for: String.self) { items, _ in drop(items, p) }
        } else {
            Color.clear
        }
    }
    private func drop(_ items: [String], _ p: Int) -> Bool {
        guard let s = items.first, let id = UUID(uuidString: s) else { return false }
        store.place(id, at: p); return true
    }
}

/// A tile in playback. Flick up plays in the hall, flick down previews; the tile follows the finger a little and
/// says what will happen once past the threshold. A tap counts on release, when the finger moved under 8 points:
/// a tap that played on touch-down would also fire at the start of every flick down.
struct PlayCell<Content: View>: View {
    let th: Theme
    var flicks = true
    /// nil: a flick down does nothing here (an iPad on its own has no private place to preview).
    var downText: String? = "Preview here"
    let onTap: () -> Void
    let onUp: () -> Void
    let onDown: () -> Void
    @ViewBuilder let content: () -> Content
    @State private var drag: CGSize = .zero
    @State private var pressed = false

    static var threshold: CGFloat { 36 }
    /// 1 = flick up, -1 = flick down, 0 = neither (yet).
    private func direction(_ t: CGSize) -> Int {
        guard flicks, abs(t.height) > abs(t.width) else { return 0 }
        return t.height < -PlayCell.threshold ? 1 : t.height > PlayCell.threshold && downText != nil ? -1 : 0
    }

    var body: some View {
        let dir = direction(drag)
        content()
            .overlay {
                if dir != 0 {
                    ZStack {
                        RoundedRectangle(cornerRadius: th.radius, style: .continuous).fill(Color(hex: 0x08081e).opacity(0.6))
                        Text(dir == 1 ? "Play in the hall" : downText ?? "")
                            .font(th.font(19, .bold)).foregroundStyle(.white).multilineTextAlignment(.center).padding(8)
                    }
                    .allowsHitTesting(false)
                }
            }
            .offset(y: flicks ? max(-46, min(downText == nil ? 0 : 46, drag.height * 0.6)) : 0)
            .scaleEffect(pressed ? 0.97 : 1)
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in pressed = true; drag = v.translation }
                .onEnded { v in
                    let t = v.translation
                    switch direction(t) {
                    case 1: onUp()
                    case -1: onDown()
                    default: if hypot(t.width, t.height) < 8 { onTap() }
                    }
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.72)) { drag = .zero; pressed = false }
                })
    }
}

// MARK: tile
struct TileView: View {
    let tile: Tile
    let number: Int
    let th: Theme
    let voice: Voice?
    let selected: Bool
    let editing: Bool
    var previewing = false
    /// Set when tiles show their keys: the key's label, or "" for a tile without a key (no badge then).
    var keyLabel: String? = nil
    /// A quiet line in place of the tile's icons, e.g. "No copy yet, hall only" on a control surface.
    var note: String? = nil

    var body: some View {
        GeometryReader { g in
            let u = max(isPhone ? 0.6 : 0.4, min(1.6, min(g.size.width / 205, g.size.height / 196)))
            let c = th.rgb(tile.color)
            let playing = voice != nil
            // light version: an idle tile is a pale wash of its colour with dark words; a playing one is the full colour with white words
            let whiteWords = !th.light || playing
            let words: Color = whiteWords ? .white : th.skin == .tron ? th.text : c.mix(th.ink, 0.72).color
            let meta: Color = !th.light ? (th.skin == .tron && !playing ? c.color : Color.white.opacity(0.92))
                                        : playing ? Color.white.opacity(0.92) : th.skin == .tron ? c.color : c.mix(th.ink, 0.6).color
            let shape = RoundedRectangle(cornerRadius: th.radius * min(1, u + 0.2), style: .continuous)
            ZStack(alignment: .bottomLeading) {
                back(c, playing, shape)
                if let v = voice {
                    TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                        let f = CGFloat(min(1, v.elapsed / v.duration))
                        ZStack(alignment: .bottomLeading) {
                            Rectangle().fill(th.skin == .tron && !th.light ? Color.white.opacity(0.14) : Color.black.opacity(th.light ? 0.16 : 0.3)).frame(width: g.size.width * f)
                            Rectangle().fill(.white).frame(width: g.size.width * f, height: 6 * u)
                        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    }
                }
                VStack(alignment: .leading, spacing: 4 * u) {
                    HStack(alignment: .top) {
                        badge(c, u, playing)
                        Spacer(minLength: 0)
                        if editing { Image(systemName: "square.grid.2x2").font(.system(size: 17 * u)).foregroundStyle(words.opacity(0.7)) }
                    }.frame(minHeight: 48 * u, alignment: .top)
                    Spacer(minLength: 0)
                    Text(tile.title)
                        .font(th.font(21 * u, .semibold)).foregroundStyle(words)
                        .lineLimit(3).minimumScaleFactor(0.75).multilineTextAlignment(.leading)
                        .shadow(color: .black.opacity(whiteWords ? 0.35 : 0), radius: 1, y: 1)
                    Spacer(minLength: 0)
                    HStack(alignment: .bottom, spacing: 6 * u) {
                        if previewing {
                            HStack(spacing: 5 * u) {
                                Image(systemName: "headphones")
                                Text("Preview")
                            }
                            .font(th.font(15 * u, .semibold)).lineLimit(1)
                        }
                        else if let note {
                            Text(note).font(th.font(14 * u, .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                        }
                        else { Group {
                            if tile.kind == .fx { Image(systemName: "bolt.fill") }
                            if tile.loop { Image(systemName: "infinity") }
                            if tile.again == .restart { Image(systemName: "arrow.counterclockwise") }
                            if tile.trimmed { Image(systemName: "scissors") }
                        }.font(.system(size: 16 * u, weight: .bold)) }
                        Spacer(minLength: 0)
                        if let v = voice {
                            TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                                Text("-" + clock(v.remaining)).font(th.font(27 * u, .bold)).monospacedDigit()
                            }
                        } else {
                            Text(clock(tile.length)).font(th.font(17 * u)).monospacedDigit()
                        }
                    }
                    .foregroundStyle(meta)
                }
                .padding(.horizontal, 15 * u).padding(.top, 13 * u).padding(.bottom, 17 * u)
            }
            .clipShape(shape)
            .overlay { border(c, playing, shape) }
            .overlay { if previewing { shape.strokeBorder(th.accent, lineWidth: 4 * max(0.75, u)) } }
            .shadow(color: playing ? c.color.opacity(0.85) : .black.opacity(th.skin == .tron ? 0 : th.light ? 0.13 : 0.3), radius: playing ? 22 : 6, y: playing ? 0 : 4)
            .opacity(voice?.stopping == true ? 0.5 : note != nil && voice == nil ? 0.55 : 1)
        }
    }

    @ViewBuilder private func back(_ c: RGB, _ playing: Bool, _ shape: RoundedRectangle) -> some View {
        let white = RGB(0xffffff)
        if th.light {
            switch th.skin {
            case .soft:
                if playing { LinearGradient(colors: [c.mix(white, 0.12).color, c.color], startPoint: .topLeading, endPoint: .bottomTrailing) }
                else { LinearGradient(colors: [c.mix(white, 0.66).color, c.mix(white, 0.5).color], startPoint: .topLeading, endPoint: .bottomTrailing) }
            case .ios:
                ZStack { (playing ? c : c.mix(white, editing ? 0.35 : 0.55)).color; Theme.gloss }
            case .tron:
                if playing { LinearGradient(colors: [c.mix(white, 0.2).color, c.color], startPoint: .topLeading, endPoint: .bottomTrailing) }
                else { LinearGradient(colors: [c.mix(white, 0.88).color, white.color], startPoint: .topLeading, endPoint: .bottomTrailing) }
            }
        } else {
        switch th.skin {
        case .soft:
            if playing { LinearGradient(colors: [c.mix(RGB(0xffffff), 0.12).color, c.color], startPoint: .topLeading, endPoint: .bottomTrailing) }
            else { LinearGradient(colors: [c.mix(th.dark, 0.2).color, c.mix(th.dark, 0.42).color], startPoint: .topLeading, endPoint: .bottomTrailing) }
        case .ios:
            ZStack { (playing || editing ? c : c.mix(th.dark, 0.38)).color; Theme.gloss }
        case .tron:
            if playing { LinearGradient(colors: [c.mix(th.dark, 0.4).color, c.mix(th.dark, 0.7).color], startPoint: .topLeading, endPoint: .bottomTrailing) }
            else { LinearGradient(colors: [c.mix(th.dark, 0.78).color, RGB(0x050b14).color], startPoint: .topLeading, endPoint: .bottomTrailing) }
        }
        }
    }
    @ViewBuilder private func border(_ c: RGB, _ playing: Bool, _ shape: RoundedRectangle) -> some View {
        if selected { shape.stroke(th.light ? th.ink.color : .white, lineWidth: 4).overlay(shape.inset(by: -5).stroke(th.accent, lineWidth: 3)) }
        else if playing { shape.stroke(th.light ? c.mix(th.ink, 0.35).color : .white, lineWidth: th.skin == .tron ? 2 : 4) }
        else if th.skin == .tron { shape.stroke(c.color.opacity(0.8), lineWidth: 1.5) }
        else if th.skin == .ios { shape.stroke(.black.opacity(th.light ? 0.4 : 0.85), lineWidth: 1) }
    }
    @ViewBuilder private func badge(_ c: RGB, _ u: CGFloat, _ playing: Bool) -> some View {
        if let k = keyLabel {
            if k.isEmpty { Color.clear.frame(width: 1, height: 48 * u) } else { boxed(k, c, u, playing) }
        } else {
            switch tile.badge {
            case .none: Color.clear.frame(width: 1, height: 48 * u)
            case .emoji: Text(tile.emoji).font(.system(size: 36 * u)).frame(minWidth: 48 * u, minHeight: 48 * u, alignment: .leading)
            case .num: boxed("\(number)", c, u, playing)
            }
        }
    }
    /// The number badge's box, also used for a key.
    @ViewBuilder private func boxed(_ s: String, _ c: RGB, _ u: CGFloat, _ playing: Bool) -> some View {
            let r = RoundedRectangle(cornerRadius: (th.skin == .tron ? 6 : th.skin == .ios ? 10 : 14) * u, style: .continuous)
            Text(s).font(th.font(25 * u, .bold)).monospacedDigit()
                .foregroundStyle(!th.light ? (th.skin == .tron && !playing ? c.color : .white) : playing ? .white : th.skin == .tron ? c.color : c.mix(th.ink, 0.72).color)
                .padding(.horizontal, 10 * u).frame(minWidth: 48 * u, minHeight: 48 * u)
                .background {
                    switch th.skin {
                    case .soft: r.fill(Color.white.opacity(th.light && !playing ? 0.6 : 0.24))
                    case .ios: r.fill(th.light && !playing ? Color.white.opacity(0.5) : Color.black.opacity(0.38))
                    case .tron: r.fill(th.light ? Color.white.opacity(playing ? 0.2 : 0.7) : Color.black.opacity(0.4)).overlay(r.stroke(playing ? .white : c.color.opacity(0.7), lineWidth: 1.5))
                    }
                }
    }
}

// MARK: notice strip

/// One plain line above the bottom bar when something needs saying: the link is down, a tap did not reach the
/// hall, a sound could not start. Never a pop-up, so the tiles and the keys keep working under it.
struct NoticeStrip: View {
    @Bindable var store: Store
    var player: Player
    let th: Theme

    var body: some View {
        let c = LinkClient.shared
        let down = store.showingRemote && c.phase != .linked && (c.phase != .connecting || c.slow)
        let text: String? = down
            ? (c.phase == .connecting ? "Linking to \(c.surfaceName). Taps do not reach the hall yet."
                                      : "The link to \(c.surfaceName) is down, trying again. Taps do not reach the hall.")
            : (store.showingRemote ? c.problem : nil) ?? player.lastError ?? store.busy
        if let text {
            HStack(spacing: 16) {
                Text(text).font(th.font(17, .semibold)).foregroundStyle(down ? th.danger : th.warn)
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if down {
                    Button("Try now") { c.retryNow() }.buttonStyle(Btn(th: th, lit: true, height: 44, size: 16))
                    Button("Play on \(Link.here) instead") { c.useOnItsOwn() }.buttonStyle(Btn(th: th, height: 44, size: 16))
                }
            }
            .padding(.horizontal, 24).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(th.light ? Color.white.opacity(0.65) : Color.black.opacity(0.35))
        }
    }
}

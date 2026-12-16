import SwiftUI

struct Field<Content: View>: View {
    let label: String
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(label).font(.system(size: 14, weight: .medium)).foregroundStyle(.secondary)
            content()
        }
    }
}

/// Right-hand panel of the edit view: the selected tile, or the deck when nothing is selected.
struct Inspector: View {
    @Bindable var store: Store
    var player: Player
    let th: Theme
    @State private var confirmTile = false
    @State private var confirmBoard = false
    @State private var showTrim = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let idx = store.selectedIndex {
                    tileEditor($store.lib.boards[idx.0].tiles[idx.1])
                } else if store.cur < store.lib.boards.count {
                    boardEditor($store.lib.boards[store.cur])
                }
            }
            .padding(isPhone ? 14 : 22)
        }
        .background(panel)
        .environment(\.colorScheme, th.light || th.skin == .ios ? .light : .dark)
        .tint(th.accent)
        .alert("Remove tile?", isPresented: $confirmTile) {
            Button("Remove", role: .destructive) { store.removeSelected() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("The tile will be taken off this deck. The audio file stays in the app.") }
        .alert("Delete deck?", isPresented: $confirmBoard) {
            Button("Delete deck", role: .destructive) { store.deleteBoard() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("\"\(store.board.name)\" and its \(store.board.tiles.count) tiles will be deleted. This cannot be undone.") }
        .onChange(of: store.selected) { _, _ in store.keyWait = nil }
        .fullScreenCover(isPresented: $showTrim) {
            if let idx = store.selectedIndex {
                TrimSheet(tile: $store.lib.boards[idx.0].tiles[idx.1], player: player, th: th)
            }
        }
    }

    @ViewBuilder private var panel: some View {
        switch th.skin {
        case .soft: Color.white.opacity(th.light ? 0.55 : 0.07)
        case .ios: Color(hex: 0xc8cfd6)
        case .tron: Color(hex: th.light ? 0xe6f3f6 : 0x060d17).overlay(alignment: .leading) { Rectangle().fill(th.editTint.opacity(0.5)).frame(width: 1) }
        }
    }

    private func fileLabel(_ t: Tile) -> String {
        // imported files carry an 8-character prefix to keep names unique; hide it
        let f = t.file
        if f.count > 9, f[f.index(f.startIndex, offsetBy: 8)] == "-" { return String(f.dropFirst(9)) }
        return f
    }

    @ViewBuilder private func tileEditor(_ t: Binding<Tile>) -> some View {
        let v = t.wrappedValue
        Text("Tile").font(.system(size: 22, weight: .bold))
        Field(label: "Name") { TextField("Name", text: t.title).textFieldStyle(.plain).font(.system(size: 18)).padding(.horizontal, 12).frame(height: 44).background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.1))) }
        Field(label: "Type") {
            Picker("Type", selection: t.kind) { Text("Track").tag(TileKind.track); Text("Effect").tag(TileKind.fx) }.pickerStyle(.segmented)
                .onChange(of: v.kind) { _, k in if k == .fx && t.wrappedValue.again == .stop { t.wrappedValue.again = .restart } }
            Text(v.kind == .fx
                 ? "Plays on top of everything. It never stops a track, and a track starting never stops it."
                 : "One track at a time: starting it replaces the track that is playing, with a crossfade if Crossfade is on.")
                .font(.system(size: 14)).foregroundStyle(.secondary)
        }
        Field(label: "Corner badge") {
            Picker("Badge", selection: t.badge) { Text("Number").tag(Badge.num); Text("Emoji").tag(Badge.emoji); Text("None").tag(Badge.none) }.pickerStyle(.segmented)
            if v.badge == .emoji {
                HStack(spacing: 12) {
                    EmojiField(text: t.emoji).frame(width: 96, height: 52)
                    Text("Tap the box and pick any emoji from the keyboard. Short text or a number works too.")
                        .font(.system(size: 14)).foregroundStyle(.secondary)
                }
            }
        }
        Field(label: "Key") { KeyRow(store: store, id: v.id) }
        Field(label: "Sound") {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(fileLabel(v)).font(.system(size: 14)).lineLimit(2)
                    Text(v.trimmed ? "Trimmed: \(clock1(v.start)) to \(clock1(v.endTime)), plays \(clock1(v.length))" : "Plays in full, " + clock(v.duration))
                        .font(.system(size: 13)).foregroundStyle(.secondary)
                }
                Spacer()
            }
            HStack {
                Button { showTrim = true } label: { Label("Trim", systemImage: "scissors").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent)
                Button { store.importMode = .replace(v.id); store.showImporter = true } label: { Text("Replace file").frame(maxWidth: .infinity) }.buttonStyle(.bordered)
            }
        }
        if store.lib.boards.count > 1 {
            Field(label: "Deck") {
                Menu {
                    ForEach(Array(store.lib.boards.enumerated()), id: \.element.id) { j, b in
                        if j != store.cur { Button(b.name) { store.moveTile(v.id, toBoard: j) } }
                    }
                } label: { Label("Move to another deck", systemImage: "arrow.right.square").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
            }
        }
        Field(label: "Color") {
            HStack(spacing: isPhone ? 5 : 8) {
                ForEach(0..<th.palette.count, id: \.self) { i in
                    Circle().fill(th.rgb(i).color).frame(width: isPhone ? 21 : 30, height: isPhone ? 21 : 30)
                        .overlay(Circle().stroke(Color.primary, lineWidth: v.color == i ? 3 : 0).padding(-4))
                        .onTapGesture { t.wrappedValue.color = i }
                }
            }.padding(.vertical, 4)
        }
        Field(label: "Volume  \(Int(v.volume * 100))%") { Slider(value: t.volume, in: 0...1.5, step: 0.05) }
        Field(label: "Tap while playing") {
            Picker("Again", selection: t.again) { Text("Stop").tag(Again.stop); Text("Fade out").tag(Again.fade); Text("Restart").tag(Again.restart) }.pickerStyle(.segmented)
        }
        Field(label: "When it ends") {
            Picker("Loop", selection: t.loop) { Text("Stop").tag(false); Text("Loop").tag(true) }.pickerStyle(.segmented)
        }
        Field(label: "Fade in  \(String(format: "%.1f", v.fadeIn)) s") { Slider(value: t.fadeIn, in: 0...10, step: 0.5) }
        Field(label: "Fade out  \(String(format: "%.1f", v.fadeOut)) s") { Slider(value: t.fadeOut, in: 0...10, step: 0.5) }
        Button(role: .destructive) { confirmTile = true } label: { Text("Remove from deck").frame(maxWidth: .infinity) }
            .buttonStyle(.bordered).controlSize(.large).tint(th.danger).padding(.top, 8)
    }

    @ViewBuilder private func boardEditor(_ b: Binding<Board>) -> some View {
        Text("Deck").font(.system(size: 22, weight: .bold))
        Field(label: "Name") { TextField("Name", text: b.name).textFieldStyle(.plain).font(.system(size: 18)).padding(.horizontal, 12).frame(height: 44).background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.1))) }
        Field(label: "Columns") {
            Picker("Columns", selection: Binding(get: { b.wrappedValue.cols }, set: { store.setGrid(cols: $0, rows: b.wrappedValue.rows) })) {
                ForEach(3...8, id: \.self) { Text("\($0)").tag($0) }
            }.pickerStyle(.segmented)
        }
        Field(label: "Rows") {
            Picker("Rows", selection: Binding(get: { b.wrappedValue.rows }, set: { store.setGrid(cols: b.wrappedValue.cols, rows: $0) })) {
                ForEach(2...6, id: \.self) { Text("\($0)").tag($0) }
            }.pickerStyle(.segmented)
        }
        Text("\(b.wrappedValue.cols) × \(b.wrappedValue.rows) grid, \(b.wrappedValue.cells) cells, \(b.wrappedValue.tiles.count) tiles. Tiles can sit in any cell; empty cells stay empty in the playback view.")
            .font(.system(size: 14)).foregroundStyle(.secondary)
        Field(label: "Playback") {
            Picker("Playback", selection: b.autoplay) { Text("Tap to play").tag(false); Text("Play through").tag(true) }.pickerStyle(.segmented)
            Text(b.wrappedValue.autoplay
                 ? "Start any track and the deck keeps going: when it ends the next track starts, in reading order, and after the last one it goes back to the first. With Crossfade on, each track fades into the next over the crossfade time. Effect tiles and looping tiles are skipped. Stop all, Fade out, or a tap on the playing tile ends it."
                 : "Each tile plays once when tapped. Switch to Play through for a background music deck that runs nonstop.")
                .font(.system(size: 14)).foregroundStyle(.secondary)
        }
        Field(label: "Corner badges on this deck") {
            HStack {
                Button("All numbers") { for i in b.wrappedValue.tiles.indices { b.wrappedValue.tiles[i].badge = .num } }.buttonStyle(.bordered)
                Button("All off") { for i in b.wrappedValue.tiles.indices { b.wrappedValue.tiles[i].badge = .none } }.buttonStyle(.bordered)
            }
        }
        Text("To switch decks on and off, reorder them or save sets of decks, open Settings.")
            .font(.system(size: 14)).foregroundStyle(.secondary)
        Button(role: .destructive) { confirmBoard = true } label: { Text("Delete deck").frame(maxWidth: .infinity) }
            .buttonStyle(.bordered).controlSize(.large).tint(th.danger).padding(.top, 8)
    }
}

/// Settings: a sidebar of sections on the left, one grouped list per section on the right.
enum SettingsPage: String, CaseIterable, Identifiable {
    case look, tiles, keys, sound, mixer, surfaces, device, about
    var id: String { rawValue }
    var title: String {
        switch self {
        case .look: "Look and decks"
        case .tiles: "Playing tiles"
        case .keys: "Keyboard"
        case .sound: "Sound"
        case .mixer: "Mixer"
        case .surfaces: "Control surfaces"
        case .device: "This device"
        case .about: "About and credits"
        }
    }
    /// A little space after this entry in the sidebar.
    var gapAfter: Bool { self == .keys || self == (Player.choosesDevices ? .mixer : .sound) || self == .device }
}

struct SettingsSheet: View {
    @Bindable var store: Store
    var player: Player
    let th: Theme
    @Environment(\.dismiss) private var dismiss
    @State private var page: SettingsPage = .look
    @State private var linking = false

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 220)
            NavigationStack {
                content
                    .textCase(nil)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            }
            .id(page)
        }
        .tint(th.accent)
        .preferredColorScheme(Prefs.shared.appearance.scheme)
        .pageSized()
        .sheet(isPresented: $linking) {
            LinkSheet(th: th)
                .preferredColorScheme(Prefs.shared.appearance.scheme)
                .fittedSheet()
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Settings").font(.system(size: 20, weight: .bold)).padding(.horizontal, 12).padding(.top, isPhone ? 30 : 22).padding(.bottom, 14)
            ForEach(SettingsPage.allCases.filter { Player.choosesDevices || $0 != .mixer }) { p in
                let on = p == page
                Button { page = p } label: {
                    Text(p.title)
                        .font(.system(size: 16, weight: on ? .semibold : .regular))
                        .foregroundStyle(on ? Color.primary : Color.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(on ? Color.primary.opacity(0.1) : .clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if p.gapAfter { Color.clear.frame(height: 14) }
            }
            if !LinkClient.shared.active {
                Button { linking = true } label: {
                    Text("Link to a playback surface")
                        .font(.system(size: 14)).foregroundStyle(th.accent)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(.horizontal, 10)
        .background(Color(uiColor: .secondarySystemGroupedBackground).ignoresSafeArea())
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .look: LookPage(store: store)
        case .tiles: TilesPage()
        case .keys: KeysPage(store: store, th: th)
        case .sound: SoundPage(store: store, player: player, th: th)
        case .mixer: MixerPage(store: store, player: player, th: th)
        case .surfaces: ControlSurfacesPage(th: th)
        case .device: ThisDevicePage(th: th) { linking = true }
        case .about:
            Form {
                TipSection().quietRows()
                Section { NavigationLink("Credits for the demo music and effects") { CreditsView() } }.quietRows()
            }
            .task { await Tips.shared.load() }
            .navigationTitle(page.title)
        }
    }
}

/// A section that a later step fills in.
struct Placeholder: View {
    let title: String
    let lead: String
    var body: some View {
        Form {
            Lead(text: lead)
            Section { Text("Coming in a later step").foregroundStyle(.secondary) }.quietRows()
        }
        .navigationTitle(title)
    }
}

/// Skin, crossfade time, deck sets and the deck list: what Settings held before, unchanged.
struct LookPage: View {
    @Bindable var store: Store
    @State private var newSet = ""

    var body: some View {
        Form {
            if store.showingRemote {
                Lead(text: "These decks belong to \(LinkClient.shared.surfaceName). Change them there.")
            }
            Section {
                Picker("Skin", selection: $store.lib.skin) { ForEach(Skin.allCases) { Text($0.label).tag($0) } }.pickerStyle(.segmented)
                    .disabled(store.showingRemote)
                Picker("Appearance", selection: Binding(get: { Prefs.shared.appearance }, set: { Prefs.shared.appearance = $0 })) {
                    ForEach(Appearance.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
            } header: { Text("Skin") } footer: {
                Text("Every skin has a light and a dark version. Light or dark is kept on \(Link.here) only.")
            }
            .quietRows()
            Section {
                VStack(alignment: .leading) {
                    Text("Crossfade time  \(String(format: "%.1f", store.lib.xfSec)) s")
                    Slider(value: $store.lib.xfSec, in: 0.5...10, step: 0.5)
                }
            } footer: {
                Text("Used when Crossfade is on and one track replaces another. Effect tiles are never faded by it.")
            }
            .quietRows().disabled(store.showingRemote)
            Section {
                ForEach(store.lib.sets) { s in
                    let names = store.lib.boards.filter { s.boards.contains($0.id) }.map { $0.name }
                    let active = Set(store.lib.boards.filter { $0.enabled }.map { $0.id }) == Set(s.boards.filter { id in store.lib.boards.contains { $0.id == id } })
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(s.name).font(.headline)
                            Text(names.isEmpty ? "No decks" : names.joined(separator: ", ")).font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if active { Label("In use", systemImage: "checkmark").foregroundStyle(.secondary) }
                        else { Button("Use") { store.useSet(s) }.buttonStyle(.borderedProminent) }
                    }
                }
                .onDelete { store.lib.sets.remove(atOffsets: $0) }
                TextField("Name for a new set, for example Summer", text: $newSet)
                Button {
                    store.saveSet(newSet.trimmingCharacters(in: .whitespaces)); newSet = ""
                } label: { Label("Save the decks that are on now as a set", systemImage: "square.and.arrow.down") }
                    .disabled(newSet.trimmingCharacters(in: .whitespaces).isEmpty)
            } header: { Text("Deck sets") } footer: {
                Text("A set remembers which decks are switched on. Use switches the top bar to exactly those decks in one tap. Swipe a set left to delete it; the decks themselves stay.")
            }
            .quietRows().disabled(store.showingRemote)
            Section {
                ForEach($store.lib.boards) { $b in
                    Toggle(isOn: $b.enabled) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(b.name)
                            Text("\(b.tiles.count) tile\(b.tiles.count == 1 ? "" : "s")").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
                .onMove { store.moveBoards(from: $0, to: $1) }
                Button { store.addBoard() } label: { Label("New deck", systemImage: "plus") }
            } header: { Text("All decks") } footer: {
                Text("Switched-off decks are hidden from the top bar but keep all their tiles. Tap Edit at the top to drag decks into a different order.")
            }
            .quietRows().disabled(store.showingRemote)
        }
        .navigationTitle("Look and decks")
        .toolbar { ToolbarItem(placement: .cancellationAction) { EditButton().disabled(store.showingRemote) } }
        .onChange(of: store.lib.boards.map { $0.enabled }) { _, _ in store.fixCur() }
    }
}

extension View {
    /// A sheet as tall as what is in it, so a short step does not float in an empty panel.
    @ViewBuilder func fittedSheet() -> some View {
        if #available(iOS 18.0, *) { fixedSize(horizontal: false, vertical: true).presentationSizing(.fitted) }
        else { frame(maxHeight: .infinity, alignment: .top) }
    }
    /// A roomy sheet on iPad instead of the small form-sheet default.
    @ViewBuilder func pageSized() -> some View {
        if #available(iOS 18.0, *) { presentationSizing(.page) } else { self }
    }
}

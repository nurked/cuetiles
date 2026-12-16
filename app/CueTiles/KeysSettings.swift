import SwiftUI

/// A label on the left, quiet words on the right.
struct InfoRow: View {
    let label: String
    let value: String
    var body: some View {
        HStack(spacing: 14) {
            Text(label)
            Spacer(minLength: 12)
            Text(value).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
        }
    }
}

// MARK: Settings, Playing tiles

struct TilesPage: View {
    @Bindable private var prefs = Prefs.shared

    var body: some View {
        Form {
            Section {
                if !Player.choosesDevices { HStack(spacing: 14) {
                    Text("A tap")
                    Spacer()
                    Picker("A tap", selection: $prefs.tapPlays) {
                        Text("Does nothing").tag(false)
                        Text("Plays in the hall").tag(true)
                    }
                    .pickerStyle(.segmented).fixedSize()
                } } else { InfoRow(label: "A click", value: "Plays in the hall") }
                InfoRow(label: "A flick up", value: "Plays in the hall")
                InfoRow(label: "A flick down", value: Player.choosesDevices ? "Previews" : "Previews, when this iPad is linked to a playback surface")
            } header: { Text("On a touch screen") } footer: {
                Text("With \"Does nothing\", a brush of the hand cannot start a track. This setting is kept per device.")
            }
            .quietRows()
            Section("With a mouse") {
                InfoRow(label: "A click", value: "Plays in the hall")
                InfoRow(label: "Shift and a click", value: "Previews")
            }
            .quietRows()
        }
        .navigationTitle("Playing tiles")
    }
}

// MARK: Settings, Keyboard

struct KeysPage: View {
    @Bindable var store: Store
    let th: Theme
    @Bindable private var prefs = Prefs.shared

    var body: some View {
        let b = store.board
        Form {
            Lead(text: "Play tiles from the keys. Each tile shows its key where its number or emoji was.")
            Section {
                Toggle("Play tiles with the keyboard", isOn: $prefs.keysOn)
                Picker("Show keys on tiles", selection: $prefs.showKeys) {
                    ForEach(ShowKeys.allCases) { Text($0.label).tag($0) }
                }
            }
            .quietRows()
            Section {
                HStack(spacing: 14) {
                    Text("Keys")
                    Spacer()
                    Picker("Keys", selection: Binding(get: { store.board.keysByHand }, set: { store.setKeysByHand($0) })) {
                        Text("Follow the grid").tag(false)
                        Text("Set by hand").tag(true)
                    }
                    .pickerStyle(.segmented).fixedSize()
                }
                .disabled(store.showingRemote)
                KeyboardPicture(lit: Set(b.tiles.compactMap { store.keyUsage($0, in: b) }), th: th)
                Text(b.keysByHand
                     ? "The lit keys are the ones set by hand on \(b.name)."
                     : "\(b.name) is \(b.cols) across and \(b.rows) down, so it uses the lit keys.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } header: { Text("Which key plays which tile") } footer: {
                Text("The keyboard is laid over the grid: the number row is the top row of tiles, Q to P the second, A to L the third, Z to M the fourth. Move a tile and its key moves with it. Keys go by where they sit, not by the letter, so a Russian or French layout works the same and the tile shows the letter printed on your key. Grid rows five and six have no key unless you set one by hand.")
            }
            .quietRows()
            Section {
                Button { store.startAssigning() } label: {
                    HStack(spacing: 14) {
                        Text("Assign keys on this deck")
                        Spacer(minLength: 12)
                        Text("Click a tile, press a key, the next tile is ready").foregroundStyle(.secondary).multilineTextAlignment(.trailing)
                    }
                }
                .disabled(store.showingRemote || !Prefs.shared.keyboardConnected)
                Button("Put this deck back on the grid keys") { store.setKeysByHand(false) }
                    .disabled(!b.keysByHand || store.showingRemote)
            } header: { Text("Set by hand") } footer: {
                Text("One tile can also get its key in its own panel in Edit. Keys are kept per deck.")
            }
            .quietRows()
            Section {
                InfoRow(label: "A key", value: "Plays in the hall")
                InfoRow(label: "Shift and a key", value: "Previews")
                InfoRow(label: "The same key again", value: "What the tile is set to: stop, restart or nothing")
                InfoRow(label: "Esc", value: "Stop all")
                InfoRow(label: "Space", value: "Fade out")
                Picker("F1 to F12", selection: $prefs.fKeys) {
                    ForEach(FKeys.allCases) { Text($0.label).tag($0) }
                }
            } header: { Text("What a key does") } footer: {
                Text("Keys are ignored while you are in Edit or typing in a field, and a held key does not repeat.")
            }
            .quietRows()
        }
        .navigationTitle("Keyboard")
    }
}

/// The four key rows, with the keys a deck uses lit. Rounded squares, no borders.
struct KeyboardPicture: View {
    let lit: Set<Int>
    let th: Theme
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(0..<KeyMap.rows.count, id: \.self) { r in
                HStack(spacing: 6) {
                    ForEach(0..<KeyMap.rows[r].count, id: \.self) { c in
                        let u = KeyMap.rows[r][c].rawValue
                        let on = lit.contains(u)
                        Text(KeyMap.label(u))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(on ? Color.primary : Color.secondary)
                            .frame(width: 36, height: 36)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(on ? th.accent.opacity(0.5) : Color.primary.opacity(0.07)))
                    }
                }
            }
        }
        .padding(.vertical, 6)
    }
}

// MARK: a tile's key, in its Edit panel

struct KeyRow: View {
    @Bindable var store: Store
    let id: UUID

    var body: some View {
        let b = store.lib.boards.first { $0.tiles.contains { $0.id == id } }
        let u = b.flatMap { b in b.tiles.first { $0.id == id }.flatMap { store.keyUsage($0, in: b) } }
        HStack(spacing: 10) {
            if store.keyWait == id {
                Text("Press a key").font(.system(size: 17)).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { store.keyWait = nil }.buttonStyle(.bordered)
            } else {
                Text(u.map(KeyMap.label) ?? "None").font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(u == nil ? Color.secondary : Color.primary)
                Spacer()
                Button("Set") { endTyping(); store.keyWait = id }.buttonStyle(.bordered)
                Button("Clear") { store.setKey(nil, for: id) }.buttonStyle(.bordered).disabled(u == nil)
            }
        }
        if b?.keysByHand == false {
            Text("This deck follows the grid. Set or Clear puts it on keys set by hand.")
                .font(.system(size: 14)).foregroundStyle(.secondary)
        }
    }
}

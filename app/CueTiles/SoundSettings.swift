import SwiftUI

// MARK: small pieces

extension OutputState {
    /// The words next to the glyph in a list row.
    var rowText: String {
        switch self {
        case .fallback(let n, let m): "\(n), \(m) not here"
        case .stopped(let m): "Stopped, \(m) not here"
        default: device
        }
    }
}

extension Theme {
    func color(_ t: OutputState.Tone) -> Color { t == .ok ? ok : t == .warn ? warn : danger }
}

/// ● USB Audio CODEC
struct StateLabel: View {
    let state: OutputState?
    let th: Theme
    var body: some View {
        if let s = state {
            HStack(spacing: 6) {
                Text(s.glyph).foregroundStyle(th.color(s.tone))
                if case .file(let since) = s {
                    // a recording shows how long it has been running
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        Text("A sound file, recording \(clock(ctx.date.timeIntervalSince(since)))").foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
                    }
                } else {
                    Text(s.rowText).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
    }
}

/// A thin level meter. Peak in, drawn on a 60 dB scale.
struct Meter: View {
    let peak: Float
    let th: Theme
    var width: CGFloat = 64
    var body: some View {
        let db = 20 * log10(max(peak, 0.000_001))
        let f = CGFloat(max(0, min(1, (db + 60) / 60)))
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 3).fill(Color.primary.opacity(0.14))
            RoundedRectangle(cornerRadius: 3).fill(th.ok).frame(width: width * f)
        }
        .frame(width: width, height: 6)
        .animation(.linear(duration: 0.07), value: f)
    }
}
/// Separate views so only the meter redraws 15 times a second.
struct OutputMeter: View {
    var player: Player
    let id: UUID
    let th: Theme
    var body: some View { Meter(peak: player.outputLevels[id] ?? 0, th: th) }
}
struct InputMeter: View {
    var player: Player
    let th: Theme
    var body: some View { Meter(peak: player.inputLevel, th: th) }
}

/// Label left, meter and slider right.
struct LevelRow: View {
    let label: String
    @Binding var value: Double
    let meter: AnyView
    var body: some View {
        HStack(spacing: 14) {
            Text(label)
            Spacer()
            meter
            Slider(value: $value, in: 0...1).frame(width: 170)
        }
    }
}

struct Choice: Hashable { let tag: String; let label: String }

/// The devices an output can go to: the system's output, every output device, a chosen device that is
/// missing now, and on request a sound file and Nowhere. "" stands for the system's output.
func deviceChoices(_ o: Output, _ player: Player, file: Bool, nowhere: Bool) -> [Choice] {
    var c = [Choice(tag: "", label: "System output")]
    c += player.outputDevices.map { Choice(tag: $0.uid, label: $0.name) }
    if let uid = o.deviceUID, !uid.hasPrefix("@"), !player.outputDevices.contains(where: { $0.uid == uid }) {
        c.append(Choice(tag: uid, label: "\(o.deviceName ?? "The chosen device"), not here now"))
    }
    if file { c.append(Choice(tag: Output.toFile, label: "A sound file on this Mac")) }
    if nowhere { c.append(Choice(tag: Output.nowhere, label: "Nowhere")) }
    return c
}
func fallbackChoices(_ o: Output, _ player: Player) -> [Choice] {
    var c = [Choice(tag: Output.stopAndTell, label: "Stop and tell me")]
    c += player.outputDevices.filter { $0.uid != o.deviceUID }.map { Choice(tag: $0.uid, label: $0.name) }
    if !o.fallback.hasPrefix("@"), !player.outputDevices.contains(where: { $0.uid == o.fallback }) {
        c.append(Choice(tag: o.fallback, label: "\(o.fallbackName ?? "A device"), not here now"))
    }
    c.append(Choice(tag: Output.nowhere, label: "Nowhere"))
    return c
}

extension Store {
    func outputIndex(_ id: UUID) -> Int? { lib.outputs.firstIndex { $0.id == id } }
    /// Send an output to a device ("" = the system's output), remembering the device's name for when it is missing.
    func setDevice(_ id: UUID, _ tag: String, devices: [AudioDevice]) {
        guard let i = outputIndex(id) else { return }
        lib.outputs[i].deviceUID = tag.isEmpty ? nil : tag
        if let d = devices.first(where: { $0.uid == tag }) { lib.outputs[i].deviceName = d.name }
    }
    func setFallback(_ id: UUID, _ tag: String, devices: [AudioDevice]) {
        guard let i = outputIndex(id) else { return }
        lib.outputs[i].fallback = tag
        if let d = devices.first(where: { $0.uid == tag }) { lib.outputs[i].fallbackName = d.name }
    }
    func micName(_ player: Player) -> String {
        guard let uid = lib.micDeviceUID else { return "the mic" }
        return player.inputDevices.first { $0.uid == uid }?.name ?? "the mic"
    }
}

/// A grey lead line under a page's title.
struct Lead: View {
    let text: String
    var body: some View {
        Section { Text(text).font(.subheadline).foregroundStyle(.secondary) }
            .listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
    }
}

extension View {
    /// Rows without separator lines.
    func quietRows() -> some View { listRowSeparator(.hidden) }
}

// MARK: Sound

struct SoundPage: View {
    @Bindable var store: Store
    var player: Player
    let th: Theme

    var body: some View {
        if Player.choosesDevices { full } else { oneOutput }
    }

    /// An iPad has one sound output, picked by iPadOS, so there is nothing to route: only a level.
    private var oneOutput: some View {
        let linked = store.showingRemote
        let id = linked ? Output.previewID : Output.hallID
        return Form {
            Lead(text: "On an iPad all sound goes to one place, the output iPadOS picks: the speaker, headphones, or whatever is plugged in.")
            if let i = store.outputIndex(id) {
                Section {
                    LevelRow(label: linked ? "Preview level" : "Level", value: $store.lib.outputs[i].level, meter: AnyView(OutputMeter(player: player, id: id, th: th)))
                } footer: {
                    Text(linked
                         ? "The hall plays on \(LinkClient.shared.surfaceName). Its outputs, levels and mic are set there. Previews play here."
                         : "The Master slider on the playing screen scales this too. A private preview, several outputs and a mic to the hall need a Mac: link this iPad to a Mac running \(appName) and the iPad becomes its control surface.")
                }
                .quietRows()
            }
        }
        .navigationTitle("Sound")
    }

    private var full: some View {
        Form {
            Lead(text: "Outputs are directions. Each one goes to a device you choose and keeps working if that device leaves.")
            Section {
                ForEach(store.lib.outputs) { o in
                    NavigationLink {
                        OutputPage(store: store, player: player, th: th, id: o.id)
                    } label: {
                        HStack {
                            Text(o.name)
                            Spacer(minLength: 16)
                            StateLabel(state: player.outputStates[o.id], th: th)
                        }
                    }
                }
                Button("Add an output") { _ = store.lib.addOutput() }
            } header: { Text("Outputs") } footer: {
                if player.previewInHall {
                    Text("Preview and Hall are on the same device now, so the audience hears every preview. Give Preview its own device, for example headphones.").foregroundStyle(th.warn)
                }
                Text("What each output carries is set in Mixer. Until you change it, Hall carries tracks, effects and the mic, and Preview carries previews.")
            }
            .quietRows()
            if Player.hasMic { Section {
                Toggle("Send the mic to the hall", isOn: Binding(get: { player.micOn }, set: { player.setMic($0) }))
                if Player.choosesDevices {
                    Picker("Mic", selection: Binding(get: { store.lib.micDeviceUID ?? "" }, set: { store.lib.micDeviceUID = $0.isEmpty ? nil : $0 })) {
                        Text("System input").tag("")
                        ForEach(player.inputDevices) { Text($0.name).tag($0.uid) }
                        if let uid = store.lib.micDeviceUID, !player.inputDevices.contains(where: { $0.uid == uid }) {
                            Text("A mic that is not here now").tag(uid)
                        }
                    }
                }
                LevelRow(label: "Level", value: $store.lib.micLevel, meter: AnyView(InputMeter(player: player, th: th)))
                if Player.choosesDevices {
                    Toggle("Cut feedback howl", isOn: Binding(get: { Prefs.shared.micGuard }, set: { Prefs.shared.micGuard = $0 }))
                    if Prefs.shared.micGuard, !player.howls.isEmpty {
                        HStack {
                            Text("Cut so far: " + player.howls.sorted().map { $0 >= 1000 ? String(format: "%.1f kHz", $0 / 1000) : "\(Int($0)) Hz" }.joined(separator: ", "))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Start over") { player.forgetHowls() }
                        }
                    }
                }
                Toggle("Lower the music while I speak", isOn: $store.lib.duckOn)
                if store.lib.duckOn {
                    Picker("By how much", selection: $store.lib.duckAmount) {
                        ForEach(DuckAmount.allCases) { Text($0.label).tag($0) }
                    }
                }
            } header: { Text("Mic") } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if let p = player.micProblem { Text(p).foregroundStyle(th.warn) }
                    Text("The mic is always off when \(appName) opens, so it cannot howl by surprise.")
                }
            }
            .quietRows() }
        }
        .navigationTitle("Sound")
    }
}

struct OutputPage: View {
    @Bindable var store: Store
    var player: Player
    let th: Theme
    let id: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var confirmRemove = false

    var body: some View {
        if let i = store.outputIndex(id) {
            let o = store.lib.outputs[i]
            let state = player.outputStates[id]
            Form {
                Section {
                    if Player.choosesDevices {
                        Picker("Device", selection: Binding(get: { o.deviceUID ?? "" }, set: { store.setDevice(id, $0, devices: player.outputDevices) })) {
                            ForEach(deviceChoices(o, player, file: true, nowhere: true), id: \.self) { Text($0.label).tag($0.tag) }
                        }
                        Picker("If that device is missing", selection: Binding(get: { o.fallback }, set: { store.setFallback(id, $0, devices: player.outputDevices) })) {
                            ForEach(fallbackChoices(o, player), id: \.self) { Text($0.label).tag($0.tag) }
                        }
                    } else {
                        HStack {
                            Text("Device")
                            Spacer()
                            Text("This device's output, chosen by iPadOS").foregroundStyle(.secondary)
                        }
                    }
                } header: { Text("Where it goes") } footer: {
                    if let s = state {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(s.glyph).foregroundStyle(th.color(s.tone))
                            if case .file(let since) = s {
                                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                                    Text("Recording to a sound file in Recordings, \(clock(ctx.date.timeIntervalSince(since))) so far.")
                                }
                            } else {
                                Text(s.sentence)
                            }
                        }
                    }
                }
                .quietRows()
                Section("Level") {
                    LevelRow(label: "Output level", value: $store.lib.outputs[i].level, meter: AnyView(OutputMeter(player: player, id: id, th: th)))
                    if o.fixed == .hall {
                        Text("The Master slider on the playing screen scales this too.").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .quietRows()
                Section("Name") {
                    if o.fixed != nil {
                        HStack {
                            Text(o.name)
                            Spacer()
                            Text("Hall and Preview cannot be renamed or removed").foregroundStyle(.secondary)
                        }
                    } else {
                        TextField("Name", text: $store.lib.outputs[i].name)
                    }
                }
                .quietRows()
                if o.fixed == nil {
                    Section {
                        Button("Remove this output") { confirmRemove = true }.foregroundStyle(th.danger)
                    }
                    .quietRows()
                }
            }
            .navigationTitle(o.name)
            .alert("Remove \(o.name)?", isPresented: $confirmRemove) {
                Button("Remove", role: .destructive) { dismiss(); store.lib.removeOutput(id) }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Whatever was sent to it stops going anywhere. The sounds themselves are not touched.") }
        }
    }
}

// MARK: Mixer

struct MixerPage: View {
    @Bindable var store: Store
    var player: Player
    let th: Theme

    var body: some View {
        let outs = store.lib.outputs
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("What goes into each output. Tap a bar to switch that send on or off, drag along it to set the level. Most shows never need this page.")
                    .font(.subheadline).foregroundStyle(.secondary)
                ScrollView(.horizontal, showsIndicators: true) {
                    Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                        GridRow {
                            Color.clear.frame(width: 110, height: 1)
                            ForEach(outs) { o in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(o.name).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                                    Text(player.outputStates[o.id]?.device ?? "").font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                                }
                                .frame(width: 140, alignment: .leading)
                            }
                        }
                        ForEach(Source.allCases) { src in
                            GridRow {
                                Text(src.label).font(.system(size: 16, weight: .semibold)).frame(width: 110, alignment: .leading)
                                ForEach(outs) { o in
                                    let s = store.lib.send(src, o.id)
                                    SendBar(on: s.on, level: s.level, tint: th.accent.opacity(0.55)) { on, lv in
                                        store.lib.setSend(src, o.id, on: on, level: lv)
                                    }
                                    .frame(width: 140)
                                }
                            }
                        }
                        GridRow {
                            Text("Output level").font(.system(size: 13)).foregroundStyle(.secondary).frame(width: 110, alignment: .leading)
                            ForEach(outs) { o in
                                SendBar(on: true, level: o.level, tint: Color.primary.opacity(0.22), toggles: false) { _, lv in
                                    if let i = store.outputIndex(o.id) { store.lib.outputs[i].level = lv }
                                }
                                .frame(width: 140)
                            }
                        }
                    }
                    .padding(.bottom, 8)
                }
                Text("The same track on two separate devices can be a few milliseconds apart, since each device keeps its own clock. It is not heard in different rooms.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Mixer")
    }
}

/// One mixer cell: a bar as long as the level. A tap switches it on or off; a drag sets the level.
struct SendBar: View {
    let on: Bool
    let level: Double
    let tint: Color
    var toggles = true
    let set: (Bool, Double) -> Void
    @State private var dragging = false

    var body: some View {
        GeometryReader { g in
            let w = max(1, g.size.width)
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.07))
                Rectangle().fill(tint).frame(width: on ? w * CGFloat(level) : 0)
                Text(on ? "\(Int((level * 100).rounded()))" : "Off")
                    .font(.system(size: 14)).monospacedDigit()
                    .foregroundStyle(on ? Color.primary : Color.secondary)
                    .padding(.leading, 12)
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { d in
                    if dragging || abs(d.translation.width) > 6 {
                        dragging = true
                        let f = Double(max(0, min(1, d.location.x / w)))
                        set(true, (f * 100).rounded() / 100)
                    }
                }
                .onEnded { _ in
                    if !dragging && toggles { set(!on, level) }
                    dragging = false
                })
        }
        .frame(height: 40)
    }
}

// MARK: facts on the playing screen

/// One quiet fact at the bottom: a small label, a value, maybe a warning. Tap opens a small menu.
struct Fact<Menu: View>: View {
    let th: Theme
    let label: String
    let value: String
    var warning: String? = nil
    @ViewBuilder let menu: () -> Menu
    @State private var open = false

    var body: some View {
        Button { open = true } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(label).font(th.font(13, .medium)).foregroundStyle(th.dim)
                Text(value).font(th.font(16)).foregroundStyle(th.text).lineLimit(1)
                if let warning { Text(warning).font(th.font(12, .medium)).foregroundStyle(th.warn).lineLimit(1) }
            }
            .frame(maxWidth: 200, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $open) {
            menu()
                .padding(8)
                .frame(minWidth: 290, alignment: .leading)
                .environment(\.colorScheme, th.light ? .light : .dark)
                .tint(th.accent)
        }
    }
}

/// A row in a fact's menu: a check, then the words.
struct MenuRow: View {
    let checked: Bool
    let label: String
    let th: Theme
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(checked ? "✓" : "").frame(width: 16).foregroundStyle(th.accent)
                Text(label).foregroundStyle(.primary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Device menu of an output, opened from its fact.
struct OutputMenu: View {
    @Bindable var store: Store
    var player: Player
    let th: Theme
    let id: UUID
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if Player.choosesDevices, let i = store.outputIndex(id) {
                let o = store.lib.outputs[i]
                ForEach(deviceChoices(o, player, file: false, nowhere: o.fixed != .hall), id: \.self) { c in
                    MenuRow(checked: (o.deviceUID ?? "") == c.tag, label: c.label, th: th) {
                        store.setDevice(id, c.tag, devices: player.outputDevices); dismiss()
                    }
                }
            } else {
                Text("This device's output, chosen by iPadOS").padding(.horizontal, 12).padding(.vertical, 9)
            }
            Text("More in Settings, Sound").font(.system(size: 13)).foregroundStyle(.secondary).padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 4)
        }
    }
}

struct MicMenu: View {
    @Bindable var store: Store
    var player: Player
    let th: Theme
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            MenuRow(checked: player.micOn, label: "Send \(store.micName(player)) to the hall", th: th) { player.setMic(!player.micOn) }
            if let p = player.micProblem {
                Text(p).font(.system(size: 13)).foregroundStyle(th.warn).padding(.horizontal, 12).padding(.top, 6).fixedSize(horizontal: false, vertical: true)
            }
            Text("Always off when \(appName) opens").font(.system(size: 13)).foregroundStyle(.secondary).padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 4)
        }
        .frame(maxWidth: 340, alignment: .leading)
    }
}

/// Hall goes to …, Preview goes to …, Mic: the quiet facts on the playing screen.
struct SoundFacts: View {
    @Bindable var store: Store
    var player: Player
    let th: Theme

    var body: some View {
        HStack(alignment: .top, spacing: 22) {
            fact(Output.hallID, "Hall goes to")
            fact(Output.previewID, "Preview goes to")
            if Player.hasMic {
                Fact(th: th, label: "Mic", value: player.micOn ? "On, \(store.micName(player))" : "Off") {
                    MicMenu(store: store, player: player, th: th)
                }
            }
            let n = LinkServer.shared.linkedNow
            if n > 0 { PlainFact(th: th, label: "Control surfaces") { Text("\(n) linked") } }
        }
        .fixedSize()
    }
    private func fact(_ id: UUID, _ label: String) -> some View {
        let s = player.outputStates[id]
        let value = Player.choosesDevices ? (s?.device ?? "System output") : "This device's output"
        let shared = id == Output.previewID && player.previewInHall ? "Same as Hall: heard in the hall" : nil
        return Fact(th: th, label: label, value: value, warning: s?.warning ?? shared) {
            OutputMenu(store: store, player: player, th: th, id: id)
        }
    }
}

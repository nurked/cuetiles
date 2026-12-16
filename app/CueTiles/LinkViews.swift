import SwiftUI

// MARK: facts on the playing screen

/// A quiet fact without a menu: a small label and a value.
struct PlainFact<Value: View>: View {
    let th: Theme
    let label: String
    @ViewBuilder let value: () -> Value
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(th.font(13, .medium)).foregroundStyle(th.dim).lineLimit(1)
            value().font(th.font(16)).foregroundStyle(th.text).lineLimit(1)
        }
        .frame(maxWidth: 260, alignment: .leading)
    }
}

/// The bottom bar of a control surface: what plays in the hall over there, what previews here, the link;
/// then Stop preview, Fade out, Stop all.
struct LinkedBar: View {
    @Bindable var store: Store
    var player: Player
    let th: Theme

    var body: some View {
        let c = LinkClient.shared
        let a = Actions(store: store, player: player)
        let hall = c.hall.values.sorted { $0.started < $1.started }
        let s = c.summary
        // facts on top; under them one chip per sound in the hall, the same as on the playback surface: tap one to stop it
        VStack(alignment: .leading, spacing: 5) {
        HStack(alignment: .top, spacing: 30) {
            Fact(th: th, label: c.hallStale ? "In the hall, on \(c.surfaceName), last known" : "In the hall, on \(c.surfaceName)", value: hall.isEmpty ? "Nothing playing" : "\(hall.count) playing") {
                HallMenu(th: th)
            }
            PlainFact(th: th, label: "Preview, on \(Link.here)") { Text(player.previewing?.title ?? "Nothing") }
            PlainFact(th: th, label: "Link") {
                HStack(spacing: 6) {
                    Text(s.glyph).foregroundStyle(th.color(s.tone))
                    Text(s.words)
                }
            }
        }
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if hall.isEmpty { Text("Tap a tile to play it in the hall.").font(th.font(15, .medium)).foregroundStyle(th.dim).lineLimit(1).fixedSize() }
                VoiceChips(voices: hall, th: th, height: 44) { c.stopTile($0.tileID) }
            }
            .frame(height: 44)
        }
        .disabled(!c.canCommand).opacity(c.canCommand ? 1 : 0.5)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        Button("Stop preview") { a.stopPreview() }.buttonStyle(Btn(th: th, height: 68, dimmed: player.previewing == nil))
        Button("Fade out") { a.fadeOut() }.buttonStyle(Btn(th: th, height: 68))
        Button("Stop all") { a.stopAll() }.buttonStyle(Btn(th: th, lit: true, tint: th.danger, height: 68, size: 21))
    }
}

/// Opened from "In the hall": stop one tile, the playback surface's master level and mic.
struct HallMenu: View {
    let th: Theme
    @State private var master = LinkClient.shared.master
    @State private var sent = Date.distantPast

    var body: some View {
        let c = LinkClient.shared
        let hall = c.hall.values.sorted { $0.started < $1.started }
        VStack(alignment: .leading, spacing: 0) {
            ForEach(hall, id: \.tileID) { v in
                MenuRow(checked: false, label: "Stop \(v.title)", th: th) { c.stopTile(v.tileID) }
            }
            HStack(spacing: 12) {
                Text("Master")
                Slider(value: $master, in: 0...1) { editing in if !editing { c.setMaster(master) } }.frame(width: 170)
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .onChange(of: master) { _, v in
                if Date().timeIntervalSince(sent) > 0.1 { sent = Date(); c.setMaster(v) }
            }
            if c.micCan {
                MenuRow(checked: c.micOn, label: "Send \(c.surfaceName)'s mic to the hall", th: th) { c.setMic(!c.micOn) }
                if let p = c.micProblem {
                    Text(p).font(.system(size: 13)).foregroundStyle(th.warn).padding(.horizontal, 12).padding(.top, 4).fixedSize(horizontal: false, vertical: true)
                }
            }
            Text("These change \(c.surfaceName), not \(Link.here)").font(.system(size: 13)).foregroundStyle(.secondary)
                .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 4)
        }
        .frame(maxWidth: 360, alignment: .leading)
        .disabled(!c.canCommand)
    }
}

// MARK: Settings, Control surfaces (this device as a playback surface)

struct ControlSurfacesPage: View {
    let th: Theme

    var body: some View {
        let server = LinkServer.shared, client = LinkClient.shared
        Form {
            Lead(text: "Devices that can play and preview tiles on \(Link.here).")
            Section {
                Toggle("Let control surfaces link", isOn: Binding(get: { server.wanted && !client.active }, set: { server.setWanted($0) }))
                    .disabled(client.active)
                if client.active {
                    Text("This device is a control surface for \(client.surfaceName) now, so it cannot be a playback surface as well.")
                        .font(.subheadline).foregroundStyle(.secondary)
                } else if server.wanted, case .failed(let why) = server.status {
                    Text(why).font(.subheadline).foregroundStyle(th.warn)
                }
                if !client.active { HStack(spacing: 14) {
                    Text("Code for a new device")
                    Spacer()
                    Text(server.code).font(.system(size: 22, weight: .bold)).monospacedDigit().kerning(5)
                    Button("New code") { server.newCode() }.buttonStyle(.borderless)
                }
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Browser page")
                        Text("Open it on any phone or laptop on the same network").font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(server.status == .on ? "\(Link.localHost):\(server.httpPort)" : "Off")
                        .foregroundStyle(.secondary).textSelection(.enabled)
                } }
            } header: { Text("Linking") }
            .quietRows()
            Section {
                if server.devices.isEmpty {
                    Text("No device has linked yet. On an iPad, open \(appName), then Settings, and choose Link to a playback surface.")
                        .foregroundStyle(.secondary)
                }
                ForEach(server.devices.sorted { $0.linked < $1.linked }) { d in
                    NavigationLink { LinkedDevicePage(th: th, id: d.id) } label: {
                        HStack {
                            Text(d.kind == "browser" ? "\(d.name), in a browser" : d.name)
                            Spacer(minLength: 16)
                            DeviceStateLabel(th: th, device: d)
                        }
                    }
                }
            } header: { Text("Linked") } footer: {
                Text("Open a device to stop it copying sounds or to remove it.")
            }
            .quietRows()
        }
        .navigationTitle("Control surfaces")
    }
}

/// ● By cable, all sounds copied · ◐ By Wi-Fi, copying 7 of 34 · ○ Not here now, last seen yesterday
struct DeviceStateLabel: View {
    let th: Theme
    let device: LinkedDevice
    var body: some View {
        let (g, tone, words) = DeviceStateLabel.words(device)
        HStack(spacing: 6) {
            Text(g).foregroundStyle(th.color(tone))
            Text(words).foregroundStyle(.secondary).lineLimit(1)
        }
    }
    static func words(_ d: LinkedDevice) -> (String, OutputState.Tone, String) {
        guard let l = LinkServer.shared.live[d.id] else {
            return ("○", .danger, "Not here now, last seen \(Link.lastSeen(d.lastSeen))")
        }
        var w = l.via.label
        if !d.mayCopy { return ("●", .ok, w + ", not copying sounds") }
        if let have = l.have, let of = l.of, of > 0 {
            if have < of { return ("◐", .warn, "\(w), copying \(have) of \(of)") }
            w += ", all sounds copied"
        }
        return ("●", .ok, w)
    }
}

struct LinkedDevicePage: View {
    let th: Theme
    let id: String
    @Environment(\.dismiss) private var dismiss
    @State private var confirm = false

    var body: some View {
        let server = LinkServer.shared
        if let d = server.devices.first(where: { $0.id == id }) {
            Form {
                Section {
                    InfoRow(label: "Kind", value: Link.kindLabel(d.kind))
                    HStack { Text("Now"); Spacer(minLength: 12); DeviceStateLabel(th: th, device: d) }
                    InfoRow(label: "Linked since", value: d.linked.formatted(date: .abbreviated, time: .shortened))
                }
                .quietRows()
                Section {
                    Toggle("Let it copy sounds for preview", isOn: Binding(get: { d.mayCopy }, set: { server.setMayCopy(id, $0) }))
                } footer: {
                    Text("Without copies it can still play tiles in the hall, but it cannot preview them.")
                }
                .quietRows()
                Section {
                    Button("Remove \(d.name)") { confirm = true }.foregroundStyle(th.danger)
                } footer: {
                    Text("It stops playing tiles here at once. To link again it needs the code.")
                }
                .quietRows()
            }
            .navigationTitle(d.name)
            .alert("Remove \(d.name)?", isPresented: $confirm) {
                Button("Remove", role: .destructive) { dismiss(); server.remove(id) }
                Button("Cancel", role: .cancel) {}
            } message: { Text("It can no longer play tiles on \(Link.here) until it links again with the code.") }
        }
    }
}

// MARK: Settings, This device (this device as a control surface)

struct ThisDevicePage: View {
    let th: Theme
    let openLinking: () -> Void
    @Bindable private var client = LinkClient.shared
    @State private var name = Link.deviceName
    @State private var disk: (Int64, Int)?
    @State private var confirmForget = false
    @State private var confirmRemove = false

    var body: some View {
        let s = client.summary
        Form {
            Lead(text: "Shown on a control surface, including the browser page.")
            Section {
                TextField("Name", text: $name)
                    .onSubmit { saveName() }
            } header: { Text("Name") } footer: {
                Text("What other devices call \(Link.here).")
            }
            .quietRows()
            Section("Linked to") {
                if let l = client.link {
                    HStack(spacing: 14) {
                        Text(l.name)
                        Spacer(minLength: 12)
                        Text(s.glyph).foregroundStyle(th.color(s.tone))
                        Text(s.words).foregroundStyle(.secondary).lineLimit(1)
                    }
                    if client.phase == .removed {
                        Button("Link to \(l.name) again") { openLinking() }
                    } else if client.paused {
                        Button("Use \(l.name) again") { client.useAgain() }
                    } else {
                        Button("Use this device on its own") { client.useOnItsOwn() }
                    }
                    Button("Link to another playback surface") { openLinking() }
                    Button("Forget \(l.name)") { confirmForget = true }.foregroundStyle(th.danger)
                } else {
                    Text("Not linked. This device plays its own tiles.").foregroundStyle(.secondary)
                    Button("Link to a playback surface") { openLinking() }
                }
            }
            .quietRows()
            Section {
                Picker("Copy sounds", selection: $client.copyWhen) {
                    ForEach([CopyWhen.asap, .never]) { Text($0.label).tag($0) }
                }
                InfoRow(label: "On this device", value: disk.map { "\(Link.bytes($0.0)), \($0.1) sound\($0.1 == 1 ? "" : "s")" } ?? " ")
                Button("Remove copied sounds") { confirmRemove = true }
                    .foregroundStyle(th.danger)
                    .disabled((disk?.1 ?? 0) == 0)
            } header: { Text("Sounds kept for preview") } footer: {
                Text("Removing them frees \(Link.bytes(disk?.0 ?? 0)). The playback surface keeps its files, and they are copied again the next time you link. In a browser, the browser may also clear them by itself after a week without a visit.")
            }
            .quietRows()
        }
        .navigationTitle("This device")
        .onAppear { measure() }
        .onDisappear { saveName() }
        .onChange(of: client.have) { _, _ in measure() }
        .alert("Forget \(client.surfaceName)?", isPresented: $confirmForget) {
            Button("Forget", role: .destructive) { client.forget() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("This device goes back to its own tiles. Linking again needs a new code from \(client.surfaceName). Copied sounds stay until you remove them.") }
        .alert("Remove copied sounds?", isPresented: $confirmRemove) {
            Button("Remove", role: .destructive) { client.removeCopies(); measure() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Preview stops working here until the sounds are copied again.") }
    }

    private func measure() { LinkClient.copiesOnDisk { disk = ($0, $1) } }
    private func saveName() {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard n != Link.deviceName else { return }
        Link.deviceName = n
        name = Link.deviceName
        LinkServer.shared.nameChanged()
    }
}

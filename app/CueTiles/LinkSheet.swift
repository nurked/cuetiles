import SwiftUI

/// Linking happens once per device, so it is a sheet with three steps: pick a playback surface, enter its code,
/// then linked (with the copying of sounds under way). The code step is skipped when the surface already knows
/// this device.
struct LinkSheet: View {
    let th: Theme
    @Environment(\.dismiss) private var dismiss
    @State private var browser = SurfaceBrowser()
    @State private var picked: String?
    @State private var typing = false
    @State private var address = ""
    @State private var step = 0
    @State private var code = ""
    @State private var shakes = 0
    @FocusState private var codeFocus: Bool
    @FocusState private var addressFocus: Bool

    var body: some View {
        let c = LinkClient.shared
        VStack(alignment: .leading, spacing: 0) {
            switch step {
            case 0: pick(c)
            case 1: enterCode(c)
            default: linked(c)
            }
        }
        .padding(26)
        .frame(idealWidth: 560, maxWidth: 560, alignment: .leading)
        .tint(th.accent)
        .onAppear { browser.start() }
        .onDisappear {
            browser.stop()
            c.cancelPairing()
        }
        .onChange(of: c.pair) { _, p in
            switch p {
            case .needCode: step = 1; code = ""; codeFocus = true
            case .wrongCode: code = ""; withAnimation(.linear(duration: 0.4)) { shakes += 1 }
            case .linked: step = 2; codeFocus = false
            default: break
            }
        }
    }

    private func title(_ s: String) -> some View { Text(s).font(.system(size: 22, weight: .bold)).padding(.bottom, 4) }
    private func lead(_ s: String) -> some View {
        Text(s).font(.subheadline).foregroundStyle(.secondary).padding(.bottom, 14).fixedSize(horizontal: false, vertical: true)
    }
    private func ends<B: View>(@ViewBuilder _ b: () -> B) -> some View {
        HStack(spacing: 12) { Spacer(); b() }.padding(.top, 20)
    }

    // MARK: step 1, pick

    @ViewBuilder private func pick(_ c: LinkClient) -> some View {
        title("Link to a playback surface")
        lead("These are running \(appName) nearby.")
        if LinkServer.shared.linkedNow > 0 {
            Text("\(LinkServer.shared.linkedNow) control surface\(LinkServer.shared.linkedNow == 1 ? " is" : "s are") linked to \(Link.here) now. Linking \(Link.here) to another playback surface disconnects \(LinkServer.shared.linkedNow == 1 ? "it" : "them").")
                .font(.subheadline).foregroundStyle(th.warn).padding(.bottom, 12).fixedSize(horizontal: false, vertical: true)
        }
        VStack(alignment: .leading, spacing: 0) {
            if browser.found.isEmpty {
                Text("Looking…").foregroundStyle(.secondary).padding(.horizontal, 16).frame(minHeight: 46)
            }
            ForEach(browser.found) { f in
                Button { picked = f.id; typing = false } label: {
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(f.name)
                            Text(words(f)).font(.system(size: 13)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if picked == f.id { Text("✓").foregroundStyle(th.ok) }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 6).frame(minHeight: 46)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if typing {
                TextField("An address, for example macbook-pro.local", text: $address)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .focused($addressFocus)
                    .onSubmit { go(c) }
                    .padding(.horizontal, 16).frame(minHeight: 46)
            } else {
                Button { typing = true; picked = nil; addressFocus = true } label: {
                    Text("Enter an address").foregroundStyle(th.accent)
                        .padding(.horizontal, 16).frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.06)))
        status(c)
        ends {
            Button("Not now") { dismiss() }.buttonStyle(Btn(th: th, height: 46, size: 17))
            Button("Continue") { go(c) }.buttonStyle(Btn(th: th, lit: true, height: 46, size: 17))
                .disabled(c.pair == .connecting || (picked == nil && address.trimmingCharacters(in: .whitespaces).isEmpty))
        }
    }

    private func words(_ f: FoundSurface) -> String {
        let decks = "\(f.decks) deck\(f.decks == 1 ? "" : "s")"
        return f.via == .unknown ? decks : "\(f.via.label), \(decks)"
    }

    @ViewBuilder private func status(_ c: LinkClient) -> some View {
        switch c.pair {
        case .connecting:
            HStack(spacing: 8) { ProgressView(); Text("Linking").foregroundStyle(.secondary) }.padding(.top, 12)
        case .failed(let why):
            Text(why).font(.subheadline).foregroundStyle(th.warn).padding(.top, 12).fixedSize(horizontal: false, vertical: true)
        default: EmptyView()
        }
    }

    private func go(_ c: LinkClient) {
        if let id = picked, let f = browser.found.first(where: { $0.id == id }) { c.beginPairing(.found(f)) }
        else if typing, !address.trimmingCharacters(in: .whitespaces).isEmpty { c.beginPairing(.address(address)) }
    }

    // MARK: step 2, the code

    @ViewBuilder private func enterCode(_ c: LinkClient) -> some View {
        title("Enter the code")
        lead("\(c.pairName) is showing a six-digit code. You will not be asked again on this device.")
        ZStack(alignment: .leading) {
            HStack(spacing: 8) {
                ForEach(0..<6, id: \.self) { i in
                    let ch = i < code.count ? String(code[code.index(code.startIndex, offsetBy: i)]) : ""
                    Text(ch).font(.system(size: 26, weight: .semibold)).monospacedDigit()
                        .frame(width: 46, height: 58)
                        .background(RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(Color.primary.opacity(codeFocus && i == min(code.count, 5) ? 0.2 : 0.11)))
                }
            }
            TextField("", text: $code)
                .keyboardType(.numberPad).textContentType(.oneTimeCode)
                .focused($codeFocus)
                .foregroundStyle(.clear).tint(.clear)
                .frame(width: 326, height: 58)
                .opacity(0.02)
                .onChange(of: code) { _, v in
                    let d = String(v.filter { $0.isASCII && $0.isNumber }.prefix(6))
                    if d != v { code = d; return }
                    if d.count == 6 { c.enterCode(d) }
                }
        }
        .modifier(Shake(n: CGFloat(shakes)))
        .contentShape(Rectangle())
        .onTapGesture { codeFocus = true }
        .padding(.vertical, 6)
        if case .wrongCode = c.pair {
            Text("That code does not match").foregroundStyle(th.danger).padding(.top, 8)
        }
        status(c)
        ends {
            Button("Back") { c.cancelPairing(); step = 0 }.buttonStyle(Btn(th: th, height: 46, size: 17))
            Button("Link") { c.enterCode(code) }.buttonStyle(Btn(th: th, lit: true, height: 46, size: 17)).disabled(code.count < 6)
        }
    }

    // MARK: step 3, linked

    @ViewBuilder private func linked(_ c: LinkClient) -> some View {
        title("Linked to \(c.surfaceName)")
        lead("You can play tiles in the hall now. Preview needs a copy of each sound on this device.")
        ProgressView(value: c.of > 0 ? Double(c.have) / Double(c.of) : 0).tint(th.accent).padding(.vertical, 6)
        Text(copyLine(c)).font(.system(size: 13)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        ends {
            Button("Done") { dismiss() }.buttonStyle(Btn(th: th, lit: true, height: 46, size: 17))
        }
    }

    private func copyLine(_ c: LinkClient) -> String {
        if c.copyWhen == .never { return "Sounds are not copied to this device, so there is no preview here. Change it in This device." }
        if c.of == 0 { return "Waiting for the list of sounds" }
        if c.have >= c.of { return "All \(c.of) sounds copied" }
        if c.copyWhen == .cable && c.via != .cable { return "Sounds are copied only by cable. \(c.have) of \(c.of) are here." }
        return "Copying \(c.have) of \(c.of) sounds"
    }
}

/// A short side-to-side shake for a wrong code.
struct Shake: GeometryEffect {
    var n: CGFloat
    var animatableData: CGFloat {
        get { n }
        set { n = newValue }
    }
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 10 * sin(n * .pi * 6), y: 0))
    }
}

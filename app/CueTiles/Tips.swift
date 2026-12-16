import SwiftUI
import StoreKit

/// Optional tips through Apple's In-App Purchase. The app itself is free and has no ads.
@Observable final class Tips {
    static let ids = ["com.ifc.instacue.tip.small", "com.ifc.instacue.tip.medium", "com.ifc.instacue.tip.large"]
    var products: [Product] = []
    var loaded = false
    var thanks = false
    var problem: String?
    @ObservationIgnored private var updates: Task<Void, Never>?

    init() {
        // finish tips that completed outside the purchase call (Ask to Buy, interrupted purchases)
        updates = Task.detached {
            for await r in Transaction.updates { if case .verified(let t) = r { await t.finish() } }
        }
    }
    @MainActor func load() async {
        guard !loaded else { return }
        products = ((try? await Product.products(for: Tips.ids)) ?? []).sorted { $0.price < $1.price }
        loaded = true
    }
    @MainActor func buy(_ p: Product) async {
        do {
            if case .success(let v) = try await p.purchase(), case .verified(let t) = v {
                await t.finish()
                thanks = true
            }
        } catch { problem = error.localizedDescription }
    }
}

struct TipSection: View {
    @State private var tips = Tips()
    var body: some View {
        Section {
            if !tips.loaded {
                HStack { ProgressView(); Text("Loading…").foregroundStyle(.secondary) }
            } else if tips.products.isEmpty {
                Text("Tips are not available right now.").foregroundStyle(.secondary)
            } else {
                ForEach(tips.products, id: \.id) { p in
                    Button {
                        Task { await tips.buy(p) }
                    } label: {
                        HStack {
                            Text(p.displayName)
                            Spacer()
                            Text(p.displayPrice).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        } header: { Text("Support \(appName)") } footer: {
            Text("\(appName) is free, with no ads and nothing locked. If it is useful to you, a tip helps pay for future development. A tip unlocks nothing; it is only a thank-you.")
        }
        .task { await tips.load() }
        .alert("Thank you!", isPresented: $tips.thanks) { Button("OK", role: .cancel) {} } message: { Text("Your tip goes toward future development.") }
        .alert("The tip did not go through", isPresented: Binding(get: { tips.problem != nil }, set: { if !$0 { tips.problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(tips.problem ?? "") }
    }
}

/// Licence credits for the bundled demo music and effects. Several are Creative Commons Attribution, which requires this.
struct CreditsView: View {
    private let music = ["Monkeys Spinning Monkeys", "Sneaky Snitch", "Fluffing a Duck", "Carefree", "Pixel Peeker Polka", "Merry Go",
                         "Happy Boy End Theme", "Quirky Dog", "Run Amok", "Scheming Weasel", "Wallpaper", "Itty Bitty 8 Bit"]
    private let fx: [(String, String, String)] = [
        ("Sad trombone", "Joe Lamb, via soundbible.com", "CC BY 3.0"),
        ("Fanfare", "United States Air Force Heritage of America Band", "Public domain"),
        ("Applause", "Sandermotions, via freesound.org", "CC0"),
        ("Cheering", "starlite, via pdsounds.org", "Public domain"),
        ("Laughter", "lonemonk, via freesound.org", "CC BY 3.0"),
        ("Boing", "cfork, via freesound.org", "CC BY 4.0"),
        ("Fart", "JohnSumisu", "CC BY-SA 3.0"),
        ("Party blower", "Flo Sorg", "Public domain"),
        ("Train horn", "WeenyBeany", "CC BY 4.0"),
    ]
    var body: some View {
        Form {
            Section {
                ForEach(music, id: \.self) { Text("\u{201C}\($0)\u{201D}") }
            } header: { Text("Demo music") } footer: {
                Text("All by Kevin MacLeod (incompetech.com). Licensed under Creative Commons: By Attribution 4.0 License, http://creativecommons.org/licenses/by/4.0/. The tracks were converted to AAC and their volume was adjusted.")
            }
            .quietRows()
            Section {
                ForEach(fx, id: \.0) { f in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(f.0)
                        Text("\(f.1) · \(f.2)").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            } header: { Text("Sound effects") } footer: {
                Text("From Wikimedia Commons (commons.wikimedia.org). Each was trimmed, converted to AAC and had its volume adjusted. Licence texts: creativecommons.org/licenses/by/3.0, /by/4.0, /by-sa/3.0 and /publicdomain/zero/1.0.")
            }
            .quietRows()
        }
        .navigationTitle("Credits")
    }
}

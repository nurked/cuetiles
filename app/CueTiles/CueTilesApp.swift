import SwiftUI

@main
struct CueTilesApp: App {
    @State private var store: Store
    @State private var player: Player

    init() {
        Instance.claim()            // an older copy, if one runs, quits before this one opens sound or network
        _store = State(initialValue: Store())
        _player = State(initialValue: Player())
    }
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView(store: store, player: player)
                .statusBarHidden()
                .persistentSystemOverlays(.hidden)
                .preferredColorScheme(Prefs.shared.appearance.scheme)
                .onChange(of: scenePhase) { _, p in if p != .active { store.save() } }     // never lose the last edit
        }
        .commands { CommandGroup(replacing: .newItem) {} }       // one window: a second one would be a second set of keys
    }
}

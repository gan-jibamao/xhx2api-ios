import SwiftUI

@main
struct XHX2APIApp: App {
    @State private var session = SessionStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .tint(Accent.primary)
        }
    }
}

import SwiftUI

@main
struct AppLensApp: App {
    var body: some Scene {
        WindowGroup("应用透视") {
            ContentView()
        }
        .defaultSize(width: 1240, height: 800)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }

        Settings {
            SettingsView()
        }
    }
}

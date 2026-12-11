import SwiftUI

@main
struct GalaxyControlApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup("Galaxy Control") {
            ContentView()
                .environment(model)
                .frame(minWidth: 1_060, minHeight: 700)
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified(showsTitle: true))
        .defaultSize(width: 1_240, height: 820)
        .commands {
            CommandGroup(after: .newItem) {
                Button("Refresh Device") {
                    Task { await model.refreshAll(userInitiated: true) }
                }
                .keyboardShortcut("r", modifiers: .command)

                Button("Pair Over Wi-Fi…") {
                    model.showPairingSheet = true
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])

                Divider()

                Button("Take Screenshot") {
                    Task { await model.takeScreenshot() }
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])
            }
        }

        Settings {
            SettingsView()
                .environment(model)
                .frame(width: 780, height: 640)
        }
    }
}

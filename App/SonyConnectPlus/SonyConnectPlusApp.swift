import AppKit
import SwiftUI
import SonyKit

@main
struct SonyConnectPlusApp: App {
    @State private var store = HeadphonesStore()
    @State private var launched = false

    var body: some Scene {
        Window("Sony Connect+", id: "main") {
            Group {
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("-demoPanel") {
                    // The menu-bar panel in a window, for screenshots.
                    QuickControlsView().fixedSize()
                } else {
                    MainView()
                }
                #else
                MainView()
                #endif
            }
            .environment(store)
            .task { autoConnect() }
        }
        .defaultSize(width: 420, height: 860)
        .windowResizability(.contentMinSize)
        .windowBackgroundDragBehavior(.enabled)

        MenuBarExtra {
            QuickControlsView()
                .environment(store)
        } label: {
            MenuBarLabel(store: store)
        }
        .menuBarExtraStyle(.window)
    }

    /// On launch: the demo if asked for (`-demo` or SONYCONNECTPLUS_DEMO=1), else a Sony headset that's already
    /// connected. Nothing is picked for you when none is.
    private func autoConnect() {
        guard !launched else { return }
        launched = true
        let arguments = ProcessInfo.processInfo.arguments
        #if DEBUG
        if arguments.contains("-demoDisconnected") {
            applyDebugWindowSize(arguments)
            return
        }
        #endif
        if arguments.contains("-demo") || ProcessInfo.processInfo.environment["SONYCONNECTPLUS_DEMO"] == "1" {
            #if DEBUG
            applyDebugWindowSize(arguments)
            let states = value(after: "-demoState", in: arguments)?.split(separator: ",").map(String.init) ?? []
            store.connectDemo { [store] in store.applyDemoStates(states) }
            #else
            store.connectDemo()
            #endif
        } else if let headset = Headsets.preferred(), headset.isConnected {
            store.connect(to: headset)
        }
    }

    #if DEBUG
    private func value(after flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    /// `-demoWindow 420x900`: puts the window at that size on the main screen, for screenshots.
    private func applyDebugWindowSize(_ arguments: [String]) {
        guard let size = value(after: "-demoWindow", in: arguments)?.split(separator: "x").compactMap({ Double($0) }),
              size.count == 2 else { return }
        if value(after: "-demoAppearance", in: arguments) == "dark" { NSApp.appearance = NSAppearance(named: .darkAqua) }
        if value(after: "-demoAppearance", in: arguments) == "light" { NSApp.appearance = NSAppearance(named: .aqua) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            guard let window = NSApp.windows.first(where: { $0.title == "Sony Connect+" }),
                  let screen = NSScreen.main else { return }
            let frame = NSRect(x: screen.visibleFrame.minX + 80, y: screen.visibleFrame.maxY - size[1] - 40, width: size[0], height: size[1])
            window.setFrame(frame, display: true)
        }
    }
    #endif
}

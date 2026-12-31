import AppKit
import SwiftUI

@main
struct AppWatchdogApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @ObservedObject private var model = WatchdogModel.shared

    var body: some Scene {
        MenuBarExtra {
            MenuPanel(model: model)
        } label: {
            Image(systemName: model.status.menuBarSymbol)
                .accessibilityLabel("App Watchdog: \(model.status.title)")
        }
        .menuBarExtraStyle(.window)
        .commands {
            // Reachable when the Dock icon, and so the menu bar, is showing.
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { AppWindow.settings.show() }.keyboardShortcut(",")
            }
            CommandGroup(replacing: .help) {
                Button("App Watchdog Help") { AppWindow.help.show() }
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        DockIcon.apply()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // One copy only: two would put two icons in the menu bar.
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
        if others.contains(where: { $0.processIdentifier != getpid() && !$0.isTerminated }) { exit(0) }

        WatchdogModel.shared.start()
        if CommandLine.arguments.contains("--open-settings") { AppWindow.settings.show() }
    }

    /// Clicking the Dock icon, or opening the app again from Finder.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        AppWindow.settings.show()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

@MainActor
enum DockIcon {
    static let key = "showDockIcon"
    static func apply() {
        NSApp.setActivationPolicy(UserDefaults.standard.bool(forKey: key) ? .regular : .accessory)
    }
}

@MainActor
final class AppWindow {
    static let settings = AppWindow(title: "App Watchdog Settings", size: NSSize(width: 620, height: 620)) {
        AnyView(SettingsView(model: .shared))
    }
    static let help = AppWindow(title: "App Watchdog Help", size: NSSize(width: 560, height: 560)) {
        AnyView(HelpView())
    }

    private let title: String
    private let size: NSSize
    private let content: () -> AnyView
    private var window: NSWindow?

    private init(title: String, size: NSSize, content: @escaping () -> AnyView) {
        self.title = title
        self.size = size
        self.content = content
    }

    func show() {
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: content()))
            window.title = title
            window.styleMask = [.titled, .closable, .resizable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.setContentSize(size)
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

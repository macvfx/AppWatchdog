import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class WatchdogModel: ObservableObject {
    static let shared = WatchdogModel()

    @Published private(set) var snapshot = Snapshot()
    @Published private(set) var hasLoaded = false
    @Published private(set) var isWorking = false
    @Published var errorMessage: String?

    let store = WatchdogStore(paths: .current())
    private var timer: Timer?
    private var refreshNumber = 0

    // MARK: Status

    struct Status {
        var title: String
        var detail: String
        var tint: Color
        var menuBarSymbol: String
    }

    var status: Status {
        let rows = snapshot.rows
        if !hasLoaded { return Status(title: "Checking…", detail: "", tint: .secondary, menuBarSymbol: "dog.fill") }
        let warning = "exclamationmark.triangle.fill"
        if let error = snapshot.configError {
            return Status(title: "The config file can’t be read", detail: error, tint: .red, menuBarSymbol: warning)
        }
        if !snapshot.agentLoaded {
            return Status(title: "The watchdog isn’t running",
                          detail: "Its background agent is not loaded, so nothing is being checked.",
                          tint: .red, menuBarSymbol: warning)
        }
        if rows.isEmpty {
            return Status(title: "No apps are being watched", detail: "Add one in Settings.", tint: .orange, menuBarSymbol: "dog")
        }
        if snapshot.allPaused {
            let down = rows.filter { $0.app != nil && !$0.isRunning }.map(\.label)
            let since = rows.compactMap(\.pausedSince).min().map { ", since \($0.formatted(date: .abbreviated, time: .shortened))" } ?? ""
            return Status(title: "Everything is paused\(since)",
                          detail: down.isEmpty ? "Apps that quit stay closed, and nothing is reported."
                              : "Not running: \(down.joined(separator: ", ")).",
                          tint: .orange, menuBarSymbol: "pause.circle.fill")
        }
        let stopped = rows.filter { !$0.isPaused && $0.app != nil && !$0.isRunning }.map(\.label)
        if !stopped.isEmpty {
            return Status(title: "Not running: \(stopped.joined(separator: ", "))",
                          detail: "The next check reopens \(stopped.count == 1 ? "it" : "them"), within 5 minutes.",
                          tint: .orange, menuBarSymbol: warning)
        }
        let stale = rows.filter { !$0.isPaused }.flatMap(\.checks).filter(\.isStale).map(\.check.label)
        if !stale.isEmpty {
            return Status(title: "\(stale.count) overdue check\(stale.count == 1 ? "" : "s")",
                          detail: stale.joined(separator: ", "), tint: .orange, menuBarSymbol: warning)
        }
        let paused = rows.filter(\.isPaused)
        if !paused.isEmpty {
            return Status(title: "Paused: \(paused.map(\.label).joined(separator: ", "))",
                          detail: "Everything else is being watched.", tint: .orange, menuBarSymbol: "pause.circle")
        }
        return Status(title: "All watched apps are running", detail: "Checked every 5 minutes.",
                      tint: .green, menuBarSymbol: "dog.fill")
    }

    // MARK: Refresh

    func start() {
        ReminderNotifier.shared.start()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { _ in
            Task { @MainActor in WatchdogModel.shared.refresh() }
        }
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { _ in
                Task { @MainActor in WatchdogModel.shared.refresh() }
            }
        }
    }

    func refresh() {
        refreshNumber += 1
        let number = refreshNumber
        let store = store
        Task.detached {
            let snapshot = Snapshot.take(store: store, agentLoaded: Agent.isLoaded()) {
                !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty
            }
            await MainActor.run {
                // A slower, older read must not undo what a newer one showed.
                guard number == self.refreshNumber else { return }
                self.snapshot = snapshot
                self.hasLoaded = true
                ReminderNotifier.shared.update(with: snapshot)
            }
        }
    }

    // MARK: Actions

    func pause(_ id: String) { perform { try $0.pause(id) } }
    func resume(_ id: String) { perform { try $0.resume(id) } }
    func pauseAll() { perform { try $0.pauseAll() } }
    func resumeAll() { perform { try $0.resumeAll() } }
    func remove(_ id: String) { perform { try $0.removeApp(id: id) } }

    private func perform(_ action: (WatchdogStore) throws -> Void) {
        do { try action(store) } catch { errorMessage = error.localizedDescription }
        refresh()
    }

    func chooseAppToAdd() {
        let panel = NSOpenPanel()
        panel.title = "Choose an App to Watch"
        panel.prompt = "Watch"
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            perform { store in
                guard let id = Bundle(url: url)?.bundleIdentifier else {
                    throw WatchConfig.EditError.unusable("“\(url.lastPathComponent)” has no bundle identifier.")
                }
                if id == Bundle.main.bundleIdentifier {
                    throw WatchConfig.EditError.unusable("App Watchdog can’t watch itself. Turn on Open at Login instead.")
                }
                let name = FileManager.default.displayName(atPath: url.path)
                let label = name.hasSuffix(".app") ? String(name.dropLast(4)) : name
                try store.addApp(.init(id: id, label: label, path: url.path))
            }
        }
    }

    /// Runs a pass now, through the same agent, instead of waiting for the next one.
    func checkNow() { work { Agent.checkNow() } }

    func startAgent() {
        let store = store
        work { Agent.start(store: store) }
    }

    private func work(_ job: @escaping @Sendable () -> String?) {
        isWorking = true
        Task.detached {
            let error = job()
            // Reopened apps take a moment to appear.
            try? await Task.sleep(for: .seconds(2))
            await MainActor.run {
                self.isWorking = false
                if let error { self.errorMessage = error }
                self.refresh()
            }
        }
    }

    func openConfig() {
        guard FileManager.default.fileExists(atPath: store.paths.config.path) else {
            errorMessage = "There is no config file yet. Add an app first."
            return
        }
        let editor = URL(fileURLWithPath: "/System/Applications/TextEdit.app")
        NSWorkspace.shared.open([store.paths.config], withApplicationAt: editor, configuration: NSWorkspace.OpenConfiguration())
    }

    func openLog() { NSWorkspace.shared.open(store.paths.log) }
}

/// The LaunchAgent that does the watching. This app only talks to it.
enum Agent {
    private static let label = "local.app-watchdog"
    private static var target: String { "gui/\(getuid())/\(label)" }
    private static var plist: String { NSHomeDirectory() + "/Library/LaunchAgents/\(label).plist" }

    static func isLoaded() -> Bool { run("/bin/launchctl", ["print", target]).status == 0 }

    static func checkNow() -> String? {
        let result = run("/bin/launchctl", ["kickstart", target])
        return result.status == 0 ? nil : "The check could not be started. \(result.output)"
    }

    /// Loads the agent, installing it first if this Mac doesn't have it.
    static func start(store: WatchdogStore) -> String? {
        let fm = FileManager.default
        if fm.fileExists(atPath: plist), fm.fileExists(atPath: store.paths.script.path) {
            _ = run("/bin/launchctl", ["enable", target])
            let result = run("/bin/launchctl", ["bootstrap", "gui/\(getuid())", plist])
            return result.status == 0 || isLoaded() ? nil : "The watchdog could not be started. \(result.output)"
        }
        guard let installer = Bundle.main.path(forResource: "install", ofType: "sh") else {
            return "The installer is missing from this copy of the app."
        }
        do {
            // install.sh writes an example config when there is none, and the example names
            // apps that don't exist. Start with an empty one instead.
            if !fm.fileExists(atPath: store.paths.config.path) {
                try fm.createDirectory(at: store.paths.base, withIntermediateDirectories: true)
                try Data("# App Watchdog config. Format: see the README.\n".utf8).write(to: store.paths.config)
            }
        } catch { return error.localizedDescription }
        let result = run("/bin/bash", [installer])
        return result.status == 0 ? nil : "The watchdog could not be installed. \(result.output)"
    }

    private static func run(_ tool: String, _ arguments: [String]) -> (status: Int32, output: String) {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = pipe
        do { try process.run() } catch { return (-1, error.localizedDescription) }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

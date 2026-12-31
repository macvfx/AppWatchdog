import AppKit
import Foundation

struct WatchdogPaths {
    var base: URL
    var log: URL

    /// Honours the script's own overrides, so both can be pointed at a test folder.
    static func current(environment: [String: String] = ProcessInfo.processInfo.environment) -> WatchdogPaths {
        let library = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library")
        return WatchdogPaths(
            base: environment["APP_WATCHDOG_HOME"].map { URL(fileURLWithPath: $0) }
                ?? library.appendingPathComponent("Application Support/AppWatchdog"),
            log: environment["APP_WATCHDOG_LOG"].map { URL(fileURLWithPath: $0) }
                ?? library.appendingPathComponent("Logs/AppWatchdog.log"))
    }

    var config: URL { base.appendingPathComponent("watchdog.conf") }
    var script: URL { base.appendingPathComponent("app-watchdog.sh") }
    var paused: URL { base.appendingPathComponent("state/paused") }
}

/// Reads and changes the files shared with `app-watchdog.sh`. Holds no state of its own, so
/// a pause made in Terminal and one made in the app are the same thing.
struct WatchdogStore {
    var paths: WatchdogPaths
    private let fm = FileManager.default

    init(paths: WatchdogPaths) { self.paths = paths }

    // MARK: Config

    /// A missing file is an empty config. An unreadable one throws, so an edit can never
    /// replace it with a nearly empty file.
    func loadConfig() throws -> WatchConfig {
        guard fm.fileExists(atPath: paths.config.path) else { return WatchConfig(text: "") }
        return WatchConfig(text: try String(contentsOf: paths.config, encoding: .utf8))
    }

    /// Re-reads the file before editing, and keeps the previous version as `watchdog.conf.bak`.
    func editConfig(_ edit: (inout WatchConfig) throws -> Void) throws {
        var config = try loadConfig()
        let before = config
        try edit(&config)
        guard config != before else { return }
        let target = paths.config.resolvingSymlinksInPath()
        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: target.path) {
            try Data(contentsOf: target).write(to: paths.base.appendingPathComponent("watchdog.conf.bak"), options: .atomic)
        }
        try Data(config.text.utf8).write(to: target, options: .atomic)
    }

    func addApp(_ app: WatchConfig.App) throws {
        try editConfig { try $0.add(app) }
        writeLog("added \(app.label) (\(app.id))")
    }

    func removeApp(id: String) throws {
        try editConfig { $0.remove(id: id) }
        try clearMarker(id)
        writeLog("removed \(id)")
    }

    // MARK: Pause

    var allPaused: Bool { fm.fileExists(atPath: marker("all").path) }

    var pausedIDs: Set<String> {
        Set((try? fm.contentsOfDirectory(atPath: paths.paused.path)) ?? []).subtracting(["all"])
    }

    /// When a pause began: the marker file's date. `id` may be "all".
    func pausedSince(_ id: String) -> Date? {
        (try? fm.attributesOfItem(atPath: marker(id).path))?[.modificationDate] as? Date
    }

    func pause(_ id: String) throws {
        try setMarker(id)
        writeLog("paused \(id)")
    }

    func pauseAll() throws { try pause("all") }

    /// Clears every pause, including apps paused one by one, like the script's `resume all`.
    func resumeAll() throws {
        for name in pausedIDs.union(["all"]) { try clearMarker(name) }
        writeLog("resumed all")
    }

    /// Resumes one app. While everything is paused, removing only that app's marker would
    /// change nothing, so the others are paused one by one first and then "all" is lifted.
    func resume(_ id: String) throws {
        if allPaused {
            let since = pausedSince("all")
            for other in try loadConfig().ids where other != id && !pausedIDs.contains(other) {
                try setMarker(other, since: since)
            }
            try clearMarker(id)
            try clearMarker("all")
            writeLog("resumed \(id); the other apps stay paused one by one")
        } else {
            try clearMarker(id)
            writeLog("resumed \(id)")
        }
    }

    private func marker(_ name: String) -> URL { paths.paused.appendingPathComponent(name) }

    private func setMarker(_ name: String, since: Date? = nil) throws {
        try fm.createDirectory(at: paths.paused, withIntermediateDirectories: true)
        try Data().write(to: marker(name))
        // Keeps the real start of a pause that "all" began.
        if let since { try fm.setAttributes([.modificationDate: since], ofItemAtPath: marker(name).path) }
    }

    private func clearMarker(_ name: String) throws {
        if fm.fileExists(atPath: marker(name).path) { try fm.removeItem(at: marker(name)) }
    }

    // MARK: Freshness

    /// When the work behind a check last happened, or nil if there is no record of it.
    func lastActivity(_ check: WatchConfig.Check) -> Date? {
        switch check.source {
        case .log(let directory, let glob):
            let dir = (directory as NSString).expandingTildeInPath
            return ((try? fm.contentsOfDirectory(atPath: dir)) ?? [])
                .filter { fnmatch(glob, $0, FNM_PERIOD) == 0 }
                .compactMap { (try? fm.attributesOfItem(atPath: dir + "/" + $0))?[.modificationDate] as? Date }
                .max()
        case .pref(let domain, let key):
            CFPreferencesAppSynchronize(domain as CFString)
            return CFPreferencesCopyAppValue(key as CFString, domain as CFString) as? Date
        }
    }

    // MARK: Log

    /// Same file and line format as the script, so there is one history.
    func writeLog(_ message: String) {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let data = Data("\(formatter.string(from: Date())) \(message) (menu bar app)\n".utf8)
        try? fm.createDirectory(at: paths.log.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !fm.fileExists(atPath: paths.log.path) { fm.createFile(atPath: paths.log.path, contents: nil) }
        guard let handle = try? FileHandle(forWritingTo: paths.log) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: data)
    }
}

// MARK: - Snapshot

/// Everything the views show, taken in one go off the main thread.
struct Snapshot {
    struct CheckRow: Identifiable {
        var id: Int
        var check: WatchConfig.Check
        var last: Date?
        var isStale: Bool
    }

    struct Row: Identifiable {
        var id: String
        var label: String
        /// Nil when the config only has overdue checks for this id.
        var app: WatchConfig.App?
        var isRunning: Bool
        var isPaused: Bool
        var pausedSince: Date?
        var checks: [CheckRow]

        var needsAttention: Bool {
            !isPaused && ((app != nil && !isRunning) || checks.contains(where: \.isStale))
        }
    }

    var rows: [Row] = []
    var allPaused = false
    var agentLoaded = true
    var configError: String?

    static func take(store: WatchdogStore, agentLoaded: Bool, now: Date = Date(),
                     isRunning: (String) -> Bool) -> Snapshot {
        var snapshot = Snapshot(allPaused: store.allPaused, agentLoaded: agentLoaded)
        let config: WatchConfig
        do { config = try store.loadConfig() } catch {
            snapshot.configError = error.localizedDescription
            return snapshot
        }
        let paused = store.pausedIDs
        let allSince = snapshot.allPaused ? store.pausedSince("all") : nil
        let checks = config.checks.enumerated().map { index, check in
            let last = store.lastActivity(check)
            // Like the script: a missing record, or a date in the future, counts as stale.
            let age = last.map { now.timeIntervalSince($0) } ?? -1
            return CheckRow(id: index, check: check, last: last,
                            isStale: age < -1 || last == nil || age > Double(check.maxMinutes) * 60)
        }
        snapshot.rows = config.ids.map { id in
            let app = config.apps.first { $0.id == id }
            return Row(id: id, label: app?.label ?? id, app: app, isRunning: isRunning(id),
                       isPaused: snapshot.allPaused || paused.contains(id),
                       pausedSince: [allSince, paused.contains(id) ? store.pausedSince(id) : nil].compactMap { $0 }.min(),
                       checks: checks.filter { $0.check.id == id })
        }
        return snapshot
    }
}

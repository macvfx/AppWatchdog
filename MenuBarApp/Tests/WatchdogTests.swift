import XCTest

final class WatchdogTests: XCTestCase {
    private var dir: URL!
    private var store: WatchdogStore!

    private let conf = """
    # my notes
    app\tcom.example.One\tOne\t/Applications/One.app
    app\tcom.example.Two\t\tTwo

    log\tcom.example.One\tOne: hourly\tLOGDIR\t*-Hourly.log\t180
    pref\tcom.example.Three\tThree: daily\tcom.example.nothing\tlastRun\t1800
    """

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("watchdog-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        store = WatchdogStore(paths: WatchdogPaths(base: dir, log: dir.appendingPathComponent("test.log")))
        try conf.replacingOccurrences(of: "LOGDIR", with: dir.path)
            .write(to: store.paths.config, atomically: true, encoding: .utf8)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    /// Runs the real script against the test folder.
    private func script(_ arguments: String...) throws -> String {
        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../app-watchdog.sh").standardized
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [source.path] + arguments
        process.environment = ["HOME": NSHomeDirectory(), "APP_WATCHDOG_HOME": dir.path,
                               "APP_WATCHDOG_LOG": store.paths.log.path]
        process.standardOutput = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    private func snapshot(running: Set<String> = []) -> Snapshot {
        Snapshot.take(store: store, agentLoaded: true) { running.contains($0) }
    }

    func testParsesLikeTheScript() throws {
        let config = try store.loadConfig()
        XCTAssertEqual(config.apps.map(\.label), ["One", "Two"], "repeated tabs are one separator")
        XCTAssertEqual(config.checks.count, 2)
        XCTAssertEqual(config.ids, ["com.example.One", "com.example.Two", "com.example.Three"])
    }

    func testAddKeepsEveryOtherLineAndTheScriptSeesIt() throws {
        let before = try store.loadConfig().lines
        try store.addApp(.init(id: "com.example.New", label: "New App", path: "/Applications/New App.app"))
        let after = try store.loadConfig().lines
        XCTAssertEqual(after.filter { !$0.contains("com.example.New") }, before)
        XCTAssertTrue(try script("status").contains("New App (com.example.New)"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("watchdog.conf.bak").path))
    }

    func testAddRefusesDuplicatesAndUnsafeValues() throws {
        XCTAssertThrowsError(try store.addApp(.init(id: "com.example.One", label: "Again")))
        for bad in ["", "all", "../x", "a/b", ".hidden"] {
            XCTAssertThrowsError(try store.addApp(.init(id: bad, label: "Bad")), bad)
        }
        XCTAssertThrowsError(try store.addApp(.init(id: "com.example.Tab", label: "a\tb")))
    }

    func testRemoveTakesItsChecksAndPauseWithIt() throws {
        try store.pause("com.example.One")
        try store.removeApp(id: "com.example.One")
        let config = try store.loadConfig()
        XCTAssertEqual(config.ids, ["com.example.Two", "com.example.Three"])
        XCTAssertEqual(config.lines.first, "# my notes")
        XCTAssertTrue(store.pausedIDs.isEmpty)
    }

    func testUnreadableConfigIsNeverOverwritten() throws {
        let bytes = Data([0x61, 0xFF, 0xFE, 0x0A])
        try bytes.write(to: store.paths.config)
        XCTAssertThrowsError(try store.addApp(.init(id: "com.example.New", label: "New")))
        XCTAssertEqual(try Data(contentsOf: store.paths.config), bytes)
        XCTAssertNotNil(snapshot().configError)
    }

    func testPauseAndResumeMatchTheScript() throws {
        try store.pause("com.example.One")
        XCTAssertTrue(try script("status").contains("paused    One"))
        _ = try script("resume", "com.example.One")
        XCTAssertFalse(store.pausedIDs.contains("com.example.One"))
        _ = try script("pause", "all")
        XCTAssertTrue(store.allPaused)
        try store.resumeAll()
        XCTAssertFalse(try script("status").contains("ALL CHECKS PAUSED"))
    }

    func testResumeOneWhileAllPausedResumesOnlyThatOne() throws {
        try store.pause("com.example.Two")
        try store.pauseAll()
        try store.resume("com.example.One")
        XCTAssertFalse(store.allPaused)
        XCTAssertEqual(store.pausedIDs, ["com.example.Two", "com.example.Three"])
        XCTAssertTrue(try script("status").contains("STOPPED   One"))
        XCTAssertTrue(try script("status").contains("paused    Two"))
    }

    func testPauseDateSurvivesResumingAnotherApp() throws {
        let began = Date(timeIntervalSince1970: 1_700_000_000)
        try store.pauseAll()
        try FileManager.default.setAttributes([.modificationDate: began], ofItemAtPath: store.paths.paused.appendingPathComponent("all").path)
        XCTAssertEqual(snapshot().rows.map(\.pausedSince), [began, began, began])
        try store.resume("com.example.One")
        XCTAssertEqual(snapshot().rows.map(\.pausedSince), [nil, began, began])
    }

    func testReminderIsDailyWhilePaused() {
        let now = Date(), hour: TimeInterval = 3600
        func due(_ paused: Double?, _ reminded: Double?) -> Bool {
            PauseReminder.isDue(oldestPause: paused.map { now - $0 * hour }, lastReminder: reminded.map { now - $0 * hour }, now: now)
        }
        XCTAssertFalse(due(nil, 100), "nothing paused")
        XCTAssertFalse(due(2, nil), "a short pause for testing")
        XCTAssertFalse(due(2, 100), "a new pause gets its own first day")
        XCTAssertTrue(due(25, nil))
        XCTAssertFalse(due(48, 3), "already reminded today")
        XCTAssertTrue(due(48, 24))
    }

    func testStaleness() throws {
        let log = dir.appendingPathComponent("2026-01-01-Hourly.log")
        try Data().write(to: log)
        XCTAssertFalse(snapshot(running: ["com.example.One"]).rows[0].needsAttention)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -4 * 3600)], ofItemAtPath: log.path)
        XCTAssertTrue(snapshot(running: ["com.example.One"]).rows[0].checks[0].isStale)
        XCTAssertTrue(try script("status").contains("STALE     One: hourly"))
        XCTAssertTrue(snapshot().rows[2].checks[0].isStale, "no record counts as stale")
        try store.pauseAll()
        XCTAssertFalse(snapshot().rows.contains(where: \.needsAttention), "paused never asks for attention")
    }

    func testReadsAPreferenceDate() throws {
        let domain = "com.example.watchdogtest.\(UUID().uuidString)"
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        CFPreferencesSetAppValue("lastRun" as CFString, date as CFDate, domain as CFString)
        defer { CFPreferencesSetAppValue("lastRun" as CFString, nil, domain as CFString); CFPreferencesAppSynchronize(domain as CFString) }
        let check = WatchConfig.Check(id: "x", label: "x", source: .pref(domain: domain, key: "lastRun"), maxMinutes: 1)
        XCTAssertEqual(store.lastActivity(check), date)
    }
}

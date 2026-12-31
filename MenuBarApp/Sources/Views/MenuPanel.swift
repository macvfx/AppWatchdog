import SwiftUI

struct MenuPanel: View {
    @ObservedObject var model: WatchdogModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Label("App Watchdog", systemImage: "dog.fill").font(.headline)
                Spacer()
                Text(AppInfo.version).font(.caption).foregroundStyle(.secondary)
            }
            StatusBanner(model: model)
            if !model.snapshot.rows.isEmpty {
                VStack(spacing: 10) {
                    ForEach(model.snapshot.rows) { WatchedRow(model: model, row: $0) }
                }
            }
            if let error = model.errorMessage {
                HStack(alignment: .top) {
                    Text(error).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Dismiss") { model.errorMessage = nil }.font(.caption).buttonStyle(.plain)
                }
            }
            actions
            footer
        }
        .padding(14)
        .frame(width: 380)
        .onAppear { model.refresh() }
    }

    private var actions: some View {
        HStack(spacing: 8) {
            Button { model.checkNow() } label: {
                Label(model.isWorking ? "Checking…" : "Check Now", systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.blue)
            .disabled(model.isWorking || !model.snapshot.agentLoaded || model.snapshot.allPaused)
            .help("Reopens watched apps that aren’t running, without waiting for the next check")

            if model.snapshot.allPaused || (!model.snapshot.rows.isEmpty && model.snapshot.rows.allSatisfy(\.isPaused)) {
                Button { model.resumeAll() } label: {
                    Label("Resume All", systemImage: "arrow.clockwise").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered).tint(.orange)
                .help("Clears every pause")
            } else {
                Button { model.pauseAll() } label: {
                    Label("Pause All", systemImage: "pause.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered).tint(.orange)
                .disabled(model.snapshot.rows.isEmpty)
                .help("Stops reopening and alerting for every app until you resume")
            }
        }
        .controlSize(.large)
    }

    private var footer: some View {
        VStack(spacing: 10) {
            Divider()
            HStack(spacing: 14) {
                link("Settings", "gearshape") { AppWindow.settings.show() }
                link("Help", "questionmark.circle") { AppWindow.help.show() }
                link("Log", "doc.plaintext") { model.openLog() }
                Spacer()
                link("Quit", "power") { NSApp.terminate(nil) }
                    .foregroundStyle(.red.opacity(0.85))
                    .help("Quits this menu only. The watchdog keeps running.")
            }
        }
    }

    private func link(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).font(.subheadline.weight(.medium)).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct StatusBanner: View {
    @ObservedObject var model: WatchdogModel

    var body: some View {
        let status = model.status
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(status.title).font(.caption.weight(.semibold)).foregroundStyle(status.tint)
                if !status.detail.isEmpty {
                    Text(status.detail).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if model.hasLoaded && !model.snapshot.agentLoaded {
                Button("Start") { model.startAgent() }.controlSize(.small).disabled(model.isWorking)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(status.tint.opacity(0.08)))
    }
}

/// One app: whether it is running, whether it is paused, and any overdue work.
struct WatchedRow: View {
    @ObservedObject var model: WatchdogModel
    var row: Snapshot.Row
    var showsAllChecks = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            icon.frame(width: 28, height: 28).opacity(row.isPaused ? 0.5 : 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.label).lineLimit(1)
                HStack(spacing: 5) {
                    Circle().fill(tint).frame(width: 7, height: 7)
                    Text(state).font(.caption).foregroundStyle(.secondary)
                }
                ForEach(row.checks.filter { showsAllChecks || ($0.isStale && !row.isPaused) }) { check in
                    Text(text(for: check))
                        .font(.caption)
                        .foregroundStyle(check.isStale && !row.isPaused ? Color.orange : .secondary)
                }
            }
            Spacer(minLength: 0)
            Button(row.isPaused ? "Resume" : "Pause") {
                if row.isPaused { model.resume(row.id) } else { model.pause(row.id) }
            }
            .tint(.orange)
            .accessibilityLabel("\(row.isPaused ? "Resume" : "Pause") \(row.label)")
            .help(row.isPaused ? "Keep \(row.label) running again" : "Stop reopening \(row.label), so you can quit it on purpose")
        }
    }

    @ViewBuilder private var icon: some View {
        if let url = row.app?.path.map({ URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) })
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: row.id),
            FileManager.default.fileExists(atPath: url.path) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable()
        } else {
            Image(systemName: "app.dashed").resizable().foregroundStyle(.secondary)
        }
    }

    private var state: String {
        let running = row.isRunning ? "Running" : "Not running"
        if row.isPaused {
            let since = row.pausedSince.map { " " + $0.formatted(.relative(presentation: .named)) } ?? ""
            return "Paused\(since) · \(running.lowercased())"
        }
        if row.app == nil { return "Overdue checks only" }
        return row.isRunning ? running : "Not running · reopens at the next check"
    }

    private var tint: Color {
        if row.isPaused { return .orange }
        return row.isRunning || row.app == nil ? .green : .red
    }

    private func text(for check: Snapshot.CheckRow) -> String {
        let when = check.last?.formatted(.relative(presentation: .named)) ?? "no record found"
        let limit = Duration.seconds(check.check.maxMinutes * 60).formatted(.units(allowed: [.days, .hours, .minutes], width: .abbreviated))
        return "\(check.check.label): \(when) (limit \(limit))"
    }
}

enum AppInfo {
    static var version: String {
        let info = Bundle.main.infoDictionary
        return "v\(info?["CFBundleShortVersionString"] ?? "?") (\(info?["CFBundleVersion"] ?? "?"))"
    }
}

import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: WatchdogModel
    @AppStorage(DockIcon.key) private var showDockIcon = false
    @State private var loginStatus = SMAppService.mainApp.status
    @AppStorage(ReminderNotifier.enabledKey) private var remind = true
    @State private var notificationsDenied = false
    @State private var removing: Snapshot.Row?

    var body: some View {
        Form {
            Section { StatusBanner(model: model) }

            Section {
                ForEach(model.snapshot.rows) { row in
                    HStack(alignment: .top) {
                        WatchedRow(model: model, row: row, showsAllChecks: true)
                        Button { removing = row } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Stop watching \(row.label)")
                            .help("Stop watching \(row.label)")
                    }
                }
                Button { model.chooseAppToAdd() } label: { Label("Add App…", systemImage: "plus") }
                    .disabled(model.snapshot.configError != nil)
            } header: {
                Text("Watched apps")
            } footer: {
                HStack {
                    Text("Overdue checks are set in the config file.").foregroundStyle(.secondary)
                    Button("Edit Config File") { model.openConfig() }.buttonStyle(.link)
                }
                .font(.caption)
            }

            Section("Reminders") {
                Toggle(isOn: $remind) {
                    Text("Remind me daily while anything is paused")
                    Text("Starts a day after the pause, with a button to resume. Needs this app to be open.")
                }
                .onChange(of: remind) { if remind { ReminderNotifier.shared.requestPermission() } }
                if remind && notificationsDenied {
                    HStack {
                        Text("Notifications are turned off for App Watchdog.").foregroundStyle(.orange)
                        Spacer()
                        Button("Open Notification Settings") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
                        }
                    }
                }
            }

            Section("This app") {
                Toggle("Show icon in the Dock", isOn: $showDockIcon)
                    .onChange(of: showDockIcon) {
                        DockIcon.apply()
                        // Changing the policy sends the window to the back.
                        DispatchQueue.main.async { AppWindow.settings.show() }
                    }
                Toggle(isOn: Binding(get: { loginStatus == .enabled || loginStatus == .requiresApproval }, set: setLogin)) {
                    Text("Open at login")
                    Text(loginStatus == .requiresApproval
                         ? "Waiting for approval in System Settings › General › Login Items."
                         : "For this menu and its reminders. The watchdog starts at login by itself.")
                }
                if loginStatus == .requiresApproval {
                    Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
                }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 520, minHeight: 420)
        .onAppear {
            model.refresh()
            loginStatus = SMAppService.mainApp.status
        }
        .task(id: remind) { notificationsDenied = await ReminderNotifier.shared.isDenied() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginStatus = SMAppService.mainApp.status
            Task { notificationsDenied = await ReminderNotifier.shared.isDenied() }
        }
        .confirmationDialog("Stop watching \(removing?.label ?? "")?",
                            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            presenting: removing) { row in
            Button("Stop Watching", role: .destructive) { model.remove(row.id) }
        } message: { row in
            Text(row.checks.isEmpty ? "It will no longer be reopened when it quits."
                 : "This also removes its \(row.checks.count) overdue check\(row.checks.count == 1 ? "" : "s"). The previous config is kept as watchdog.conf.bak.")
        }
        .alert("App Watchdog", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK") {}
        } message: { Text(model.errorMessage ?? "") }
    }

    private func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch { model.errorMessage = error.localizedDescription }
        loginStatus = SMAppService.mainApp.status
    }
}

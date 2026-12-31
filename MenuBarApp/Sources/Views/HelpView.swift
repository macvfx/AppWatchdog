import SwiftUI

struct HelpView: View {
    private let topics: [(title: String, lines: [String])] = [
        // Update for every build that is notarized or published.
        ("What’s New in 1.0.0", [
            "New: first release · see and undo pauses from the menu bar · daily reminder while anything is paused · add and remove watched apps · optional Dock icon",
        ]),
        ("What it does", [
            "A background agent checks your watched apps every 5 minutes and reopens any that aren’t running.",
            "This app shows and changes what the agent does. Quitting it doesn’t stop the watching.",
        ]),
        ("Pause and resume", [
            "Pause an app before you quit it on purpose, for example to try a test build. Otherwise it is reopened within 5 minutes.",
            "Pausing doesn’t quit the app. It also silences that app’s overdue alerts.",
            "A pause lasts until you resume, even after a restart. You are reminded once a day while anything is paused, and the reminder has a Resume button.",
            "Pause All covers every app. If you then resume one app, only that one is watched again and the others stay paused.",
            "Resume All clears every pause, including apps you paused one by one.",
        ]),
        ("Adding and removing apps", [
            "Settings › Add App… watches the copy you choose, at that location.",
            "Removing an app also removes its overdue checks. The previous config is kept as watchdog.conf.bak.",
        ]),
        ("Overdue checks", [
            "A check warns when an app’s work, such as a backup, hasn’t happened for too long. Add or change checks with Edit Config File; the README describes the format.",
        ]),
        ("The menu bar icon", [
            "Dog: apps are being watched. Filled pause sign: everything is paused. Outlined pause sign: at least one app is paused. Triangle: an app is down, a check is overdue, or the agent isn’t loaded.",
        ]),
        ("Terminal", [
            "app-watchdog.sh pause, resume and status use the same files, so either way of doing it shows up in the other.",
        ]),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ForEach(topics, id: \.title) { topic in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(topic.title).font(.headline)
                        ForEach(topic.lines, id: \.self) { Text("• " + $0).fixedSize(horizontal: false, vertical: true) }
                    }
                }
            }
            .textSelection(.enabled)
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minWidth: 420, minHeight: 320)
    }
}

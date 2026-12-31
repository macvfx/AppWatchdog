import Foundation

/// When to remind about a pause: a day after it started, then once a day while it lasts.
enum PauseReminder {
    static let interval: TimeInterval = 24 * 3600

    static func isDue(oldestPause: Date?, lastReminder: Date?, now: Date = Date()) -> Bool {
        guard let oldestPause else { return false }
        let from = max(oldestPause, lastReminder ?? .distantPast)
        return now.timeIntervalSince(from) >= interval
    }
}

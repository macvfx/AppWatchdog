import Foundation

/// `watchdog.conf`, read the way `app-watchdog.sh` reads it. Edits keep every other line,
/// comments included, exactly as it was.
struct WatchConfig: Equatable {
    struct App: Equatable {
        var id: String
        var label: String
        var path: String?
    }

    struct Check: Equatable {
        enum Source: Equatable {
            case log(directory: String, glob: String)
            case pref(domain: String, key: String)
        }
        var id: String
        var label: String
        var source: Source
        var maxMinutes: Int
    }

    private(set) var lines: [String]

    init(text: String) {
        lines = text.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
    }

    var text: String { lines.isEmpty ? "" : lines.joined(separator: "\n") + "\n" }

    /// Tab is whitespace to bash `read`, so runs of tabs count as one separator.
    private static func fields(_ line: String) -> [String] {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty || trimmed.hasPrefix("#") { return [] }
        return line.split(separator: "\t").map(String.init)
    }

    var apps: [App] {
        lines.compactMap { line in
            let f = Self.fields(line)
            guard f.count >= 2, f[0] == "app" else { return nil }
            return App(id: f[1], label: f.count > 2 ? f[2] : f[1], path: f.count > 3 ? f[3] : nil)
        }
    }

    var checks: [Check] {
        lines.compactMap { line in
            let f = Self.fields(line)
            guard f.count >= 6, let minutes = Int(f[5]) else { return nil }
            switch f[0] {
            case "log": return Check(id: f[1], label: f[2], source: .log(directory: f[3], glob: f[4]), maxMinutes: minutes)
            case "pref": return Check(id: f[1], label: f[2], source: .pref(domain: f[3], key: f[4]), maxMinutes: minutes)
            default: return nil
            }
        }
    }

    /// Every bundle id named in the config, in order, without repeats.
    var ids: [String] {
        var seen = Set<String>()
        return (apps.map(\.id) + checks.map(\.id)).filter { seen.insert($0).inserted }
    }

    enum EditError: LocalizedError, Equatable {
        case alreadyWatched(String)
        case unusable(String)

        var errorDescription: String? {
            switch self {
            case .alreadyWatched(let label): return "\(label) is already being watched."
            case .unusable(let why): return why
            }
        }
    }

    mutating func add(_ app: App) throws {
        // The id is also the name of a pause marker file, and "all" is the pause-all marker.
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_")
        guard !app.id.isEmpty, app.id != "all", !app.id.hasPrefix("."),
              app.id.unicodeScalars.allSatisfy(allowed.contains) else {
            throw EditError.unusable("“\(app.label)” has no usable bundle identifier.")
        }
        // A tab or newline would break the line apart, and the file has no way to escape one.
        guard ([app.label, app.path ?? ""].allSatisfy { !$0.contains("\t") && !$0.contains(where: \.isNewline) }),
              !app.label.isEmpty else {
            throw EditError.unusable("The app’s name or location contains a character the config can’t hold.")
        }
        if let existing = apps.first(where: { $0.id == app.id }) { throw EditError.alreadyWatched(existing.label) }

        let line = (["app", app.id, app.label] + (app.path.map { [$0] } ?? [])).joined(separator: "\t")
        if let last = lines.lastIndex(where: { Self.fields($0).first == "app" }) {
            lines.insert(line, at: last + 1)
        } else {
            lines.append(line)
        }
    }

    /// Removes the app and its overdue checks; a check left behind would keep alerting.
    mutating func remove(id: String) {
        lines.removeAll { line in
            let f = Self.fields(line)
            return f.count >= 2 && ["app", "log", "pref"].contains(f[0]) && f[1] == id
        }
    }
}

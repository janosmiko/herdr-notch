import Foundation

// Long shell commands, from the title marks that herdr-cmd-status's shell snippet writes:
// "⏵ make build" when a command starts, "⏹ 0 ~/src" when it ends.

enum Shell {
    static let runMark = "⏵ "
    static let doneMark = "⏹ "
    // ponytail: herdr-cmd-status's defaults, copied. Read its config.json if someone changes them.
    static let delayMs: Double = 5000
    /// Seconds per half beat of the running icon's pulse.
    static let pulse = 0.35
    static let skip = [
        "claude*", "codex", "gemini", "opencode",
        "nvim", "vim", "vi", "nano", "less", "more", "man",
        "ssh", "mosh", "limactl", "lima", "lazygit", "tig", "htop", "btop", "top", "fzf", "herdr",
    ]

    struct Run: Equatable {
        let command: String
        let startMs: Double
        var endMs: Double?
        var code: Int?
    }

    struct Pane: Equatable {
        var workspace: String
        var tab: String
        var cwd: String
        var running: Run?
        /// The last long run, until you look at its workspace.
        var finished: Run?
    }

    static func skipped(_ command: String) -> Bool {
        guard let first = command.split(separator: " ").first else { return true }
        let name = (String(first) as NSString).lastPathComponent
        return skip.contains { fnmatch($0, name, 0) == 0 }
    }

    /// Folds one snapshot's panes into the runs. `looking` is the tab in front of you, if any.
    static func track(_ panes: [[String: Any]], previous: [String: Pane], looking: String?, nowMs: Double) -> [String: Pane] {
        var next: [String: Pane] = [:]
        for p in panes where p["agent"] == nil {
            guard let id = p["pane_id"] as? String, let ws = p["workspace_id"] as? String else { continue }
            let title = p["terminal_title"] as? String ?? ""
            let started = title.hasPrefix(runMark) ? String(title.dropFirst(runMark.count)) : nil
            var s = previous[id] ?? Pane(workspace: ws, tab: "", cwd: "")
            s.workspace = ws
            s.tab = p["tab_id"] as? String ?? ""
            s.cwd = p["cwd"] as? String ?? ""
            if var r = s.running, r.command != started {
                s.running = nil
                if nowMs - r.startMs >= delayMs {
                    r.endMs = nowMs
                    // The prompt title usually replaces the end mark before the next poll.
                    // herdr-cmd-status sees every title change and keeps the code in a pane token.
                    let fromTitle = title.hasPrefix(doneMark) ? Int(title.dropFirst(doneMark.count).prefix { $0.isNumber }) : nil
                    r.code = fromTitle ?? ((p["tokens"] as? [String: String])?["cmd_exit"]).flatMap { Int($0) }
                    s.finished = r
                }
            }
            if let cmd = started, s.running == nil, !skipped(cmd) { s.running = Run(command: cmd, startMs: nowMs) }
            if s.tab == looking { s.finished = nil }
            if s.running != nil || s.finished != nil { next[id] = s }
        }
        return next
    }

    /// The runs worth showing, as agents: a command still going after the delay, else the last one that finished.
    static func agents(_ panes: [String: Pane], spaceNames: [String: String], nowMs: Double) -> [Agent] {
        panes.compactMap { id, p in
            let long = p.running.flatMap { nowMs - $0.startMs >= delayMs ? $0 : nil }
            guard let r = long ?? p.finished else { return nil }
            let done = r.endMs != nil
            let title = r.code.map { $0 == 0 ? r.command : "\(r.command) (exit \($0))" } ?? r.command
            let space = spaceNames[p.workspace].flatMap { $0.isEmpty ? nil : $0 } ?? (p.cwd as NSString).lastPathComponent
            return Agent(id: id, machine: "", spaceID: p.workspace, space: space, app: "shell",
                         state: done ? .done : .working, title: title, summary: "", cwd: p.cwd,
                         isChild: false, parent: nil, statusMs: r.endMs ?? r.startMs, tabID: p.tab,
                         failed: done && (r.code ?? 0) > 0)
        }
    }
}

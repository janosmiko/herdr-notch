import AppKit
import SwiftUI

// What Herdr reports: agents, grouped into workspaces, grouped by machine.

// MARK: - Model

enum AgentState: String, CaseIterable {
    case blocked, done, working, idle
    var rank: Int { Self.allCases.firstIndex(of: self)! }
    var color: Color {
        switch self {
        // herdr-radar's title colours, from ~/.config/herdr/config.toml.
        case .blocked: return Color(hex: 0xc04a4a)
        case .done: return Color(hex: 0x4c9a5a)
        case .working: return Color(hex: 0xc78a1f)
        case .idle: return Color(hex: 0x8f95ab)
        }
    }
    var label: String { self == .blocked ? "needs you" : rawValue }
}

struct Agent: Identifiable {
    let id: String          // address: "t8" on this Mac, "build-box/t89" on another machine
    let machine: String     // "" = this Mac
    let spaceID: String
    let space: String
    let app: String
    let state: AgentState
    let title: String
    let summary: String
    let cwd: String
    let isChild: Bool
    let parent: String?
    let statusMs: Double
    var tabID = ""          // set for shell commands, which `herdr agent focus` cannot reach
    var failed = false      // a shell command that ended with a nonzero exit code
    var order = 0           // the workspace's number in Herdr's sidebar
    var bg = ""             // "⧗ 2 shells" from the netresearch.bg-activity plugin, set only while the agent is idle or done

    func with(statusMs: Double) -> Agent {
        Agent(id: id, machine: machine, spaceID: spaceID, space: space, app: app, state: state, title: title,
              summary: summary, cwd: cwd, isChild: isChild, parent: parent, statusMs: statusMs, tabID: tabID,
              failed: failed, order: order, bg: bg)
    }

    var isShell: Bool { app == "shell" }

    var appName: String {
        switch app {
        case "claude-code": return "Claude Code"
        case "codex": return "Codex"
        default: return app.prefix(1).uppercased() + app.dropFirst()
        }
    }
}

struct Workspace: Identifiable {
    let id: String
    let machine: String
    let name: String
    let agents: [Agent]     // most urgent first
    var top: Agent { agents[0] }
    var state: AgentState { top.state }
}

struct MachineGroup: Identifiable {
    let id: String
    let workspaces: [Workspace]
    var name: String { machineName(id) }
}

func machineName(_ id: String) -> String { id.isEmpty ? "This Mac" : id }

func ago(_ ms: Double) -> String {
    guard ms > 0 else { return "" }
    let s = max(0, Date().timeIntervalSince1970 - ms / 1000)
    if s < 60 { return "now" }
    if s < 3600 { return "\(Int(s / 60))m" }
    if s < 86400 { return "\(Int(s / 3600))h" }
    return "\(Int(s / 86400))d"
}

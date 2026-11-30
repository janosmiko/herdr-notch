import AppKit
import SwiftUI

// Everything the views show. Polls the Herdr TUI (`herdr api snapshot`) and turns its answer into view state.

final class Store: ObservableObject {
    @Published var machines: [MachineGroup] = []        // after the machine filter
    @Published var machineIDs: [String] = []            // every machine with agents
    @Published var counts: [AgentState: Int] = [:]      // after the machine filter, without running commands
    @Published var commands = 0                         // running shell commands and agents with background work, after the machine filter
    @Published var error: String?
    @Published var expanded = false
    @Published var showIdle = UserDefaults.standard.bool(forKey: "showIdle") {
        didSet { if persist { UserDefaults.standard.set(showIdle, forKey: "showIdle") } }
    }
    /// nil shows every machine.
    @Published var machineFilter: String? = UserDefaults.standard.string(forKey: "machine") {
        didSet { if persist { UserDefaults.standard.set(machineFilter, forKey: "machine") }; rebuild() }
    }
    /// The open panel shows either the list of workspaces or the trace over time.
    @Published var traceMode = UserDefaults.standard.bool(forKey: "traceMode") {
        didSet { if persist { UserDefaults.standard.set(traceMode, forKey: "traceMode") }; retrace() }
    }
    /// How far back the trace looks, in seconds.
    @Published var range: Double = { let r = UserDefaults.standard.double(forKey: "range"); return r > 0 ? r : 3600 }() {
        didSet { if persist { UserDefaults.standard.set(range, forKey: "range") }; retrace() }
    }
    @Published var trace: Trace?
    @Published var mini: Trace?                         // the last hour, for the small trace in the closed notch
    /// A line the closed notch shows for a few seconds when an agent finishes or starts needing you.
    struct Announcement: Equatable { let id = UUID(); let text: String; let state: AgentState; var failed = false }
    @Published var announcement: Announcement?
    @Published var newDone = 0                          // finished since you last opened the panel
    @Published var newFailed = 0                        // shell commands among those that failed
    @Published var failures = 0                         // failed shell commands, after the machine filter
    @Published var offline: [String] = []               // machines Herdr has lost its connection to
    @Published var waitingSince: Double?                // when the longest-waiting agent started needing you (ms)

    let persist: Bool
    let recorder: Recorder
    private var lastLooked = UserDefaults.standard.double(forKey: "lastLooked")
    private var pollCount = 0

    init(persist: Bool = true) {
        self.persist = persist
        recorder = Recorder(persist: persist)
        if lastLooked == 0 { lastLooked = Date().timeIntervalSince1970 }
    }

    var panelWidth: CGFloat { traceMode ? Geometry.traceWidth : Geometry.panelWidth }
    var leftStates: [AgentState] { [.blocked, .working].filter { counts[$0, default: 0] > 0 } }
    var earWidth: CGFloat {
        let leftCounts = leftStates.count + (commands > 0 ? 1 : 0)
        return waitingSince != nil || newDone + newFailed > 0 || leftCounts > 1 ? Geometry.wideEar : Geometry.ear
    }
    /// The list keeps Herdr's sidebar order, so the most urgent space is not always the first one.
    var headliner: Workspace? {
        machines.lazy.flatMap(\.workspaces).min { ($0.state.rank, -$0.top.statusMs) < ($1.state.rank, -$1.top.statusMs) }
    }
    /// The middle of the closed bar. Without a hardware notch it fits the headline, between `Geometry.minHeadlineWidth`
    /// and `Geometry.headlineWidth`, so a short title leaves no empty gaps beside it. Matches `NotchView.headline`.
    func middleWidth(_ geo: Geometry) -> CGFloat {
        guard !geo.hasNotch, let w = headliner else { return geo.notchWidth }
        let a = w.top
        let logo: CGFloat = Term.logo(a.app) == nil ? 0 : 12 + 6
        let text = Term.textWidth(w.name, size: 12.5) + 6 + Term.textWidth(a.title.isEmpty ? a.state.label : a.title, size: 12.5)
        return min(geo.notchWidth, max(Geometry.minHeadlineWidth, logo + text + 2 * 14))
    }
    @Published var hoveredID: String?                   // workspace whose detail card is showing
    @Published var pointerRow: String?                  // row under the pointer right now
    var activeRow: String? { pointerRow ?? hoveredID }
    @Published var tail: [String]?                      // latest terminal lines for the card; nil while loading
    @Published var cardHeight: CGFloat = 200

    private(set) var agents: [Agent] = []
    private var pendingHover: DispatchWorkItem?
    private let queue = DispatchQueue(label: "herdr-notch.poll")
    private let tailQueue = DispatchQueue(label: "herdr-notch.tail")
    private var polling = false

    static let rowHeight: CGFloat = 46
    static let sectionHeight: CGFloat = 30

    static let herdr: String = {
        let home = NSHomeDirectory()
        for p in ["/opt/homebrew/bin/herdr", "/usr/local/bin/herdr", "\(home)/.local/bin/herdr"]
        where FileManager.default.isExecutableFile(atPath: p) { return p }
        return "/opt/homebrew/bin/herdr"
    }()
    // The TUI has no window of its own, so "Herdr in front" means the terminal that hosts it.
    static let terminalApp = "Ghostty"
    // Written and read only on the poll queue.
    private static var focusedWorkspace: String?
    private static var since: [String: (state: AgentState, ms: Double)] = [:]
    private static var shellRuns: [String: Shell.Pane] = [:]

    // MARK: derived

    struct SectionModel: Identifiable {
        let machine: MachineGroup; let rows: [Workspace]; let hidden: Int
        var id: String { machine.id }
    }
    var sections: [SectionModel] {
        machines.map { m in
            let rows = m.workspaces.filter { showIdle || $0.state != .idle }
            return SectionModel(machine: m, rows: rows, hidden: m.workspaces.count - rows.count)
        }
    }
    var idleSpaces: Int { machines.reduce(0) { $0 + $1.workspaces.filter { $0.state == .idle }.count } }
    /// A fullscreen app covers the menu bar, so the notch stays out of sight until there is something to see.
    @Published var fullscreen = false
    @Published var hideWhenIdle = UserDefaults.standard.bool(forKey: "hideWhenIdle")
    var hidesWhenIdle: Bool { fullscreen || hideWhenIdle }
    var hasEars: Bool {
        if hidesWhenIdle {
            return counts[.blocked, default: 0] + counts[.working, default: 0] + commands + newDone + newFailed > 0
        }
        // Always on while Herdr has agents: the mini trace is worth seeing even when nothing is running right now.
        return error != nil || !offline.isEmpty || !agents.isEmpty
    }
    var showsSectionHeaders: Bool { machineFilter == nil && machineIDs.count > 1 }
    var showsSelector: Bool { machineIDs.count > 1 }
    var hovered: Workspace? {
        guard let id = hoveredID else { return nil }
        for m in machines { if let w = m.workspaces.first(where: { $0.id == id }) { return w } }
        return nil
    }

    /// Height the open panel needs for what it shows, up to the maximum (then the list scrolls).
    func panelHeight(_ geo: Geometry) -> CGFloat {
        let notices: CGFloat = (error == nil ? 0 : 26) + (offline.isEmpty ? 0 : 26)
        if traceMode, let t = trace {
            return min(Geometry.maxPanelHeight, 10 + (showsSelector ? 34 : 0) + notices + TraceLayout.height(t) + 38)
        }
        let rows = sections.reduce(0) { $0 + $1.rows.count }
        let heads = showsSectionHeaders ? CGFloat(sections.count) * (Self.sectionHeight + 4) : 6
        let list = CGFloat(rows) * Self.rowHeight + heads + (rows == 0 ? 64 : 6)
        let chrome: CGFloat = 10 + (showsSelector ? 34 : 0) + 32 + 38 + notices
        return min(Geometry.maxPanelHeight, chrome + list)
    }

    // MARK: polling

    func start() {
        poll()
        Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.poll() }
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.refreshTail() }
    }

    func poll() {
        if polling { return }
        polling = true
        pollCount += 1
        let checkMachines = pollCount % 5 == 1
        let herdrInFront = NSWorkspace.shared.frontmostApplication?.localizedName == Self.terminalApp
        queue.async {
            let result = Self.snapshot(herdrInFront: herdrInFront)
            let focus = herdrInFront ? Self.focusedSpace() : nil
            let offline = checkMachines ? Self.offlineMachines() : nil
            DispatchQueue.main.async {
                self.polling = false
                if let offline { self.offline = offline }
                switch result {
                case .success(let agents):
                    let now = Date().timeIntervalSince1970
                    let changes = self.recorder.record(agents, now: now)
                    let name = focus.flatMap { id in agents.first { $0.spaceID == id }?.space } ?? "Herdr"
                    self.recorder.recordYou(spaceID: focus, space: name, now: now)
                    self.agents = agents; self.error = nil; self.rebuild()
                    self.announce(changes)
                case .failure(let e): self.error = e.message
                }
            }
        }
    }

    /// The Herdr workspace in front of you right now, from the last snapshot.
    static func focusedSpace() -> String? { focusedWorkspace }

    // ponytail: the TUI snapshot covers this Mac only, so there are no machines to report. Add `herdr machine` if remote agents matter.
    static func offlineMachines() -> [String]? { [] }

    /// Say what just changed in the closed notch: one line, a few seconds, then it folds away.
    func announce(_ changes: [Transition]) {
        let news = changes.filter { !$0.agent.isChild && ($0.to == .blocked || $0.to == .done) }
            .sorted { $0.to.rank < $1.to.rank }
        guard let first = news.first, !expanded else { return }
        var text = first.to == .blocked ? "\(first.agent.space) needs you"
            : first.agent.isShell ? "\(first.agent.title) \(first.agent.failed ? "failed" : "finished")"
            : "\(first.agent.space) finished"
        if news.count > 1 { text += " and \(news.count - 1) more" }
        let note = Announcement(text: text, state: first.to, failed: first.agent.failed)
        withAnimation(Motion.open) { announcement = note }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            if self.announcement == note { withAnimation(Motion.close) { self.announcement = nil } }
        }
    }

    /// Opening the panel counts as looking: what finished before now is no longer news.
    func markLooked() {
        lastLooked = Date().timeIntervalSince1970
        if persist { UserDefaults.standard.set(lastLooked, forKey: "lastLooked") }
        rebuild()
    }

    func retrace() {
        trace = traceMode ? recorder.trace(range: range, now: Date().timeIntervalSince1970, machine: machineFilter) : nil
    }

    func jump(toAgent id: String) {
        if let a = agents.first(where: { $0.id == id }) { jump(to: a) }
    }

    struct PollError: Error { let message: String }

    static func run(_ args: [String], firstLineOnly: Bool = false, timeout: Double = 8) -> Data? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: herdr)
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { if p.isRunning { p.terminate() } }
        var data = Data()
        let h = out.fileHandleForReading
        while true {
            let chunk = h.availableData
            if chunk.isEmpty { break }
            data.append(chunk)
            if firstLineOnly && chunk.contains(0x0A) { break }
        }
        if p.isRunning { p.terminate() }
        return data
    }

    static func snapshot(herdrInFront: Bool = false) -> Result<[Agent], PollError> {
        guard FileManager.default.isExecutableFile(atPath: herdr) else {
            return .failure(PollError(message: "The herdr command isn't installed at \(herdr)"))
        }
        guard let data = run(["api", "snapshot"]),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let snap = (obj["result"] as? [String: Any])?["snapshot"] as? [String: Any],
              let list = snap["agents"] as? [[String: Any]]
        else { return .failure(PollError(message: "Herdr isn't answering. Start herdr in a terminal.")) }
        focusedWorkspace = snap["focused_workspace_id"] as? String
        var names: [String: String] = [:]
        var numbers: [String: Int] = [:]
        for w in snap["workspaces"] as? [[String: Any]] ?? [] {
            if let id = w["workspace_id"] as? String {
                names[id] = w["label"] as? String
                numbers[id] = w["number"] as? Int
            }
        }
        let agents = list.compactMap { parse($0, spaceNames: names) }
        let nowMs = Date().timeIntervalSince1970 * 1000
        since = stamp(agents, previous: since, nowMs: nowMs)
        shellRuns = Shell.track(snap["panes"] as? [[String: Any]] ?? [], previous: shellRuns,
                                looking: herdrInFront ? snap["focused_tab_id"] as? String : nil, nowMs: nowMs)
        let all = agents.map { $0.with(statusMs: since[$0.id]?.ms ?? 0) } + Shell.agents(shellRuns, spaceNames: names, nowMs: nowMs)
        return .success(all.map { var a = $0; a.order = numbers[a.spaceID] ?? .max; return a })
    }

    /// Herdr reports no time of the last state change, so the app takes the first poll that saw the state.
    /// Agents that are gone drop out, so the table stays as big as the agent list.
    static func stamp(_ agents: [Agent], previous: [String: (state: AgentState, ms: Double)], nowMs: Double)
        -> [String: (state: AgentState, ms: Double)] {
        var next: [String: (state: AgentState, ms: Double)] = [:]
        for a in agents {
            if let p = previous[a.id], p.state == a.state { next[a.id] = p } else { next[a.id] = (a.state, nowMs) }
        }
        return next
    }

    static func parse(_ t: [String: Any], spaceNames: [String: String]) -> Agent? {
        guard let pane = t["pane_id"] as? String,
              let s = t["agent_status"] as? String, let state = AgentState(rawValue: s)
        else { return nil }
        let cwd = t["cwd"] as? String ?? ""
        let spaceID = t["workspace_id"] as? String ?? ""
        let space = spaceNames[spaceID].flatMap { $0.isEmpty ? nil : $0 } ?? (cwd as NSString).lastPathComponent
        let app = t["agent"] as? String ?? "agent"
        return Agent(id: pane, machine: "", spaceID: spaceID, space: space,
                     app: app == "claude" ? "claude-code" : app, state: state,
                     title: (t["terminal_title_stripped"] as? String ?? "").trimmingCharacters(in: .whitespaces),
                     summary: "", cwd: cwd, isChild: false, parent: nil, statusMs: 0,
                     bg: (t["tokens"] as? [String: String])?["bg"] ?? "")
    }

    func apply(_ list: [Agent]) { agents = list; rebuild() }

    func rebuild() {
        let ids = Set(agents.map { $0.machine })
        machineIDs = ids.sorted { a, b in a.isEmpty ? true : (b.isEmpty ? false : a < b) }
        if let f = machineFilter, !ids.isEmpty, !ids.contains(f) { machineFilter = nil; return }
        let shown = agents.filter { machineFilter == nil || $0.machine == machineFilter }
        var c: [AgentState: Int] = [:]
        for a in shown where !(a.isShell && a.state == .working) && !a.failed { c[a.state, default: 0] += 1 }
        commands = shown.filter { ($0.isShell && $0.state == .working) || !$0.bg.isEmpty }.count
        failures = shown.filter(\.failed).count
        let spaces = Dictionary(grouping: shown, by: { $0.spaceID }).map { (id, list) -> Workspace in
            let sorted = list.sorted { ($0.state.rank, -$0.statusMs) < ($1.state.rank, -$1.statusMs) }
            return Workspace(id: id, machine: sorted[0].machine, name: sorted[0].space, agents: sorted)
        }
        let byMachine = Dictionary(grouping: spaces, by: { $0.machine })
        machines = machineIDs.filter { byMachine[$0] != nil }.map { m in
            MachineGroup(id: m, workspaces: byMachine[m]!.sorted {
                ($0.top.order, $0.state.rank, -$0.top.statusMs) < ($1.top.order, $1.state.rank, -$1.top.statusMs)
            })
        }
        counts = c
        let fresh = shown.filter { $0.state == .done && !$0.isChild && $0.statusMs / 1000 > lastLooked }
        newFailed = fresh.filter(\.failed).count
        newDone = fresh.count - newFailed
        waitingSince = shown.filter { $0.state == .blocked }.map { $0.statusMs }.filter { $0 > 0 }.min()
        retrace()
        mini = recorder.trace(range: 3600, now: Date().timeIntervalSince1970, machine: machineFilter, limit: 4)
        if hoveredID != nil && hovered == nil { clearHover() }
    }

    // MARK: detail card

    /// Show a workspace's card after a short dwell, so sweeping across rows doesn't flicker through them.
    func requestHover(_ id: String) {
        pendingHover?.cancel()
        guard id != hoveredID else { return }
        let w = DispatchWorkItem { [weak self] in
            guard let self, self.expanded else { return }
            withAnimation(Motion.card) { self.hoveredID = id }
            self.tail = nil
            self.refreshTail()
        }
        pendingHover = w
        DispatchQueue.main.asyncAfter(deadline: .now() + (hoveredID == nil ? 0.22 : 0.14), execute: w)
    }
    func cancelPendingHover() { pendingHover?.cancel() }

    /// The row `by` places away from `from`, held at the first and last row.
    static func step(_ ids: [String], from: String?, by: Int) -> String? {
        guard !ids.isEmpty else { return nil }
        guard let from, let i = ids.firstIndex(of: from) else { return ids[0] }
        return ids[min(max(i + by, 0), ids.count - 1)]
    }

    var rowIDs: [String] { sections.flatMap { $0.rows.map(\.id) } }

    /// The digit that picks a row: its place in the list, for the first nine rows.
    static func number(of id: String, in ids: [String]) -> Int? {
        guard let i = ids.firstIndex(of: id), i < 9 else { return nil }
        return i + 1
    }

    func openRow(_ n: Int) {
        let ids = rowIDs
        guard !traceMode, n <= ids.count else { return }
        hoveredID = ids[n - 1]
        openSelected()
    }

    /// Moves the keyboard selection, which is the row whose card shows.
    func moveSelection(by: Int) {
        guard !traceMode, let id = Self.step(rowIDs, from: hoveredID, by: by),
              id != hoveredID else { return }
        pendingHover?.cancel()
        withAnimation(Motion.glide) { hoveredID = id; pointerRow = nil }
        tail = nil
        refreshTail()
    }

    /// Swaps the list and the trace. The trace has no rows to select, and a selected row keeps its card open.
    func toggleView() {
        withAnimation(Motion.open) { traceMode.toggle() }
        if traceMode { clearHover() } else { moveSelection(by: 0) }
    }

    func openSelected() {
        if let w = hovered { jump(to: w.top) }
    }
    func clearHover() {
        pendingHover?.cancel()
        withAnimation(Motion.card) { hoveredID = nil; pointerRow = nil }
        tail = nil
    }

    func refreshTail() {
        guard expanded, let w = hovered else { return }
        let address = w.top.id
        tailQueue.async {
            let lines = Self.readTail(address)
            DispatchQueue.main.async {
                guard self.hovered?.top.id == address else { return }
                if self.tail != lines { self.tail = lines }
            }
        }
    }

    /// The last things an agent said, rebuilt into readable paragraphs: the terminal's hard-wrapped lines are joined
    /// back into sentences, and its borders, prompts, tool calls and status bars are left out. Newest last.
    static func readTail(_ address: String, keep: Int = 2) -> [String] {
        guard let data = run(["pane", "read", address, "--lines", "20"], timeout: 6), let text = String(data: data, encoding: .utf8) else { return [] }
        let chrome = ["auto mode on", "to manage", "for shortcuts", "bypass permissions", "/restart to apply", "esc to interrupt",
                      "Ask Codex", "/clear to save", " default · ", "context left", "Compacted while idle", "still running in background",
                      "Skills restored", "Referenced file", "ctrl+o to expand", "ctrl+r to expand"]
        let speech: Set<Character> = ["●", "⏺", "•", "※"]             // starts something the agent said
        let noise: Set<Character> = ["⎿", "└", "∟", "❯", "›", ">", "⏵", "✻", "✶", "✳", "✢", "✽", "*"]   // tool output, prompts, spinners
        let toolCall = try! NSRegularExpression(pattern: "^[A-Z][A-Za-z]+(\\(.*|\\s+\\d+ (lines?|files?).*)$")
        let listItem = try! NSRegularExpression(pattern: "^(- |\\d+[.)] )")
        func matches(_ r: NSRegularExpression, _ t: String) -> Bool { r.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil }

        var blocks: [String] = []
        var current = ""
        var skipping = false            // inside tool output or a prompt: drop lines until the next blank line or speech
        func close() {
            let t = current.trimmingCharacters(in: .whitespacesAndNewlines)
            // "Worked for 1h 27m", "Brewed for 2m": a timer line, not something the agent said.
            let timer = t.range(of: "^[A-Z]\\p{L}+ for \\d", options: .regularExpression) != nil
            if t.count >= 16 && !timer { blocks.append(t) }
            current = ""
        }
        for raw in text.components(separatedBy: "\n") {
            let scalars = raw.unicodeScalars.filter { !(0x2500...0x259F).contains($0.value) && $0.value != 0x1B }
            var line = String(String.UnicodeScalarView(scalars)).trimmingCharacters(in: .whitespaces)
            if line.isEmpty { close(); skipping = false; continue }
            if chrome.contains(where: { line.contains($0) }) { continue }
            let first = line.first!
            if speech.contains(first) {
                close(); skipping = false
                line = String(line.dropFirst()).trimmingCharacters(in: .whitespaces)
                if line.lowercased().hasPrefix("recap:") { line = "Recap: " + line.dropFirst(6).trimmingCharacters(in: .whitespaces) }
                if matches(toolCall, line) { skipping = true; continue }
            } else if noise.contains(first) {
                close(); skipping = true; continue
            }
            if skipping { continue }
            line = line.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
            if matches(listItem, line) {
                current += (current.isEmpty ? "" : "\n") + "–  " + line.replacingOccurrences(of: "^(- |\\d+[.)] )", with: "", options: .regularExpression)
            } else {
                current += (current.isEmpty || current.hasSuffix("\n") ? "" : " ") + line
            }
        }
        close()
        return Array(blocks.suffix(keep))
    }

    func jump(to a: Agent) {
        expanded = false
        queue.async {
            _ = Self.run(a.app == "shell" ? ["tab", "focus", a.tabID] : ["agent", "focus", a.id], timeout: 5)
            DispatchQueue.main.async {
                NSWorkspace.shared.runningApplications.first { $0.localizedName == Self.terminalApp }?.activate()
            }
        }
    }
}

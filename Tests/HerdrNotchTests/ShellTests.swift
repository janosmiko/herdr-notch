import Testing
@testable import HerdrNotch

private func pane(_ title: String, id: String = "w1:p2", ws: String = "w1") -> [String: Any] {
    ["pane_id": id, "workspace_id": ws, "tab_id": "w1:t3", "cwd": "/src/api", "terminal_title": title]
}

@Test func longCommandShowsAsWorkingAfterTheDelay() throws {
    var runs = Shell.track([pane("⏵ make build")], previous: [:], looking: nil, nowMs: 0)
    #expect(Shell.agents(runs, spaceNames: [:], nowMs: 4000).isEmpty)
    runs = Shell.track([pane("⏵ make build")], previous: runs, looking: nil, nowMs: 6000)
    let a = try #require(Shell.agents(runs, spaceNames: ["w1": "api"], nowMs: 6000).first)
    #expect(a.state == .working && a.app == "shell" && a.title == "make build" && a.space == "api")
    #expect(a.statusMs == 0 && a.tabID == "w1:t3")
}

@Test func finishedCommandShowsAsDoneWithItsExitCode() throws {
    var runs = Shell.track([pane("⏵ make test")], previous: [:], looking: nil, nowMs: 0)
    runs = Shell.track([pane("⏹ 2 ~/src")], previous: runs, looking: nil, nowMs: 9000)
    let a = try #require(Shell.agents(runs, spaceNames: [:], nowMs: 9000).first)
    #expect(a.state == .done && a.failed && a.title == "make test (exit 2)" && a.statusMs == 9000)
    // The prompt title replaced the end mark before the poll saw it.
    runs = Shell.track([pane("⏵ make test")], previous: [:], looking: nil, nowMs: 0)
    runs = Shell.track([pane("~/src")], previous: runs, looking: nil, nowMs: 9000)
    #expect(Shell.agents(runs, spaceNames: [:], nowMs: 9000).first?.title == "make test")
}

@Test func shortAndSkippedCommandsNeverShow() {
    var runs = Shell.track([pane("⏵ ls")], previous: [:], looking: nil, nowMs: 0)
    runs = Shell.track([pane("⏹ 0 ~/src")], previous: runs, looking: nil, nowMs: 3000)
    #expect(runs.isEmpty)
    runs = Shell.track([pane("⏵ nvim main.go")], previous: [:], looking: nil, nowMs: 0)
    #expect(runs.isEmpty)
    runs = Shell.track([pane("⏵ claude --resume")], previous: [:], looking: nil, nowMs: 0)
    #expect(runs.isEmpty)
}

@Test func lookingAtTheTabClearsDone() {
    var runs = Shell.track([pane("⏵ make")], previous: [:], looking: nil, nowMs: 0)
    runs = Shell.track([pane("⏹ 0 ~")], previous: runs, looking: nil, nowMs: 9000)
    // Another tab of the same workspace is not looking at the command.
    #expect(Shell.track([pane("~")], previous: runs, looking: "w1:t1", nowMs: 12000).count == 1)
    #expect(Shell.track([pane("~")], previous: runs, looking: "w1:t3", nowMs: 12000).isEmpty)
}

@Test func exitTokenGivesTheCodeThatThePromptTitleHid() throws {
    var runs = Shell.track([pane("⏵ make test")], previous: [:], looking: nil, nowMs: 0)
    var ended = pane("~/src")
    ended["tokens"] = ["cmd_exit": "2"]
    runs = Shell.track([ended], previous: runs, looking: nil, nowMs: 9000)
    let a = try #require(Shell.agents(runs, spaceNames: [:], nowMs: 9000).first)
    #expect(a.state == .done && a.failed && a.title == "make test (exit 2)")
    ended["tokens"] = ["cmd_exit": "0"]
    runs = Shell.track([pane("⏵ make test")], previous: [:], looking: nil, nowMs: 0)
    runs = Shell.track([ended], previous: runs, looking: nil, nowMs: 9000)
    #expect(Shell.agents(runs, spaceNames: [:], nowMs: 9000).first?.failed == false)
}

@Test func doneStaysWhileTheNextCommandIsShort() throws {
    var runs = Shell.track([pane("⏵ make")], previous: [:], looking: nil, nowMs: 0)
    runs = Shell.track([pane("⏹ 0 ~")], previous: runs, looking: nil, nowMs: 9000)
    runs = Shell.track([pane("⏵ git status")], previous: runs, looking: nil, nowMs: 12000)
    #expect(Shell.agents(runs, spaceNames: [:], nowMs: 12000).first?.state == .done)
    runs = Shell.track([pane("⏵ git status")], previous: runs, looking: nil, nowMs: 18000)
    #expect(Shell.agents(runs, spaceNames: [:], nowMs: 18000).first?.title == "git status")
}

@Test func agentPanesAndClosedPanesDropOut() {
    var agentPane = pane("⏵ make")
    agentPane["agent"] = "claude"
    #expect(Shell.track([agentPane], previous: [:], looking: nil, nowMs: 0).isEmpty)
    let runs = Shell.track([pane("⏵ make")], previous: [:], looking: nil, nowMs: 0)
    #expect(Shell.track([], previous: runs, looking: nil, nowMs: 3000).isEmpty)
}

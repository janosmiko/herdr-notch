import Testing
@testable import HerdrNotch

@Test func parsesHerdrAgent() throws {
    let t: [String: Any] = ["pane_id": "w50:p1", "workspace_id": "w50", "agent": "claude", "agent_status": "blocked",
                            "cwd": "/src/terraform", "terminal_title_stripped": " Fix WAF "]
    let a = try #require(Store.parse(t, spaceNames: ["w50": "infra"]))
    #expect(a.id == "w50:p1" && a.spaceID == "w50" && a.space == "infra")
    #expect(a.state == .blocked && a.app == "claude-code" && a.title == "Fix WAF")
    #expect(Store.parse(t, spaceNames: [:])?.space == "terraform")
}

@Test func skipsUnknownStatus() {
    #expect(Store.parse(["pane_id": "w1:p1", "agent_status": "unknown"], spaceNames: [:]) == nil)
    #expect(Store.parse(["agent_status": "idle"], spaceNames: [:]) == nil)
}

@Test func stampKeepsTimeUntilStateChanges() throws {
    let t: [String: Any] = ["pane_id": "p", "workspace_id": "w", "agent_status": "working"]
    let working = try #require(Store.parse(t, spaceNames: [:]))
    var done = t; done["agent_status"] = "done"
    let finished = try #require(Store.parse(done, spaceNames: [:]))

    let first = Store.stamp([working], previous: [:], nowMs: 100)
    #expect(Store.stamp([working], previous: first, nowMs: 200)["p"]?.ms == 100)
    #expect(Store.stamp([finished], previous: first, nowMs: 300)["p"]?.ms == 300)
    #expect(Store.stamp([], previous: first, nowMs: 400).isEmpty)
}

import Testing
@testable import HerdrNotch

private func display(_ id: String, type: Int) -> [String: Any] {
    ["Display Identifier": id, "Current Space": ["ManagedSpaceID": 371, "type": type]]
}

@Test func aFullscreenSpaceOnTheNotchDisplayCounts() {
    #expect(Fullscreen.current(in: [display("A", type: 4)], display: "A"))
    #expect(!Fullscreen.current(in: [display("A", type: 0)], display: "A"))
    #expect(!Fullscreen.current(in: [display("A", type: 0), display("B", type: 4)], display: "A"))
    #expect(Fullscreen.current(in: [display("Main", type: 4)], display: "A"))
    #expect(!Fullscreen.current(in: [], display: "A"))
}

@Test func fullscreenHidesTheNotchUntilSomethingHappens() {
    func agent(_ state: AgentState) -> Agent {
        Agent(id: "w1:p1", machine: "", spaceID: "w1", space: "w1", app: "claude-code", state: state,
              title: "", summary: "", cwd: "", isChild: false, parent: nil, statusMs: 0)
    }
    let store = Store(persist: false)
    store.apply([agent(.idle)])
    #expect(store.hasEars)
    store.fullscreen = true
    #expect(!store.hasEars)
    store.newFailed = 1
    #expect(store.hasEars)
    store.newFailed = 0
    store.apply([agent(.working)])
    #expect(store.hasEars)
}

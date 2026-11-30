import Foundation
import Testing
@testable import HerdrNotch

@Test func thePanelWaitsLongerRightAfterItResizes() {
    #expect(Motion.closeDelay(sinceResize: nil) == 0.28)
    #expect(Motion.closeDelay(sinceResize: 0.2) == 1.2)
    #expect(Motion.closeDelay(sinceResize: 5) == 0.28)
}

@Test func aChangedBarIsADifferentGeometry() {
    let d = UserDefaults(suiteName: "panel-\(UUID())")!
    let plain = Geometry(notchWidth: 190, notchHeight: 32)
    var pill = plain
    d.set(24.0, forKey: "barHeight")
    pill.applyBar(d)
    #expect(pill != plain)
}

@Test func hideWhenIdleHidesTheNotchUntilSomethingHappens() {
    func agent(_ state: AgentState) -> Agent {
        Agent(id: "w1:p1", machine: "", spaceID: "w1", space: "w1", app: "claude-code", state: state,
              title: "", summary: "", cwd: "", isChild: false, parent: nil, statusMs: 0)
    }
    let store = Store(persist: false)
    store.apply([agent(.idle)])
    store.hideWhenIdle = true
    #expect(store.hidesWhenIdle)
    #expect(!store.hasEars)
    store.commands = 1
    #expect(store.hasEars)
}

@Test func backgroundWorkOfAnIdleAgentCountsAsACommand() {
    var idle = Agent(id: "w1:p1", machine: "", spaceID: "w1", space: "w1", app: "claude-code", state: .idle,
                     title: "", summary: "", cwd: "", isChild: false, parent: nil, statusMs: 0)
    let store = Store(persist: false)
    store.apply([idle])
    #expect(store.commands == 0)
    idle.bg = "⧗ 1 shell"
    store.apply([idle])
    #expect(store.commands == 1)
}

private func agent(_ id: String, _ state: AgentState, order: Int, bg: String = "") -> Agent {
    var a = Agent(id: id, machine: "", spaceID: id, space: id, app: "claude-code", state: state,
                  title: "", summary: "", cwd: "", isChild: false, parent: nil, statusMs: 0)
    a.order = order
    a.bg = bg
    return a
}

@Test func theHeadlineShowsTheMostUrgentSpaceNotTheFirstInTheSidebar() {
    let store = Store(persist: false)
    store.apply([agent("w1", .idle, order: 1), agent("w3", .working, order: 3)])
    #expect(store.headliner?.id == "w3")
}

@Test func theMiddleFitsTheHeadlineOnScreensWithoutANotch() {
    let store = Store(persist: false)
    let a = Agent(id: "w1", machine: "", spaceID: "w1", space: "lfk", app: "claude-code", state: .working,
                  title: "lfk issue 954 CRD", summary: "", cwd: "", isChild: false, parent: nil, statusMs: 0)
    store.apply([a])
    let flat = Geometry(notchWidth: Geometry.headlineWidth, notchHeight: 24, hasNotch: false)
    let short = store.middleWidth(flat)
    #expect(short > 0 && short < Geometry.headlineWidth)

    let long = Agent(id: "w1", machine: "", spaceID: "w1", space: "lfk", app: "claude-code", state: .working,
                     title: String(repeating: "very long title ", count: 10), summary: "", cwd: "",
                     isChild: false, parent: nil, statusMs: 0)
    store.apply([long])
    #expect(store.middleWidth(flat) == Geometry.headlineWidth)

    let notch = Geometry(notchWidth: 190, notchHeight: 32)
    store.apply([a])
    #expect(store.middleWidth(notch) == 190)

    let tiny = Agent(id: "w1", machine: "", spaceID: "w1", space: "x", app: "claude-code", state: .working,
                     title: "y", summary: "", cwd: "", isChild: false, parent: nil, statusMs: 0)
    store.apply([tiny])
    #expect(store.middleWidth(flat) == Geometry.minHeadlineWidth)
    #expect(store.middleWidth(notch) == 190)
}

@Test func twoCountsOnTheLeftWidenTheEars() {
    let store = Store(persist: false)
    store.apply([agent("w1", .working, order: 1)])
    #expect(store.earWidth == Geometry.ear)
    store.apply([agent("w1", .working, order: 1), agent("w2", .idle, order: 2, bg: "⧗ 1 shell")])
    #expect(store.earWidth == Geometry.wideEar)
}

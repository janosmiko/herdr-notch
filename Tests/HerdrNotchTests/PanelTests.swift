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

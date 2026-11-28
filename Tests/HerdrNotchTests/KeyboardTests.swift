import Testing
@testable import HerdrNotch

@Test func selectionStepsThroughRowsAndStopsAtTheEnds() {
    let ids = ["a", "b", "c"]
    #expect(Store.step(ids, from: nil, by: 1) == "a")
    #expect(Store.step(ids, from: nil, by: -1) == "a")
    #expect(Store.step(ids, from: "a", by: 1) == "b")
    #expect(Store.step(ids, from: "c", by: 1) == "c")
    #expect(Store.step(ids, from: "a", by: -1) == "a")
    // A row that went away starts the selection over.
    #expect(Store.step(ids, from: "gone", by: 1) == "a")
    #expect(Store.step([], from: nil, by: 1) == nil)
}

@Test func workspacesFollowHerdrsOrderNotUrgency() {
    func agent(_ space: String, _ state: AgentState, order: Int) -> Agent {
        var a = Agent(id: "\(space):p1", machine: "", spaceID: space, space: space, app: "claude-code", state: state,
                      title: "", summary: "", cwd: "", isChild: false, parent: nil, statusMs: 0)
        a.order = order
        return a
    }
    let store = Store(persist: false)
    store.showIdle = true
    store.apply([agent("w3", .blocked, order: 3), agent("w1", .idle, order: 1), agent("w2", .working, order: 2)])
    #expect(store.machines.first?.workspaces.map(\.id) == ["w1", "w2", "w3"])
}

@Test func keysMapToMoves() {
    #expect(Keys.action(chars: "j", keyCode: 38, control: false) == .down)
    #expect(Keys.action(chars: "k", keyCode: 40, control: false) == .up)
    #expect(Keys.action(chars: "\u{0E}", keyCode: 45, control: true) == .down)   // ctrl+n
    #expect(Keys.action(chars: "\u{10}", keyCode: 35, control: true) == .up)     // ctrl+p
    #expect(Keys.action(chars: "", keyCode: 125, control: false) == .down)       // arrow down
    #expect(Keys.action(chars: "", keyCode: 126, control: false) == .up)         // arrow up
    #expect(Keys.action(chars: "\r", keyCode: 36, control: false) == .open)
    #expect(Keys.action(chars: "\u{1B}", keyCode: 53, control: false) == .close)
    #expect(Keys.action(chars: "x", keyCode: 7, control: false) == nil)
    #expect(Keys.action(chars: "3", keyCode: 20, control: false) == .pick(3))
    #expect(Keys.action(chars: "9", keyCode: 92, control: false) == .pick(9))     // keypad 9
    #expect(Keys.action(chars: "0", keyCode: 29, control: false) == nil)
    #expect(Keys.action(chars: "\t", keyCode: 48, control: false) == .toggleView)
}

@Test func rowNumbersCountOnlyTheFirstNine() {
    let ids = (1...11).map { "w\($0)" }
    #expect(Store.number(of: "w1", in: ids) == 1)
    #expect(Store.number(of: "w9", in: ids) == 9)
    #expect(Store.number(of: "w10", in: ids) == nil)
    #expect(Store.number(of: "gone", in: ids) == nil)
}

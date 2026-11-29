import Foundation
import Testing
@testable import HerdrNotch

@Test func theClosedBarFillsTheNotchUnlessSetOtherwise() {
    let d = UserDefaults(suiteName: "bar-\(UUID())")!
    var geo = Geometry(notchWidth: 190, notchHeight: 32)
    geo.applyBar(d)
    #expect(geo.barHeight == 32)
    #expect(geo.barTop == 0)
    #expect(geo.barTopRadius == 0)
}

@Test func aFloatingBarIsAPill() {
    let d = UserDefaults(suiteName: "bar-\(UUID())")!
    d.set(24.0, forKey: "barHeight")
    d.set(2.0, forKey: "barTop")
    d.set(12.0, forKey: "barRadius")
    var geo = Geometry(notchWidth: 190, notchHeight: 32)
    geo.applyBar(d)
    #expect(geo.barHeight == 24)
    #expect(geo.barTop == 2)
    #expect(geo.barRadius == 12)
    #expect(geo.barTopRadius == 12)
}

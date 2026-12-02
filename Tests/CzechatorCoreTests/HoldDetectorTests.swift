import Foundation
import Testing

@testable import CzechatorCore

private func detector(_ modifier: ModifierKey = .rightCommand, holdMs: Int = 300) -> HoldDetector {
    HoldDetector(modifier: modifier, holdMs: holdMs)
}

@Test func holdBeginsAfterHoldMsAndEndsOnRelease() {
    var d = detector()
    #expect(d.accept(.modifierPressed(.rightCommand), at: 0.0) == .armed(confirmAt: 0.3))
    #expect(d.confirm(at: 0.3) == .began)
    #expect(d.accept(.modifierReleased(.rightCommand), at: 2.0) == .ended)
}

@Test func tapNeverBegins() {
    var d = detector()
    _ = d.accept(.modifierPressed(.rightCommand), at: 0.0)
    #expect(d.accept(.modifierReleased(.rightCommand), at: 0.1) == nil)
    #expect(d.confirm(at: 0.3) == nil)
}

@Test func earlyConfirmIsIgnored() {
    var d = detector()
    _ = d.accept(.modifierPressed(.rightCommand), at: 0.0)
    #expect(d.confirm(at: 0.2) == nil)
    // Still armed: the real confirmation afterwards works.
    #expect(d.confirm(at: 0.3) == .began)
}

@Test func shortcutBeforeConfirmationNeverBegins() {
    var d = detector()
    _ = d.accept(.modifierPressed(.rightCommand), at: 0.0)
    #expect(d.accept(.otherKeyDown, at: 0.1) == nil)
    #expect(d.confirm(at: 0.3) == nil)
    #expect(d.accept(.modifierReleased(.rightCommand), at: 0.4) == nil)
}

@Test func shortcutAfterConfirmationCancels() {
    var d = detector()
    _ = d.accept(.modifierPressed(.rightCommand), at: 0.0)
    #expect(d.confirm(at: 0.3) == .began)
    #expect(d.accept(.otherKeyDown, at: 0.5) == .cancelled)
    #expect(d.accept(.modifierReleased(.rightCommand), at: 0.6) == nil)
}

@Test func otherModifierAfterConfirmationCancels() {
    var d = detector()
    _ = d.accept(.modifierPressed(.rightCommand), at: 0.0)
    #expect(d.confirm(at: 0.3) == .began)
    #expect(d.accept(.otherModifierChanged, at: 0.5) == .cancelled)
    #expect(d.accept(.modifierReleased(.rightCommand), at: 0.6) == nil)
}

@Test func otherWatchedKeyIsIgnored() {
    var d = detector(.rightCommand)
    #expect(d.accept(.modifierPressed(.leftCommand), at: 0.0) == nil)
    #expect(d.confirm(at: 0.3) == nil)
    #expect(d.accept(.modifierReleased(.leftCommand), at: 0.5) == nil)
}

@Test func detectorIsReusable() {
    var d = detector()
    for start in [0.0, 5.0] {
        #expect(
            d.accept(.modifierPressed(.rightCommand), at: start)
                == .armed(confirmAt: start + 0.3))
        #expect(d.confirm(at: start + 0.3) == .began)
        #expect(d.accept(.modifierReleased(.rightCommand), at: start + 1.0) == .ended)
    }
}

@Test func pressWhileHoldingCancelsAndResets() {
    var d = detector()
    _ = d.accept(.modifierPressed(.rightCommand), at: 0.0)
    #expect(d.confirm(at: 0.3) == .began)
    #expect(d.accept(.modifierPressed(.rightCommand), at: 0.5) == .cancelled)
    #expect(d.accept(.modifierReleased(.rightCommand), at: 0.6) == nil)
}

@Test func pressWhilePressedResetsWithoutBegin() {
    var d = detector()
    _ = d.accept(.modifierPressed(.rightCommand), at: 0.0)
    #expect(d.accept(.modifierPressed(.rightCommand), at: 0.1) == nil)
    #expect(d.confirm(at: 0.4) == nil)
}

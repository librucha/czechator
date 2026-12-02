import AppKit
import CoreGraphics
import CzechatorCore
import Foundation
import Testing

@testable import CzechatorApp

private func mouse(_ type: NSEvent.EventType) -> NSEvent {
    NSEvent.mouseEvent(
        with: type, location: .zero, modifierFlags: [.command], timestamp: 1,
        windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
}

@Test func aClickDuringTheHoldSpoilsIt() {
    // Right-cmd-click: without this the hold would open the microphone.
    for type in [NSEvent.EventType.leftMouseDown, .rightMouseDown, .otherMouseDown] {
        #expect(HoldMonitor.translate(mouse(type), watching: .rightCommand) == .otherKeyDown)
    }
}

@Test func aScrollDuringTheHoldSpoilsIt() throws {
    // NSEvent has no scroll-wheel factory; CGEvent does, and needs no window.
    let cgEvent = try #require(
        CGEvent(
            scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 1, wheel2: 0,
            wheel3: 0))
    let scroll = try #require(NSEvent(cgEvent: cgEvent))
    #expect(scroll.type == .scrollWheel)
    #expect(HoldMonitor.translate(scroll, watching: .rightCommand) == .otherKeyDown)
}

@Test func keysTranslateAsForTheDoubleTap() {
    let press = NSEvent.keyEvent(
        with: .flagsChanged, location: .zero, modifierFlags: [.command], timestamp: 1,
        windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
        isARepeat: false, keyCode: 54)!
    #expect(
        HoldMonitor.translate(press, watching: .rightCommand) == .modifierPressed(.rightCommand))
}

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

private func scroll() throws -> NSEvent {
    // NSEvent has no scroll-wheel factory; CGEvent does, and needs no window.
    let cgEvent = try #require(
        CGEvent(
            scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 1, wheel2: 0,
            wheel3: 0))
    let event = try #require(NSEvent(cgEvent: cgEvent))
    #expect(event.type == .scrollWheel)
    return event
}

private let clicks: [NSEvent.EventType] = [.leftMouseDown, .rightMouseDown, .otherMouseDown]

@Test func aClickBeforeConfirmationSpoilsTheHold() {
    // Right-cmd-click: without this the hold would open the microphone.
    for type in clicks {
        #expect(
            HoldMonitor.translate(mouse(type), watching: .rightCommand, holding: false)
                == .otherKeyDown)
    }
}

@Test func aScrollBeforeConfirmationSpoilsTheHold() throws {
    #expect(
        HoldMonitor.translate(try scroll(), watching: .rightCommand, holding: false)
            == .otherKeyDown)
}

@Test func mouseInputWhileDictatingIsDropped() throws {
    // Scrolling or clicking during a long dictation must not throw it away.
    for type in clicks {
        #expect(HoldMonitor.translate(mouse(type), watching: .rightCommand, holding: true) == nil)
    }
    #expect(HoldMonitor.translate(try scroll(), watching: .rightCommand, holding: true) == nil)
}

@Test func aKeyWhileDictatingStillCounts() {
    let key = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [.command], timestamp: 1,
        windowNumber: 0, context: nil, characters: "a", charactersIgnoringModifiers: "a",
        isARepeat: false, keyCode: 0)!
    #expect(HoldMonitor.translate(key, watching: .rightCommand, holding: true) == .otherKeyDown)
}

@Test func keysTranslateAsForTheDoubleTap() {
    let press = NSEvent.keyEvent(
        with: .flagsChanged, location: .zero, modifierFlags: [.command], timestamp: 1,
        windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
        isARepeat: false, keyCode: 54)!
    #expect(
        HoldMonitor.translate(press, watching: .rightCommand, holding: false)
            == .modifierPressed(.rightCommand))
}

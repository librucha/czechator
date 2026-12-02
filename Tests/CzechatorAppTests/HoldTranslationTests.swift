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

@Test func aClickWhileDictatingCancelsIt() {
    // Ruling J': a click joins the hold like another key (a cmd-click in the
    // making), so the dictation is thrown away.
    for type in clicks {
        #expect(
            HoldMonitor.translate(mouse(type), watching: .rightCommand, holding: true)
                == .otherKeyDown)
    }
}

@Test func aScrollWhileDictatingIsDropped() throws {
    // Scrolling through a document while speaking must not throw it away.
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

private func flagsChanged(_ keyCode: UInt16, _ flags: NSEvent.ModifierFlags) -> NSEvent {
    NSEvent.keyEvent(
        with: .flagsChanged, location: .zero, modifierFlags: flags, timestamp: 1,
        windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
        isARepeat: false, keyCode: keyCode)!
}

@Test func aPressWithAnotherModifierAlreadyHeldIsSpoiled() {
    // ⇧ (or ⌃, ⌥, fn) held first, then right ⌘: a shortcut in the making.
    for extra: NSEvent.ModifierFlags in [.shift, .control, .option, .function] {
        #expect(
            HoldMonitor.translate(
                flagsChanged(0x36, [.command, extra]), watching: .rightCommand, holding: false)
                == .otherModifierChanged)
    }
    // Watching right ⌥ with ⌘ already down.
    #expect(
        HoldMonitor.translate(
            flagsChanged(0x3D, [.option, .command]), watching: .rightOption, holding: false)
            == .otherModifierChanged)
}

@Test func capsLockDoesNotSpoilThePress() {
    #expect(
        HoldMonitor.translate(
            flagsChanged(0x36, [.command, .capsLock]), watching: .rightCommand, holding: false)
            == .modifierPressed(.rightCommand))
}

@Test func shiftHeldThenRightCommandHeldPastHoldMsNeverBegins() {
    var detector = HoldDetector(modifier: .rightCommand, holdMs: 300)
    let events = [
        flagsChanged(0x38, [.shift]),  // left ⇧ down
        flagsChanged(0x36, [.shift, .command]),  // right ⌘ down, ⇧ still held
    ]
    var armed = false
    for (n, event) in events.enumerated() {
        guard
            let translated = HoldMonitor.translate(
                event, watching: .rightCommand, holding: false)
        else { continue }
        if case .armed = detector.accept(translated, at: Double(n) * 0.01) { armed = true }
    }
    #expect(!armed)
    #expect(detector.confirm(at: 1) == nil)
}

@Test func otherModifiersHeldIgnoresTheWatchedKeysOwnFlag() {
    #expect(!HoldMonitor.otherModifiersHeld([.command], watching: .rightCommand))
    #expect(!HoldMonitor.otherModifiersHeld([.command, .capsLock], watching: .leftCommand))
    #expect(HoldMonitor.otherModifiersHeld([.command, .shift], watching: .rightCommand))
    #expect(HoldMonitor.otherModifiersHeld([.command, .control], watching: .rightCommand))
    #expect(HoldMonitor.otherModifiersHeld([.command, .option], watching: .rightCommand))
    #expect(HoldMonitor.otherModifiersHeld([.option, .command], watching: .rightOption))
    #expect(HoldMonitor.otherModifiersHeld([.option, .function], watching: .leftOption))
    #expect(!HoldMonitor.otherModifiersHeld([.option], watching: .leftOption))
}

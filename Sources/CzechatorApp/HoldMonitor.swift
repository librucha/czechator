import AppKit
import CzechatorCore
import Foundation
import os

/// What starts and ends a dictation: a confirmed hold of a modifier.
@MainActor
protocol DictationTrigger: AnyObject {
    /// Throws `DoubleTapMonitor.MonitorError.accessibilityDenied` when key
    /// presses cannot be seen.
    func start(
        onBegin: @escaping @MainActor () -> Void, onEnd: @escaping @MainActor () -> Void,
        onCancel: @escaping @MainActor () -> Void) throws
    func stop()
}

/// Watches one modifier and reports a deliberate hold of it.
///
/// The same passive `NSEvent` monitors as `DoubleTapMonitor`, for the same
/// reason: nothing may be swallowed. The decision is `HoldDetector`'s; this
/// class only feeds it events and runs the confirmation timer it asks for.
@MainActor
final class HoldMonitor: DictationTrigger {

    private static let log = Logger(subsystem: "cz.czechator.app", category: "dictation")

    private let modifier: ModifierKey
    private let holdMs: Int
    private let debug: Bool
    private var detector: HoldDetector
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var confirmation: DispatchWorkItem?
    /// Between `.began` and `.ended`/`.cancelled`: a dictation is running.
    private var holding = false
    private var onBegin: (@MainActor () -> Void)?
    private var onEnd: (@MainActor () -> Void)?
    private var onCancel: (@MainActor () -> Void)?

    init(modifier: ModifierKey, holdMs: Int, debug: Bool) {
        self.modifier = modifier
        self.holdMs = holdMs
        self.debug = debug || DoubleTapMonitor.debugFromEnvironment
        self.detector = HoldDetector(modifier: modifier, holdMs: holdMs)
    }

    func start(
        onBegin: @escaping @MainActor () -> Void, onEnd: @escaping @MainActor () -> Void,
        onCancel: @escaping @MainActor () -> Void
    ) throws {
        stop()
        guard AccessibilityPermission.isGranted else {
            throw DoubleTapMonitor.MonitorError.accessibilityDenied
        }
        detector = HoldDetector(modifier: modifier, holdMs: holdMs)
        holding = false
        self.onBegin = onBegin
        self.onEnd = onEnd
        self.onCancel = onCancel

        // Mouse buttons and the wheel too: a cmd-click, cmd-drag or cmd-scroll
        // held past `holdMs` is a shortcut, and must not open the microphone;
        // a click during dictation cancels it (`translate`).
        let mask: NSEvent.EventTypeMask = [
            .flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown,
            .scrollWheel,
        ]
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }
        // A global monitor sees nothing while this app is frontmost.
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
            return event
        }
    }

    func stop() {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        globalMonitor = nil
        localMonitor = nil
        confirmation?.cancel()
        confirmation = nil
        holding = false
        onBegin = nil
        onEnd = nil
        onCancel = nil
    }

    private func handle(_ event: NSEvent) {
        guard let translated = Self.translate(event, watching: modifier, holding: holding)
        else { return }
        let action = detector.accept(translated, at: event.timestamp)
        if debug, let action {
            Self.log.notice(
                "keyCode=\(event.keyCode, privacy: .public) → \(String(describing: action), privacy: .public)"
            )
        }
        switch action {
        case .armed(let confirmAt): scheduleConfirmation(at: confirmAt)
        case .began:
            holding = true
            onBegin?()
        case .ended:
            holding = false
            onEnd?()
        case .cancelled:
            holding = false
            onCancel?()
        case nil: break
        }
    }

    /// The double tap's translation, plus mouse input and modifiers held
    /// before the watched key.
    ///
    /// A click counts as another key whenever it comes: before confirmation it
    /// keeps a cmd-click from opening the microphone, after it it throws the
    /// dictation away (a cmd-click in the making). A scroll spoils the press
    /// before confirmation only; once dictation runs it is dropped, because
    /// scrolling a document while speaking must not throw the recording away.
    /// Keys and modifiers cancel either way.
    ///
    /// A watched press that arrives with another modifier already down (⇧
    /// held, then right ⌘) is the start of a shortcut, not a hold: it reads as
    /// another modifier, which the detector ignores while idle, so the press
    /// is never armed.
    ///
    /// Kept here rather than in `DoubleTapMonitor.translate`, whose monitors
    /// never see mouse events and whose behaviour must not change.
    nonisolated static func translate(
        _ event: NSEvent, watching modifier: ModifierKey, holding: Bool
    ) -> DoubleTapEvent? {
        switch event.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            return .otherKeyDown
        case .scrollWheel:
            return holding ? nil : .otherKeyDown
        default:
            let translated = DoubleTapMonitor.translate(event, watching: modifier)
            if translated == .modifierPressed(modifier),
                otherModifiersHeld(event.modifierFlags, watching: modifier)
            {
                return .otherModifierChanged
            }
            return translated
        }
    }

    /// Whether `flags` carry a modifier other than the watched key's own:
    /// ⇧, ⌃, fn, and ⌥ or ⌘ — whichever the watched key is not. Caps Lock is
    /// a state, not a held key, and does not count. The other key of the same
    /// pair (left ⌘ while watching right ⌘) shares the flag and cannot be told
    /// apart here.
    nonisolated static func otherModifiersHeld(
        _ flags: NSEvent.ModifierFlags, watching modifier: ModifierKey
    ) -> Bool {
        let others: NSEvent.ModifierFlags = [.shift, .control, .option, .command, .function]
        return !flags.intersection(.deviceIndependentFlagsMask)
            .intersection(others.subtracting(modifier.flag)).isEmpty
    }

    /// `NSEvent.timestamp` counts from boot like `systemUptime`, so the delay
    /// is the difference of the two.
    private func scheduleConfirmation(at confirmAt: TimeInterval) {
        confirmation?.cancel()
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.confirm(scheduledFor: confirmAt) }
        }
        confirmation = item
        let delay = max(0, confirmAt - ProcessInfo.processInfo.systemUptime)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func confirm(scheduledFor confirmAt: TimeInterval) {
        confirmation = nil
        // Never earlier than scheduled: rounding the delay to the timer's
        // resolution could otherwise land a hair before `confirmAt`, and the
        // detector would reject the hold as too short. Whether the press is
        // still clean is the detector's call either way.
        let now = max(ProcessInfo.processInfo.systemUptime, confirmAt)
        if detector.confirm(at: now) == .began {
            if debug { Self.log.notice("hold confirmed → began") }
            holding = true
            onBegin?()
        }
    }
}

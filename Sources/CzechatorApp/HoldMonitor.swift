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
        // held past `holdMs` is a shortcut, and must not open the microphone.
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

    /// The double tap's translation, plus mouse input. Before the hold is
    /// confirmed a click or scroll counts as another key, so a cmd-click or
    /// cmd-scroll never opens the microphone. Once dictation runs it is
    /// dropped: scrolling while speaking must not throw the recording away.
    /// Keys and modifiers cancel either way.
    ///
    /// Kept here rather than in `DoubleTapMonitor.translate`, whose monitors
    /// never see mouse events and whose behaviour must not change.
    nonisolated static func translate(
        _ event: NSEvent, watching modifier: ModifierKey, holding: Bool
    ) -> DoubleTapEvent? {
        switch event.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel:
            return holding ? nil : .otherKeyDown
        default:
            return DoubleTapMonitor.translate(event, watching: modifier)
        }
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

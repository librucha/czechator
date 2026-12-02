import AppKit
import CzechatorCore
import Foundation
import os

/// Watches modifier keys and fires on a deliberate double tap.
///
/// A passive `NSEvent` monitor, not a `CGEventTap`: the tap's one advantage is
/// swallowing events, and swallowing is exactly what must not happen here — a
/// single press has to reach whatever application the user is in. The tap also
/// gets disabled by the system on a slow handler, which would make the trigger
/// die quietly.
@MainActor
final class DoubleTapMonitor: Trigger {

    enum MonitorError: Error, Equatable {
        case accessibilityDenied
    }

    /// The environment variable is a convenience for running the binary from a
    /// terminal; `trigger.debug` in the config is what works when the app was
    /// launched from the Dock, which is the usual case.
    static var debugFromEnvironment: Bool {
        ProcessInfo.processInfo.environment["CZECHATOR_TRIGGER_DEBUG"] == "1"
    }

    private static let log = Logger(subsystem: "cz.czechator.app", category: "trigger")

    private let modifier: ModifierKey
    private let debug: Bool
    private var detector: DoubleTapDetector
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var action: (@MainActor () -> Void)?

    init(
        modifier: ModifierKey, intervalMs: Int, maxHoldMs: Int,
        debug: Bool = false
    ) {
        self.modifier = modifier
        self.debug = debug || Self.debugFromEnvironment
        self.detector = DoubleTapDetector(
            modifier: modifier, intervalMs: intervalMs, maxHoldMs: maxHoldMs)
    }

    func start(_ action: @escaping @MainActor () -> Void) throws {
        stop()
        guard AccessibilityPermission.isGranted else { throw MonitorError.accessibilityDenied }
        self.action = action

        let mask: NSEvent.EventTypeMask = [.flagsChanged, .keyDown]

        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }
        // A global monitor sees nothing while this app is frontmost, which
        // happens whenever the settings window is open.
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
        action = nil
    }

    func cancelPending() {
        detector.reset()
    }

    private func handle(_ event: NSEvent) {
        guard let translated = Self.translate(event, watching: modifier) else { return }
        if debug {
            // os_log rather than stderr: an app launched by Launch Services has
            // no terminal attached, and this is exactly the situation where the
            // key codes need checking. Read it with
            // `log stream --predicate 'subsystem == "cz.czechator.app"'`.
            // Notice, not info: `log stream` does not show info-level messages
            // without `--info`, so the documented command showed nothing.
            Self.log.notice(
                "keyCode=\(event.keyCode, privacy: .public) → \(String(describing: translated), privacy: .public)"
            )
        }
        if detector.accept(translated, at: event.timestamp) {
            action?()
        }
    }

    /// Turns an AppKit event into the vocabulary the detector understands.
    ///
    /// `nonisolated` because it reads nothing but its arguments — it inherited
    /// the class's main-actor isolation for no reason, which also made it
    /// untestable from a synchronous test.
    nonisolated static func translate(_ event: NSEvent, watching modifier: ModifierKey)
        -> DoubleTapEvent?
    {
        switch event.type {
        case .keyDown:
            return .otherKeyDown
        case .flagsChanged:
            guard let key = ModifierKey.from(keyCode: Int(event.keyCode)) else {
                return .otherModifierChanged
            }
            guard key == modifier else { return .otherModifierChanged }
            // flagsChanged carries no up/down flag; the modifier is down when
            // its own flag is still set in the event. With both keys of a pair
            // held the flag outlives the first release, so that release reads
            // as a press — which the detector discards as an impossible
            // sequence. Failing closed is the right side to err on.
            let isDown = event.modifierFlags.contains(modifier.flag)
            return isDown ? .modifierPressed(key) : .modifierReleased(key)
        default:
            return nil
        }
    }
}

extension ModifierKey {
    /// The flag that is set while this key is physically down.
    var flag: NSEvent.ModifierFlags {
        switch self {
        case .rightCommand, .leftCommand: return .command
        case .rightOption, .leftOption: return .option
        }
    }
}

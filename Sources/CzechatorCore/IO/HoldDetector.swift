import Foundation

public enum HoldAction: Sendable, Equatable {
    /// The watched modifier went down. The caller should call `confirm(at:)`
    /// at `confirmAt`.
    case armed(confirmAt: TimeInterval)
    /// The hold is confirmed: start dictating.
    case began
    /// The modifier was released after `.began`: finish dictating.
    case ended
    /// The hold turned out to be part of something else after `.began`
    /// (a shortcut, another modifier, or an impossible sequence): discard.
    case cancelled
}

/// Decides whether a modifier press is a deliberate hold, as opposed to a tap
/// or the first half of a shortcut.
///
/// Same shape as `DoubleTapDetector`, and for the same reason: pure logic with
/// no AppKit and no clock. The caller feeds events with their times and, after
/// `.armed`, calls `confirm(at:)` from a timer. Nothing here sleeps, so the
/// tests do not either.
///
/// The microphone opens only on `.began`. A tap or a shortcut must never reach
/// it, so anything that spoils the press before confirmation silences `.began`
/// for that press altogether.
public struct HoldDetector: Sendable {

    private enum State: Sendable {
        case idle
        /// The modifier is down and not yet confirmed; `since` is when it went down.
        case pressed(since: TimeInterval, spoiled: Bool)
        /// `.began` was emitted; the modifier is still down.
        case holding
    }

    private let modifier: ModifierKey
    private let hold: TimeInterval
    private var state: State = .idle

    /// `holdMs` is expected to be clamped already (`DictationConfig`); this
    /// only converts to seconds.
    public init(modifier: ModifierKey, holdMs: Int) {
        self.modifier = modifier
        self.hold = TimeInterval(holdMs) / 1000
    }

    public mutating func accept(_ event: DoubleTapEvent, at time: TimeInterval) -> HoldAction? {
        switch event {
        case .otherKeyDown, .otherModifierChanged:
            switch state {
            case .pressed(let since, _):
                state = .pressed(since: since, spoiled: true)
                return nil
            case .holding:
                // The modifier is still physically down; the release that
                // follows must not report `.ended`.
                state = .pressed(since: time, spoiled: true)
                return .cancelled
            case .idle:
                return nil
            }

        case .modifierPressed(let key):
            guard key == modifier else { return nil }
            switch state {
            case .idle:
                state = .pressed(since: time, spoiled: false)
                return .armed(confirmAt: time + hold)
            case .pressed:
                // A press with no release behind it: start over rather than guess.
                state = .idle
                return nil
            case .holding:
                state = .idle
                return .cancelled
            }

        case .modifierReleased(let key):
            guard key == modifier else { return nil }
            switch state {
            case .holding:
                state = .idle
                return .ended
            case .pressed, .idle:
                state = .idle
                return nil
            }
        }
    }

    /// Called by the timer at `confirmAt`. Returns `.began` only if the press
    /// is still clean and has lasted the full hold; equality counts, because
    /// the timer fires at exactly `confirmAt`.
    public mutating func confirm(at time: TimeInterval) -> HoldAction? {
        guard case .pressed(let since, let spoiled) = state, !spoiled, time >= since + hold
        else { return nil }
        state = .holding
        return .began
    }
}

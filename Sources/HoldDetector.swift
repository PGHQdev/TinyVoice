import Foundation

/// Turns raw key events into dictation actions.
/// Hold to talk, double-tap to lock hands-free, press again to finish, Esc to discard.
struct HoldDetector {
    enum Action { case none, start, finish, cancel, lock }

    static let tapLimit: TimeInterval = 0.3
    static let doubleTapGap: TimeInterval = 0.4

    private enum State { case idle, held(since: TimeInterval), locked }
    private var state = State.idle
    private var lastTap = -TimeInterval.infinity

    var isActive: Bool { if case .idle = state { false } else { true } }

    mutating func press(at t: TimeInterval) -> Action {
        switch state {
        case .idle:
            state = .held(since: t)
            return .start
        case .locked:
            state = .idle
            return .finish
        case .held:
            return .none
        }
    }

    mutating func release(at t: TimeInterval) -> Action {
        guard case .held(let since) = state else { return .none }
        if t - since >= Self.tapLimit {
            state = .idle
            return .finish
        }
        if since - lastTap <= Self.doubleTapGap {
            lastTap = -.infinity
            state = .locked
            return .lock
        }
        lastTap = t
        state = .idle
        return .cancel
    }

    /// Another key during a hold means the user types a shortcut, so the hold is not dictation.
    mutating func otherKey() -> Action {
        guard case .held = state else { return .none }
        state = .idle
        return .cancel
    }

    mutating func escape() -> Action {
        guard isActive else { return .none }
        state = .idle
        return .cancel
    }

    mutating func reset() { state = .idle }
}

import Foundation

/// The real wall clock.
public struct SystemClock: WallClock, Sendable {
    /// Makes the real clock.
    public init() {}

    /// Returns the current system time.
    public func now() -> Date {
        Date()
    }
}

/// A clock that tests can set and move.
///
/// A lock keeps the time safe across tasks. `Mutex` needs macOS 15, and the
/// package supports macOS 14, so the class uses NSLock and `@unchecked Sendable`.
public final class TestClock: WallClock, @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    /// Makes a test clock that starts at start.
    public init(_ start: Date) {
        current = start
    }

    /// Returns the time of the test clock.
    public func now() -> Date {
        lock.withLock { current }
    }

    /// Moves the test clock forward.
    public func advance(by seconds: TimeInterval) {
        lock.withLock { current = current.addingTimeInterval(seconds) }
    }

    /// Sets the test clock to a time.
    public func travel(to date: Date) {
        lock.withLock { current = date }
    }
}

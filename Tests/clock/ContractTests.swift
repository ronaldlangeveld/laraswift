// Contract tests for clock.

import Foundation
import Testing
@testable import LaraswiftClock

private let start = Date(timeIntervalSince1970: 1_800_000_000)

@Suite("clock.makeSystemClock")
struct MakeSystemClockContract {
    @Test("now() is never earlier than the time before the call")
    func nowIsNeverEarlierThanTheTimeBeforeTheCall() async throws {
        let before = Date()
        let clock = SystemClock()
        #expect(clock.now() >= before)
    }
}

@Suite("clock.systemNow")
struct SystemNowContract {
    @Test("two calls in sequence never go back in time on a stable system clock")
    func twoCallsInSequenceNeverGoBackInTimeOnAStableSystemClock() async throws {
        let clock = SystemClock()
        let first = clock.now()
        let second = clock.now()
        #expect(second >= first)
    }
}

@Suite("clock.makeTestClock")
struct MakeTestClockContract {
    @Test("now() returns start until the clock is changed")
    func nowReturnsStartUntilTheClockIsChanged() async throws {
        let clock = TestClock(start)
        #expect(clock.now() == start)
    }
}

@Suite("clock.testNow")
struct TestNowContract {
    @Test("returns the same time on each call until the clock is changed")
    func returnsTheSameTimeOnEachCallUntilTheClockIsChanged() async throws {
        let clock = TestClock(start)
        #expect(clock.now() == clock.now())
        clock.advance(by: 1)
        #expect(clock.now() == start.addingTimeInterval(1))
    }
}

@Suite("clock.advance")
struct AdvanceContract {
    @Test("moves now() forward by seconds")
    func movesNowForwardBySeconds() async throws {
        let clock = TestClock(start)
        clock.advance(by: 90)
        #expect(clock.now() == start.addingTimeInterval(90))
    }

    @Test("moves now() back when seconds is negative")
    func movesNowBackWhenSecondsIsNegative() async throws {
        let clock = TestClock(start)
        clock.advance(by: -30)
        #expect(clock.now() == start.addingTimeInterval(-30))
    }
}

@Suite("clock.travel")
struct TravelContract {
    @Test("now() returns date after the call")
    func nowReturnsDateAfterTheCall() async throws {
        let clock = TestClock(start)
        let target = Date(timeIntervalSince1970: 0)
        clock.travel(to: target)
        #expect(clock.now() == target)
    }
}

@Suite("clock invariants")
struct Invariants {
    @Test("TestClock is safe to read and change from many tasks at the same time.")
    func testclockIsSafeToReadAndChangeFromManyTasksAtTheSameTime() async throws {
        let clock = TestClock(start)
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<1_000 {
                group.addTask {
                    clock.advance(by: 1)
                    _ = clock.now()
                }
            }
        }
        #expect(clock.now() == start.addingTimeInterval(1_000))
    }
}

import Foundation

/// How a timed operation ended.
enum TimedOutcome<T: Sendable>: Sendable {
    case value(T)
    case failed(any Error)
    case timedOut
}

/// Resumes one continuation with the first outcome and cancels the other tasks.
private final class RaceGate<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<TimedOutcome<T>, Never>?
    private var tasks: [Task<Void, Never>] = []
    private var finished = false

    init(_ continuation: CheckedContinuation<TimedOutcome<T>, Never>) {
        self.continuation = continuation
    }

    func add(_ task: Task<Void, Never>) {
        lock.lock()
        let cancelNow = finished
        if !cancelNow { tasks.append(task) }
        lock.unlock()
        if cancelNow { task.cancel() }
    }

    func finish(_ outcome: TimedOutcome<T>) {
        lock.lock()
        guard !finished else {
            lock.unlock()
            return
        }
        finished = true
        let resume = continuation
        continuation = nil
        let running = tasks
        tasks = []
        lock.unlock()
        resume?.resume(returning: outcome)
        for task in running { task.cancel() }
    }
}

/// Runs the operation and gives up after the timeout. The operation runs in its own task, so a
/// driver that ignores cancellation cannot keep the caller waiting (a task group would wait for it).
func race<T: Sendable>(
    timeout seconds: Double,
    _ operation: @escaping @Sendable () async throws -> T
) async -> TimedOutcome<T> {
    await withCheckedContinuation { (continuation: CheckedContinuation<TimedOutcome<T>, Never>) in
        let gate = RaceGate<T>(continuation)
        gate.add(Task {
            do {
                gate.finish(.value(try await operation()))
            } catch {
                gate.finish(.failed(error))
            }
        })
        gate.add(Task {
            try? await Task.sleep(nanoseconds: UInt64(max(seconds, 0) * 1_000_000_000))
            gate.finish(.timedOut)
        })
    }
}

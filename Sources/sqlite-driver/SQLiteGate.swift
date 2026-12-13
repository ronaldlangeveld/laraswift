import Foundation
import SQLiteNIO

/// A FIFO gate: one holder at a time. All members take the lock, so the type is safe to share.
final class SQLiteGate: @unchecked Sendable {
    private struct Waiter {
        let id: UInt64
        let continuation: CheckedContinuation<Void, any Error>
    }

    private let lock = NSLock()
    private var busy = false
    private var waiters: [Waiter] = []
    private var nextID: UInt64 = 0

    /// Waits until no other body runs. Waiters get the gate in FIFO order.
    /// Throws CancellationError when the task is cancelled while it waits.
    func acquire() async throws {
        let id = lock.withLock { () -> UInt64 in
            nextID += 1
            return nextID
        }

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                // The cancel check and the queueing are one step, so a cancel cannot slip between them.
                let granted: Bool? = lock.withLock {
                    if Task.isCancelled { return nil }
                    if busy {
                        waiters.append(Waiter(id: id, continuation: continuation))
                        return false
                    }
                    busy = true
                    return true
                }
                switch granted {
                case nil: continuation.resume(throwing: CancellationError())
                case true?: continuation.resume()
                case false?: break
                }
            }
        } onCancel: {
            let waiter = lock.withLock { () -> Waiter? in
                guard let index = waiters.firstIndex(where: { $0.id == id }) else { return nil }
                return waiters.remove(at: index)
            }
            waiter?.continuation.resume(throwing: CancellationError())
        }
    }

    /// Gives the gate to the first waiter, or frees it.
    func release() {
        let next = lock.withLock { () -> Waiter? in
            if waiters.isEmpty {
                busy = false
                return nil
            }
            return waiters.removeFirst()
        }
        next?.continuation.resume()
    }

    /// The number of callers that wait for the gate.
    var waiterCount: Int {
        lock.withLock { waiters.count }
    }
}

/// The state of one driver: a FIFO gate (one body at a time) and the lazily opened connection.
/// All members take the lock, so the type is safe to share.
final class SQLiteState: @unchecked Sendable {
    private let gate = SQLiteGate()
    private let lock = NSLock()
    private var storedConnection: SQLiteConnection?
    private var closed = false

    /// Waits until no other body runs. Waiters get the gate in FIFO order.
    /// Throws CancellationError when the task is cancelled while it waits.
    func acquire() async throws {
        try await gate.acquire()
    }

    /// Gives the gate to the first waiter, or frees it.
    func release() {
        gate.release()
    }

    /// The number of callers that wait for the gate.
    var waiterCount: Int {
        gate.waiterCount
    }

    var connection: SQLiteConnection? {
        lock.lock()
        defer { lock.unlock() }
        return storedConnection
    }

    var isClosed: Bool {
        lock.lock()
        defer { lock.unlock() }
        return closed
    }

    func store(_ connection: SQLiteConnection) {
        lock.lock()
        storedConnection = connection
        lock.unlock()
    }

    /// Marks the driver as closed and returns the connection that must be closed (if any).
    func markClosed() -> SQLiteConnection? {
        lock.lock()
        defer { lock.unlock() }
        closed = true
        let connection = storedConnection
        storedConnection = nil
        return connection
    }
}

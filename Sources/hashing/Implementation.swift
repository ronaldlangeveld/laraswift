import HummingbirdBcrypt
import NIOPosix

/// Hashes passwords with bcrypt in the format of PHP password_hash.
public struct BcryptHasher: Sendable {
    /// The cost factor (log2 of the iterations) for new hashes.
    let rounds: Int

    /// Test hook. Called on the worker thread just before the bcrypt work starts.
    let onWork: (@Sendable () -> Void)?

    /// Makes a hasher with a cost factor.
    public init(rounds: Int) throws(InvalidRoundsError) {
        try self.init(rounds: rounds, onWork: nil)
    }

    init(rounds: Int, onWork: (@Sendable () -> Void)?) throws(InvalidRoundsError) {
        guard (4...31).contains(rounds) else { throw InvalidRoundsError() }
        self.rounds = rounds
        self.onWork = onWork
    }

    /// Hashes a password.
    public func make(_ password: String) async -> String {
        let cost = UInt8(rounds)
        let hash = await runOnThreadPool {
            Bcrypt.hash(password, cost: cost)
        }
        // HummingbirdBcrypt writes "$2b$". PHP password_hash writes "$2y$" for the same algorithm.
        return BcryptFormat.withPrefix("$2y$", hash)
    }

    /// Checks a password against a hash.
    public func check(_ password: String, against hash: String) async -> Bool {
        // Guard the format first, so that the C code never sees bad input.
        guard let parsed = BcryptFormat.parse(hash) else { return false }
        // HummingbirdBcrypt accepts only "$2a$" and "$2b$". "$2y$" is the same algorithm as "$2b$".
        let target = parsed.variant == "y" ? BcryptFormat.withPrefix("$2b$", hash) : hash
        return await runOnThreadPool {
            Bcrypt.verify(password, hash: target)
        }
    }

    /// Tells if a hash must be made again with the current settings.
    public func needsRehash(_ hash: String) -> Bool {
        guard let parsed = BcryptFormat.parse(hash) else { return true }
        return parsed.cost != rounds
    }

    /// Runs blocking bcrypt work on NIOThreadPool, never on the Swift cooperative pool.
    private func runOnThreadPool<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        let onWork = self.onWork
        let body: @Sendable () -> T = {
            onWork?()
            return work()
        }
        do {
            return try await NIOThreadPool.singleton.runIfActive(body)
        } catch {
            // The singleton pool does not shut down, so this path is not expected.
            // Do the work here instead of a crash.
            return body()
        }
    }
}

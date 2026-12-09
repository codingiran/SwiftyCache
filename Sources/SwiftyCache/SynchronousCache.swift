import Foundation

#if compiler(>=6.0) && canImport(Synchronization) && !os(WASI)
import Synchronization
#endif

/// A synchronous, thread-safe least-recently-used cache.
///
/// The cache serializes operations on its storage. It can be shared across
/// concurrency domains when the stored value type conforms to `Sendable`.
public final class SynchronousCache<Key: Hashable & Sendable, Value> {
    @usableFromInline
    let lock: any CacheLock

    @usableFromInline
    var storage: LRUStorage<Key, Value>

    private let memoryPressureSource: CacheMemoryPressureSource?
    private let clearsOnMemoryPressure: Bool

    /// Creates a cache with optional cost and count limits.
    /// On supported Apple platforms, memory pressure clears the cache by default.
    public convenience init(
        totalCostLimit: Int = .max,
        countLimit: Int = .max,
        clearsOnMemoryPressure: Bool = true
    ) {
        #if compiler(>=6.0) && canImport(Synchronization) && !os(WASI)
        if #available(macOS 15, iOS 18, macCatalyst 18, tvOS 18, watchOS 11, visionOS 2, *) {
            self.init(totalCostLimit: totalCostLimit, countLimit: countLimit,
                      clearsOnMemoryPressure: clearsOnMemoryPressure, lock: MutexCacheLock())
            return
        }
        #endif
        self.init(totalCostLimit: totalCostLimit, countLimit: countLimit,
                  clearsOnMemoryPressure: clearsOnMemoryPressure, lock: FoundationCacheLock())
    }

    init(totalCostLimit: Int, countLimit: Int, clearsOnMemoryPressure: Bool, lock: any CacheLock) {
        self.lock = lock
        self.storage = LRUStorage(totalCostLimit: totalCostLimit, countLimit: countLimit)
        self.clearsOnMemoryPressure = clearsOnMemoryPressure
        memoryPressureSource = clearsOnMemoryPressure ? CacheMemoryPressureSource.make() : nil
        if let memoryPressureSource {
            let handler = MemoryPressureHandler(cache: self)
            memoryPressureSource.start { handler.clearCache() }
        }
    }

    func handleMemoryPressure() {
        if clearsOnMemoryPressure {
            removeAll()
        }
    }
}

// Every access to the mutable storage goes through the instance's lock.
extension SynchronousCache: @unchecked Sendable where Value: Sendable {}

public extension SynchronousCache {
    /// The number of values currently stored in the cache.
    var count: Int { lock.withLock { storage.entries.count } }

    /// Whether the cache is empty.
    var isEmpty: Bool { lock.withLock { storage.entries.isEmpty } }

    /// The current total cost of values in the cache, clamped to the representable `Int` range.
    var totalCost: Int { lock.withLock { storage.totalCost } }

    /// The cost limit. Lowering it immediately evicts least-recently-used entries as needed.
    var totalCostLimit: Int {
        get { lock.withLock { storage.totalCostLimit } }
        set { updateLimit(\.totalCostLimit, to: newValue) }
    }

    /// The count limit. Lowering it immediately evicts least-recently-used entries as needed.
    var countLimit: Int {
        get { lock.withLock { storage.countLimit } }
        set { updateLimit(\.countLimit, to: newValue) }
    }

    /// A snapshot of the keys in unspecified order.
    var keys: some Collection<Key> { lock.withLock { storage.slotsByKey.keys } }

    /// A snapshot of the values in unspecified order.
    var values: some Collection<Value> { lock.withLock { storage.entries.map(\.value) } }

    /// A snapshot of the keys from least to most recently used.
    @inlinable
    var orderedKeys: [Key] { lock.withLock { storage.orderedEntries { $0.key } } }

    /// A snapshot of the values from least to most recently used.
    @inlinable
    var orderedValues: [Value] { lock.withLock { storage.orderedEntries { $0.value } } }

    /// Checks whether a key exists without changing its recency.
    @inlinable
    func hasValue(forKey key: Key) -> Bool {
        lock.withLock { storage.hasValue(forKey: key) }
    }

    /// Retrieves a value and marks it as most recently used.
    @inlinable
    func value(forKey key: Key) -> Value? {
        lock.withLock { storage.value(forKey: key) }
    }

    /// Inserts or updates a value. A `nil` value removes the key.
    @inlinable
    func setValue(_ value: Value?, forKey key: Key, cost: Int = 0) {
        guard let value else {
            removeValue(forKey: key)
            return
        }
        var discarded = LRUStorage<Key, Value>.Discarded()
        lock.withLock {
            storage.setValue(value, forKey: key, cost: cost, discarded: &discarded)
        }
        withExtendedLifetime((key, value, discarded)) {}
    }

    /// Removes a key and returns its previous value.
    @discardableResult
    @inlinable
    func removeValue(forKey key: Key) -> Value? {
        let entry = lock.withLock { storage.removeValue(forKey: key) }
        return entry?.value
    }

    /// Empties the cache and releases its storage.
    func removeAll() {
        let discarded = lock.withLock { storage.takeAll() }
        withExtendedLifetime(discarded) {}
    }
}

private extension SynchronousCache {
    func updateLimit(_ limit: WritableKeyPath<LRUStorage<Key, Value>, Int>, to value: Int) {
        var discarded = LRUStorage<Key, Value>.Discarded()
        lock.withLock {
            storage[keyPath: limit] = value
            storage.trimIfNeeded(discarded: &discarded)
            storage.compactIfNeeded()
        }
        withExtendedLifetime(discarded) {}
    }

    // Dispatch only uses this weak reference to clear the cache under its lock.
    // The handler never reads or transfers values from the cache.
    final class MemoryPressureHandler: @unchecked Sendable {
        private weak var cache: SynchronousCache?

        init(cache: SynchronousCache) {
            self.cache = cache
        }

        func clearCache() {
            cache?.handleMemoryPressure()
        }
    }
}

@usableFromInline
protocol CacheLock: AnyObject {
    func withLock<Result>(_ body: () -> Result) -> Result
}

final class FoundationCacheLock: CacheLock {
    private let lock = NSLock()

    func withLock<Result>(_ body: () -> Result) -> Result {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }
}

#if compiler(>=6.0) && canImport(Synchronization) && !os(WASI)
@available(macOS 15, iOS 18, macCatalyst 18, tvOS 18, watchOS 11, visionOS 2, *)
final class MutexCacheLock: CacheLock {
    // The lock protects external storage so local callers can cache non-Sendable references.
    private let lock = Mutex(())

    func withLock<Result>(_ body: () -> Result) -> Result {
        lock.withLock { _ in body() }
    }
}
#endif

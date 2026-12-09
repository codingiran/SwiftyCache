//
//  SwiftyCache.swift
//  SwiftyCache
//
//  Version 1.0.4
//
//  Created by CodingIran on 2025/4/10.
//

#if canImport(Darwin)
import Dispatch
#endif

// Enforce minimum Swift version for all platforms and build systems.
#if swift(<5.10)
    #error("SwiftyCache doesn't support Swift versions below 5.10")
#endif

public final actor SwiftyCache<Key: Hashable & Sendable, Value: Sendable>: Sendable {
    /// The name of the cache.
    public private(set) var name: String

    /// The current total cost of values in the cache
    public var totalCost: Int { storage.totalCost }

    /// The maximum total cost that the cache can hold before it starts evicting objects.
    public var totalCostLimit: Int { storage.totalCostLimit }

    /// The maximum number of objects the cache should hold.
    public var countLimit: Int { storage.countLimit }

    /// Whether to clear the cache when memory pressure is detected
    public private(set) var clearOnMemoryPressure: Bool

    @usableFromInline
    var storage: LRUStorage<Key, Value>

    /// The memory pressure source
    private let memoryPressureSource: CacheMemoryPressureSource?

    /// Initialize the cache with the specified `totalCostLimit` and `countLimit`
    /// - Parameters:
    ///   - name: A descriptive name for the cache.
    ///   - totalCostLimit: The maximum total cost that the cache can hold before it starts evicting objects.
    ///   - countLimit: The maximum number of objects the cache should hold.
    ///   - clearOnMemoryPressure: Whether to clear the cache when memory pressure is detected
    public init(name: String = "",
                totalCostLimit: Int = .max,
                countLimit: Int = .max,
                clearOnMemoryPressure: Bool = true)
    {
        self.name = name
        self.storage = LRUStorage(totalCostLimit: max(0, totalCostLimit), countLimit: max(0, countLimit))
        self.clearOnMemoryPressure = clearOnMemoryPressure
        memoryPressureSource = CacheMemoryPressureSource.make()
        memoryPressureSource?.start { [weak self] in
            Task { [weak self] in
                await self?.handleMemoryPressure()
            }
        }
    }

    func handleMemoryPressure() {
        if clearOnMemoryPressure {
            removeAllValues()
        }
    }
}

// MARK: - Public API

public extension SwiftyCache {
    /// The number of values currently stored in the cache
    var count: Int {
        storage.entries.count
    }

    /// Whether the cache is empty
    var isEmpty: Bool {
        storage.entries.isEmpty
    }

    /// Whether the cache is not empty
    var isNotEmpty: Bool {
        !isEmpty
    }

    /// Returns all keys in the cache from oldest to newest
    @inlinable
    var allKeys: [Key] {
        storage.orderedEntries { $0.key }
    }

    /// Returns all values in the cache from oldest to newest
    @inlinable
    var allValues: [Value] {
        storage.orderedEntries { $0.value }
    }

    /// Insert a value into the cache with optional `cost`
    /// - Parameters:
    ///   - value: The object to be stored in the cache.
    ///   - key: The key with which to associate the value.
    ///   - cost: The cost with which to associate the key-value pair.
    @inlinable
    func setValue(_ value: Value?, forKey key: Key, cost: Int = 0) {
        guard let value else {
            removeValue(forKey: key)
            return
        }
        let cost = max(0, cost)
        guard cost <= storage.totalCostLimit else {
            // An entry over the limit would be evicted after all the older entries.
            storage.takeAll()
            return
        }
        var discarded = LRUStorage<Key, Value>.Discarded()
        storage.setValue(value, forKey: key, cost: cost, discarded: &discarded, refreshingKey: true)
    }

    /// Removes the value of the specified key in the cache.
    /// - Parameter key: The key identifying the value to be removed.
    /// - Returns: The value that was removed, or nil if no value is associated with key.
    @discardableResult
    @inlinable
    func removeValue(forKey key: Key) -> Value? {
        storage.removeValue(forKey: key)?.value
    }

    /// Returns the value associated with a given key.
    /// - Parameter key: A key identifying the value.
    /// - Returns: The value associated with key, or nil if no value is associated with key.
    @inlinable
    func value(forKey key: Key) -> Value? {
        storage.value(forKey: key, refreshingKey: true)
    }

    /// Empties the cache.
    func removeAllValues() {
        storage.takeAll()
    }

    /// Updates the cache name.
    /// - Parameter name: A descriptive name for the cache.
    func setName(_ name: String) {
        self.name = name
    }

    /// Updates the total cost limit and trims existing values if needed.
    /// - Parameter limit: The new total cost limit. Negative values are normalized to zero.
    func setTotalCostLimit(_ limit: Int) {
        storage.totalCostLimit = max(0, limit)
        var discarded = LRUStorage<Key, Value>.Discarded()
        storage.trimIfNeeded(discarded: &discarded)
        storage.compactIfNeeded()
    }

    /// Updates the count limit and trims existing values if needed.
    /// - Parameter limit: The new count limit. Negative values are normalized to zero.
    func setCountLimit(_ limit: Int) {
        storage.countLimit = max(0, limit)
        var discarded = LRUStorage<Key, Value>.Discarded()
        storage.trimIfNeeded(discarded: &discarded)
        storage.compactIfNeeded()
    }

    /// Updates whether memory-pressure events should clear the cache.
    /// - Parameter clearOnMemoryPressure: Whether memory-pressure events should clear all values.
    func setClearOnMemoryPressure(_ clearOnMemoryPressure: Bool) {
        self.clearOnMemoryPressure = clearOnMemoryPressure
    }
}

// The source is configured once and then managed by Dispatch. Its handler is Sendable.
final class CacheMemoryPressureSource: @unchecked Sendable {
    #if canImport(Darwin)
    private let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical])

    deinit {
        source.cancel()
    }
    #endif

    private init() {}

    static func make() -> CacheMemoryPressureSource? {
        #if canImport(Darwin)
        CacheMemoryPressureSource()
        #else
        nil
        #endif
    }

    func start(_ handler: @escaping @Sendable () -> Void) {
        #if canImport(Darwin)
        source.setEventHandler(handler: handler)
        source.activate()
        #endif
    }
}

#if !os(WASI)
import Dispatch
#endif
@testable import SwiftyCache
import XCTest

final class SynchronousCacheTests: XCTestCase {
    func testSelectsAvailableLock() {
        let cache = SynchronousCache<String, Int>(clearsOnMemoryPressure: false)
        #if compiler(>=6.0) && canImport(Synchronization) && !os(WASI)
        if #available(macOS 15, iOS 18, macCatalyst 18, tvOS 18, watchOS 11, visionOS 2, *) {
            XCTAssertTrue(cache.lock is MutexCacheLock)
            return
        }
        #endif
        XCTAssertTrue(cache.lock is FoundationCacheLock)
    }

    func testLRUOrderAndPresenceCheck() {
        for cache in caches(Int.self, countLimit: 3) {
            cache.setValue(1, forKey: "a", cost: 1)
            cache.setValue(2, forKey: "b", cost: 2)
            cache.setValue(3, forKey: "c", cost: 3)
            XCTAssertTrue(cache.hasValue(forKey: "a"))
            XCTAssertFalse(cache.hasValue(forKey: "missing"))
            XCTAssertEqual(cache.orderedKeys, ["a", "b", "c"])

            XCTAssertEqual(cache.value(forKey: "a"), 1)
            cache.setValue(20, forKey: "b", cost: 5)
            cache.setValue(4, forKey: "d", cost: 4)
            XCTAssertEqual(cache.orderedKeys, ["a", "b", "d"])
            XCTAssertEqual(cache.orderedValues, [1, 20, 4])
            XCTAssertEqual(cache.totalCost, 10)
            XCTAssertNil(cache.removeValue(forKey: "c"))
            XCTAssertEqual(cache.removeValue(forKey: "b"), 20)
            cache.setValue(nil, forKey: "a")
            XCTAssertEqual(cache.orderedKeys, ["d"])
            XCTAssertEqual(cache.totalCost, 4)
        }
    }

    func testUnorderedCollectionsAreSnapshots() {
        for cache in caches(Int.self) {
            cache.setValue(1, forKey: "a")
            cache.setValue(2, forKey: "b")
            let keys = cache.keys
            let values = cache.values

            cache.removeAll()
            cache.setValue(3, forKey: "c", cost: 3)

            XCTAssertEqual(Set(keys), ["a", "b"])
            XCTAssertEqual(Set(values), [1, 2])
            XCTAssertEqual(cache.count, 1)
            XCTAssertEqual(cache.totalCost, 3)
        }
    }

    func testOptionalValuesDistinguishStoredNilFromRemoval() {
        for cache in caches(Int?.self) {
            cache.setValue(.some(nil), forKey: "nil", cost: 2)
            XCTAssertTrue(cache.hasValue(forKey: "nil"))
            XCTAssertEqual(cache.value(forKey: "nil"), .some(nil))

            cache.setValue(nil, forKey: "nil")
            XCTAssertFalse(cache.hasValue(forKey: "nil"))
            XCTAssertTrue(cache.isEmpty)
            XCTAssertEqual(cache.totalCost, 0)
        }
    }

    func testRetainsTheInsertedKeyWhenAnEqualKeyIsUsed() {
        for cache in caches(Int.self, keyType: ReferenceKey.self) {
            let original = ReferenceKey(id: 1)
            weak var lookupKey: ReferenceKey?
            cache.setValue(1, forKey: original)
            do {
                let probe = ReferenceKey(id: 1)
                lookupKey = probe
                XCTAssertEqual(cache.value(forKey: probe), 1)
                cache.setValue(2, forKey: probe)
                XCTAssertTrue(cache.orderedKeys.first === original)
                XCTAssertEqual(cache.value(forKey: original), 2)
            }
            XCTAssertNil(lookupKey)
        }
    }

    func testNonSendableReferenceCanBeStoredAndReturned() {
        for cache in caches(Session.self) {
            let session = Session()
            cache.setValue(session, forKey: "session")
            session.visits += 1

            XCTAssertTrue(cache.value(forKey: "session") === session)
            XCTAssertEqual(cache.orderedValues.first?.visits, 1)
            XCTAssertTrue(cache.removeValue(forKey: "session") === session)
            XCTAssertTrue(cache.isEmpty)
        }
    }

    func testMemoryPressureClearsOnlyOptedInCaches() {
        let enabled = SynchronousCache<String, Int>()
        let disabled = SynchronousCache<String, Int>(clearsOnMemoryPressure: false)
        enabled.setValue(1, forKey: "enabled", cost: 5)
        disabled.setValue(2, forKey: "disabled", cost: 7)

        enabled.handleMemoryPressure()
        disabled.handleMemoryPressure()

        XCTAssertTrue(enabled.isEmpty)
        XCTAssertEqual(enabled.totalCost, 0)
        XCTAssertEqual(disabled.orderedKeys, ["disabled"])
        XCTAssertEqual(disabled.totalCost, 7)
    }

    func testSignedCostsAndLimitsMatchLRUCache() {
        for cache in caches(Int.self) {
            cache.totalCostLimit = -1
            XCTAssertEqual(cache.totalCostLimit, -1)
            cache.setValue(1, forKey: "a", cost: -3)
            cache.setValue(2, forKey: "b", cost: 2)
            XCTAssertEqual(cache.orderedKeys, ["a", "b"])
            XCTAssertEqual(cache.totalCost, -1)

            cache.setValue(3, forKey: "c", cost: 1)
            XCTAssertTrue(cache.isEmpty)
            XCTAssertEqual(cache.totalCost, 0)

            cache.countLimit = -2
            cache.setValue(4, forKey: "d", cost: -2)
            XCTAssertEqual(cache.countLimit, -2)
            XCTAssertTrue(cache.isEmpty)
        }
    }

    func testCostAccountingHandlesOverflowAndUnderflow() {
        for cache in caches(Int.self) {
            cache.setValue(1, forKey: "a", cost: .max)
            cache.setValue(2, forKey: "b", cost: 1)
            XCTAssertEqual(cache.orderedKeys, ["b"])
            XCTAssertEqual(cache.totalCost, 1)

            cache.removeAll()
            cache.setValue(1, forKey: "a", cost: .min)
            cache.setValue(2, forKey: "b", cost: -5)
            XCTAssertEqual(cache.totalCost, .min)
            XCTAssertEqual(cache.removeValue(forKey: "a"), 1)
            XCTAssertEqual(cache.totalCost, -5)

            cache.setValue(3, forKey: "c", cost: .max)
            cache.setValue(4, forKey: "d", cost: 5)
            XCTAssertEqual(cache.removeValue(forKey: "b"), 2)
            XCTAssertEqual(cache.totalCost, .max)
            cache.setValue(5, forKey: "e")
            XCTAssertEqual(cache.orderedKeys, ["d", "e"])
            XCTAssertEqual(cache.totalCost, 5)
        }
    }

    func testLoweringLimitsReleasesExcessCapacity() {
        for cache in caches(Int.self) {
            for index in 0..<4_096 {
                cache.setValue(index, forKey: "\(index)", cost: 1)
            }
            let originalCapacity = cache.lock.withLock { cache.storage.entries.capacity }
            cache.totalCostLimit = 4

            XCTAssertEqual(cache.orderedKeys, ["4092", "4093", "4094", "4095"])
            XCTAssertEqual(cache.totalCost, 4)
            let reducedCapacity = cache.lock.withLock { cache.storage.entries.capacity }
            XCTAssertLessThan(reducedCapacity, originalCapacity / 4)

            cache.countLimit = 1
            XCTAssertEqual(cache.orderedValues, [4095])
            cache.countLimit = 0
            XCTAssertTrue(cache.isEmpty)
            XCTAssertEqual(cache.totalCost, 0)
        }
    }

    #if !os(WASI)
    func testEvictedValuesCanReenterAfterStorageIsUnlocked() {
        for cache in caches(DeinitProbe.self, countLimit: 1) {
            let completed = XCTestExpectation(description: "Reentrant deinitializers completed")
            DispatchQueue.global().async { [cache] in
                func probe(observing expectedKeys: [String]) -> DeinitProbe {
                    DeinitProbe { [weak cache = cache] in
                        XCTAssertEqual(cache?.orderedKeys, expectedKeys)
                    }
                }

                cache.setValue(probe(observing: ["a"]), forKey: "a")
                cache.setValue(probe(observing: ["b"]), forKey: "a")
                cache.setValue(probe(observing: []), forKey: "b", cost: 1)
                cache.totalCostLimit = 0
                cache.setValue(probe(observing: []), forKey: "c")
                cache.setValue(nil, forKey: "c")
                cache.setValue(probe(observing: []), forKey: "d")
                cache.removeAll()
                cache.setValue(probe(observing: []), forKey: "e")
                cache.countLimit = 0
                cache.setValue(probe(observing: []), forKey: "rejected")
                completed.fulfill()
            }
            XCTAssertEqual(XCTWaiter.wait(for: [completed], timeout: 5), .completed)
        }
    }

    func testConcurrentMixedAccessKeepsStorageConsistent() {
        for cache in caches(Int.self, totalCostLimit: 1_024, countLimit: 48) {
            requireSendable(cache)
            DispatchQueue.concurrentPerform(iterations: 16) { worker in
                for offset in 0..<2_000 {
                    let value = (worker * 31 + offset * 17) % 128
                    let key = String(value)
                    switch offset % 7 {
                    case 0, 1, 2:
                        cache.setValue(value, forKey: key, cost: value)
                    case 3:
                        _ = cache.value(forKey: key)
                    case 4:
                        _ = cache.removeValue(forKey: key)
                    case 5:
                        cache.countLimit = 16 + value % 32
                    default:
                        _ = cache.hasValue(forKey: key)
                    }
                }
            }

            let keys = cache.orderedKeys
            let values = cache.orderedValues
            XCTAssertEqual(keys, values.map(String.init))
            XCTAssertEqual(Set(keys).count, cache.count)
            XCTAssertEqual(cache.totalCost, values.reduce(0, +))
            XCTAssertLessThanOrEqual(cache.count, cache.countLimit)
            XCTAssertLessThanOrEqual(cache.totalCost, cache.totalCostLimit)
        }
    }
    #endif

    private func caches<Value>(
        _ valueType: Value.Type, totalCostLimit: Int = .max, countLimit: Int = .max
    ) -> [SynchronousCache<String, Value>] {
        caches(valueType, keyType: String.self, totalCostLimit: totalCostLimit, countLimit: countLimit)
    }

    private func caches<Key: Hashable & Sendable, Value>(
        _ valueType: Value.Type, keyType: Key.Type, totalCostLimit: Int = .max, countLimit: Int = .max
    ) -> [SynchronousCache<Key, Value>] {
        let automatic = SynchronousCache<Key, Value>(
            totalCostLimit: totalCostLimit, countLimit: countLimit, clearsOnMemoryPressure: false
        )
        guard !(automatic.lock is FoundationCacheLock) else { return [automatic] }
        let fallback = SynchronousCache<Key, Value>(
            totalCostLimit: totalCostLimit, countLimit: countLimit,
            clearsOnMemoryPressure: false, lock: FoundationCacheLock()
        )
        return [automatic, fallback]
    }

    private func requireSendable<Value: Sendable>(_ value: Value) {}
}

final class ReferenceKey: Hashable, Sendable {
    let id: Int

    init(id: Int) {
        self.id = id
    }

    static func == (lhs: ReferenceKey, rhs: ReferenceKey) -> Bool { lhs.id == rhs.id }

    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

private final class Session {
    var visits = 0
}

private final class DeinitProbe: Sendable {
    let onDeinit: @Sendable () -> Void

    init(_ onDeinit: @escaping @Sendable () -> Void) {
        self.onDeinit = onDeinit
    }

    deinit {
        onDeinit()
    }
}

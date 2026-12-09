@testable import SwiftyCache
import XCTest

#if canImport(Testing)
import Testing

@Suite("SwiftyCache")
struct SwiftyCacheTests {
    @Test("initializer stores name and normalizes limits")
    func initializerStoresNameAndNormalizesLimits() async {
        let cache = SwiftyCache<String, String>(
            name: "avatars",
            totalCostLimit: -10,
            countLimit: -5,
            clearOnMemoryPressure: false
        )

        #expect(await cache.name == "avatars")
        #expect(await cache.totalCostLimit == 0)
        #expect(await cache.countLimit == 0)
        #expect(await cache.clearOnMemoryPressure == false)
    }

    @Test("stores and returns values")
    func storesAndReturnsValues() async {
        let cache = SwiftyCache<String, String>()

        await cache.setValue("value1", forKey: "key1")

        #expect(await cache.value(forKey: "key1") == "value1")
    }

    @Test("setting nil removes the value and cost")
    func settingNilRemovesValueAndCost() async {
        let cache = SwiftyCache<String, String>()

        await cache.setValue("value1", forKey: "key1", cost: 25)
        await cache.setValue(nil, forKey: "key1")

        #expect(await cache.value(forKey: "key1") == nil)
        #expect(await cache.totalCost == 0)
        #expect(await cache.isEmpty)
    }

    @Test("removeValue returns removed value and updates state")
    func removeValueReturnsRemovedValueAndUpdatesState() async {
        let cache = SwiftyCache<String, String>()

        await cache.setValue("value1", forKey: "key1", cost: 30)
        let removed = await cache.removeValue(forKey: "key1")

        #expect(removed == "value1")
        #expect(await cache.value(forKey: "key1") == nil)
        #expect(await cache.totalCost == 0)
    }

    @Test("removeValue for missing key returns nil and keeps state")
    func removeValueForMissingKeyReturnsNilAndKeepsState() async {
        let cache = SwiftyCache<String, String>()

        let removed = await cache.removeValue(forKey: "missing")

        #expect(removed == nil)
        #expect(await cache.isEmpty)
        #expect(await cache.totalCost == 0)
    }

    @Test("setting nil for missing key keeps cache empty")
    func settingNilForMissingKeyKeepsCacheEmpty() async {
        let cache = SwiftyCache<String, String>()

        await cache.setValue(nil, forKey: "missing")

        #expect(await cache.isEmpty)
        #expect(await cache.totalCost == 0)
    }

    @Test("removeAllValues clears values and cost")
    func removeAllValuesClearsValuesAndCost() async {
        let cache = SwiftyCache<String, String>()

        await cache.setValue("value1", forKey: "key1", cost: 10)
        await cache.setValue("value2", forKey: "key2", cost: 20)
        await cache.removeAllValues()

        #expect(await cache.isEmpty)
        #expect(await cache.count == 0)
        #expect(await cache.totalCost == 0)
    }

    @Test("count and emptiness properties reflect contents")
    func countAndEmptinessReflectContents() async {
        let cache = SwiftyCache<String, String>()

        #expect(await cache.isEmpty)
        #expect(await cache.isNotEmpty == false)

        await cache.setValue("value1", forKey: "key1")

        #expect(await cache.count == 1)
        #expect(await cache.isEmpty == false)
        #expect(await cache.isNotEmpty)
    }

    @Test("allKeys and allValues preserve oldest to newest order")
    func allKeysAndValuesPreserveOrder() async {
        let cache = SwiftyCache<String, String>()

        await cache.setValue("value1", forKey: "key1")
        await cache.setValue("value2", forKey: "key2")

        #expect(await cache.allKeys == ["key1", "key2"])
        #expect(await cache.allValues == ["value1", "value2"])
    }

    @Test("count limit evicts oldest values")
    func countLimitEvictsOldestValues() async {
        let cache = SwiftyCache<String, String>(countLimit: 2)

        await cache.setValue("value1", forKey: "key1")
        await cache.setValue("value2", forKey: "key2")
        await cache.setValue("value3", forKey: "key3")

        #expect(await cache.allKeys == ["key2", "key3"])
        #expect(await cache.value(forKey: "key1") == nil)
    }

    @Test("total cost limit evicts oldest values until under limit")
    func totalCostLimitEvictsOldestValuesUntilUnderLimit() async {
        let cache = SwiftyCache<String, String>(totalCostLimit: 100)

        await cache.setValue("value1", forKey: "key1", cost: 60)
        await cache.setValue("value2", forKey: "key2", cost: 50)
        await cache.setValue("value3", forKey: "key3", cost: 20)

        #expect(await cache.allKeys == ["key2", "key3"])
        #expect(await cache.totalCost == 70)
    }

    @Test("value access moves key to most recently used position")
    func valueAccessMovesKeyToMostRecentlyUsedPosition() async {
        let cache = SwiftyCache<String, String>(countLimit: 2)

        await cache.setValue("value1", forKey: "key1")
        await cache.setValue("value2", forKey: "key2")
        _ = await cache.value(forKey: "key1")
        await cache.setValue("value3", forKey: "key3")

        #expect(await cache.allKeys == ["key1", "key3"])
        #expect(await cache.value(forKey: "key2") == nil)
    }

    @Test("updating an existing key replaces cost and refreshes recency")
    func updatingExistingKeyReplacesCostAndRefreshesRecency() async {
        let cache = SwiftyCache<String, String>(countLimit: 2)

        await cache.setValue("value1", forKey: "key1", cost: 40)
        await cache.setValue("value2", forKey: "key2", cost: 20)
        await cache.setValue("updated", forKey: "key1", cost: 15)
        await cache.setValue("value3", forKey: "key3")

        #expect(await cache.allKeys == ["key1", "key3"])
        #expect(await cache.value(forKey: "key1") == "updated")
        #expect(await cache.totalCost == 15)
    }

    @Test("zero count limit keeps cache empty")
    func zeroCountLimitKeepsCacheEmpty() async {
        let cache = SwiftyCache<String, String>(countLimit: 0)

        await cache.setValue("value1", forKey: "key1")

        #expect(await cache.isEmpty)
        #expect(await cache.totalCost == 0)
    }

    @Test("zero total cost limit evicts positive cost values")
    func zeroTotalCostLimitEvictsPositiveCostValues() async {
        let cache = SwiftyCache<String, String>(totalCostLimit: 0)

        await cache.setValue("value1", forKey: "key1", cost: 1)
        await cache.setValue("value2", forKey: "key2", cost: 0)

        #expect(await cache.allKeys == ["key2"])
        #expect(await cache.totalCost == 0)
    }

    @Test("negative count limit is normalized to zero capacity")
    func negativeCountLimitIsNormalizedToZeroCapacity() async {
        let cache = SwiftyCache<String, String>(countLimit: -1)

        await cache.setValue("value1", forKey: "key1")

        #expect(await cache.countLimit == 0)
        #expect(await cache.isEmpty)
    }

    @Test("negative total cost limit is normalized to zero")
    func negativeTotalCostLimitIsNormalizedToZero() async {
        let cache = SwiftyCache<String, String>(totalCostLimit: -1)

        await cache.setValue("value1", forKey: "key1", cost: 1)

        #expect(await cache.totalCostLimit == 0)
        #expect(await cache.isEmpty)
    }

    @Test("negative item cost is normalized to zero")
    func negativeItemCostIsNormalizedToZero() async {
        let cache = SwiftyCache<String, String>(totalCostLimit: 0)

        await cache.setValue("value1", forKey: "key1", cost: -10)

        #expect(await cache.value(forKey: "key1") == "value1")
        #expect(await cache.totalCost == 0)
    }

    @Test("setCountLimit trims existing values")
    func setCountLimitTrimsExistingValues() async {
        let cache = SwiftyCache<String, String>()

        await cache.setValue("value1", forKey: "key1")
        await cache.setValue("value2", forKey: "key2")
        await cache.setValue("value3", forKey: "key3")
        await cache.setCountLimit(2)

        #expect(await cache.countLimit == 2)
        #expect(await cache.allKeys == ["key2", "key3"])
    }

    @Test("setTotalCostLimit trims existing values")
    func setTotalCostLimitTrimsExistingValues() async {
        let cache = SwiftyCache<String, String>()

        await cache.setValue("value1", forKey: "key1", cost: 50)
        await cache.setValue("value2", forKey: "key2", cost: 40)
        await cache.setValue("value3", forKey: "key3", cost: 30)
        await cache.setTotalCostLimit(70)

        #expect(await cache.totalCostLimit == 70)
        #expect(await cache.allKeys == ["key2", "key3"])
        #expect(await cache.totalCost == 70)
    }

    @Test("runtime limits normalize negative values")
    func runtimeLimitsNormalizeNegativeValues() async {
        let cache = SwiftyCache<String, String>()

        await cache.setValue("value1", forKey: "key1")
        await cache.setCountLimit(-1)
        await cache.setTotalCostLimit(-1)

        #expect(await cache.countLimit == 0)
        #expect(await cache.totalCostLimit == 0)
        #expect(await cache.isEmpty)
    }

    @Test("setName updates cache name")
    func setNameUpdatesCacheName() async {
        let cache = SwiftyCache<String, String>()

        await cache.setName("avatars")

        #expect(await cache.name == "avatars")
    }

    @Test("setClearOnMemoryPressure can be toggled repeatedly")
    func setClearOnMemoryPressureCanBeToggledRepeatedly() async {
        let cache = SwiftyCache<String, String>(clearOnMemoryPressure: true)

        await cache.setClearOnMemoryPressure(true)
        await cache.setClearOnMemoryPressure(false)
        await cache.setClearOnMemoryPressure(false)
        await cache.setClearOnMemoryPressure(true)
        await cache.setClearOnMemoryPressure(true)

        #expect(await cache.clearOnMemoryPressure)
    }
}
#endif

final class SwiftyCacheStorageTests: XCTestCase {
    func testMemoryPressureRespectsCurrentSetting() async {
        let cache = SwiftyCache<String, Int>(clearOnMemoryPressure: false)
        await cache.setValue(1, forKey: "a", cost: 1)
        await cache.handleMemoryPressure()
        let retainedKeys = await cache.allKeys
        XCTAssertEqual(retainedKeys, ["a"])

        await cache.setClearOnMemoryPressure(true)
        await cache.handleMemoryPressure()
        let keys = await cache.allKeys
        let cost = await cache.totalCost
        XCTAssertTrue(keys.isEmpty)
        XCTAssertEqual(cost, 0)
    }

    func testRemovingEntriesKeepsOrderWhenSlotsMove() async {
        let cache = SwiftyCache<Int, String>(countLimit: 4, clearOnMemoryPressure: false)
        for key in 1...4 {
            await cache.setValue("value\(key)", forKey: key, cost: key)
        }
        _ = await cache.value(forKey: 1)

        let middle = await cache.removeValue(forKey: 3)
        let keysAfterMiddle = await cache.allKeys
        XCTAssertEqual(middle, "value3")
        XCTAssertEqual(keysAfterMiddle, [2, 4, 1])
        let oldest = await cache.removeValue(forKey: 2)
        let keysAfterOldest = await cache.allKeys
        XCTAssertEqual(oldest, "value2")
        XCTAssertEqual(keysAfterOldest, [4, 1])
        let newest = await cache.removeValue(forKey: 1)
        let keysAfterNewest = await cache.allKeys
        XCTAssertEqual(newest, "value1")
        XCTAssertEqual(keysAfterNewest, [4])

        await cache.setValue("value5", forKey: 5, cost: 5)
        await cache.setCountLimit(1)
        let keys = await cache.allKeys
        let values = await cache.allValues
        let totalCost = await cache.totalCost
        XCTAssertEqual(keys, [5])
        XCTAssertEqual(values, ["value5"])
        XCTAssertEqual(totalCost, 5)
    }

    func testEqualKeyUsesMostRecentlyAccessedRepresentation() async {
        struct CacheKey: Hashable, Sendable {
            let id: Int
            let label: String

            static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }

            func hash(into hasher: inout Hasher) { hasher.combine(id) }
        }

        let cache = SwiftyCache<CacheKey, Int>(clearOnMemoryPressure: false)
        await cache.setValue(1, forKey: CacheKey(id: 1, label: "stored"))
        let value = await cache.value(forKey: CacheKey(id: 1, label: "accessed"))
        let keys = await cache.allKeys

        XCTAssertEqual(value, 1)
        XCTAssertEqual(keys.map(\.label), ["accessed"])
    }

    func testEqualKeyReleasesReferencesFromPreviousRepresentation() async {
        struct WrappedKey: Hashable, Sendable {
            let reference: ReferenceKey
        }

        let cache = SwiftyCache<WrappedKey, Int>(clearOnMemoryPressure: false)
        weak var previousKey: ReferenceKey?
        do {
            let key = ReferenceKey(id: 1)
            previousKey = key
            await cache.setValue(1, forKey: WrappedKey(reference: key))
        }
        XCTAssertNotNil(previousKey)

        let lookupKey = ReferenceKey(id: 1)
        let value = await cache.value(forKey: WrappedKey(reference: lookupKey))
        let keys = await cache.allKeys
        XCTAssertEqual(value, 1)
        XCTAssertTrue(keys.first?.reference === lookupKey)
        XCTAssertNil(previousKey)
    }

    func testInsertionAndUpdateEvictMultipleEntriesInOrder() async {
        let cache = SwiftyCache<Int, Int>(totalCostLimit: 10, countLimit: 4, clearOnMemoryPressure: false)
        for key in 1...4 {
            await cache.setValue(key, forKey: key, cost: 2)
        }
        _ = await cache.value(forKey: 1)
        await cache.setValue(5, forKey: 5, cost: 6)

        let keysAfterInsertion = await cache.allKeys
        let costAfterInsertion = await cache.totalCost
        XCTAssertEqual(keysAfterInsertion, [4, 1, 5])
        XCTAssertEqual(costAfterInsertion, 10)

        await cache.setValue(40, forKey: 4, cost: 9)
        let keysAfterUpdate = await cache.allKeys
        let valuesAfterUpdate = await cache.allValues
        let costAfterUpdate = await cache.totalCost
        XCTAssertEqual(keysAfterUpdate, [4])
        XCTAssertEqual(valuesAfterUpdate, [40])
        XCTAssertEqual(costAfterUpdate, 9)
    }

    func testCostAccountingEvictsBeforeOverflow() async {
        let cache = SwiftyCache<Int, Int>(clearOnMemoryPressure: false)
        await cache.setValue(1, forKey: 1, cost: .max)
        await cache.setValue(2, forKey: 2, cost: 1)

        let keysAfterInsertion = await cache.allKeys
        let costAfterInsertion = await cache.totalCost
        XCTAssertEqual(keysAfterInsertion, [2])
        XCTAssertEqual(costAfterInsertion, 1)

        await cache.setValue(3, forKey: 3, cost: 1)
        await cache.setValue(20, forKey: 2, cost: .max)

        let keysAfterUpdate = await cache.allKeys
        let costAfterUpdate = await cache.totalCost
        XCTAssertEqual(keysAfterUpdate, [2])
        XCTAssertEqual(costAfterUpdate, .max)
    }

    func testOversizedEntryEvictsThroughTheEndOfTheCache() async {
        let cache = SwiftyCache<Int, Int>(totalCostLimit: 5, countLimit: 2, clearOnMemoryPressure: false)
        await cache.setValue(1, forKey: 1, cost: 0)
        await cache.setValue(2, forKey: 2, cost: 5)
        await cache.setValue(20, forKey: 2, cost: 6)

        let keysAfterEviction = await cache.allKeys
        let costAfterEviction = await cache.totalCost
        XCTAssertTrue(keysAfterEviction.isEmpty)
        XCTAssertEqual(costAfterEviction, 0)

        await cache.setValue(3, forKey: 3, cost: 5)
        let keysAfterRefill = await cache.allKeys
        XCTAssertEqual(keysAfterRefill, [3])
    }

    func testConcurrentReadsAndWritesKeepOrderAndCostConsistent() async {
        let cache = SwiftyCache<Int, Int>(countLimit: 64, clearOnMemoryPressure: false)
        await withTaskGroup(of: Void.self) { group in
            for worker in 0..<8 {
                group.addTask {
                    for offset in 0..<128 {
                        let key = worker * 128 + offset
                        await cache.setValue(key * 2, forKey: key, cost: key)
                        _ = await cache.value(forKey: key)
                        _ = await cache.removeValue(forKey: key - 1)
                    }
                }
            }
        }

        let keys = await cache.allKeys
        let values = await cache.allValues
        let count = await cache.count
        let totalCost = await cache.totalCost
        XCTAssertFalse(keys.isEmpty)
        XCTAssertLessThanOrEqual(count, 64)
        XCTAssertEqual(keys.count, count)
        XCTAssertEqual(Set(keys).count, count)
        XCTAssertEqual(values, keys.map { $0 * 2 })
        XCTAssertEqual(totalCost, keys.reduce(0, +))
    }
}

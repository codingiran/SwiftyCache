//
//  LRUStorage.swift
//  SwiftyCache
//

// Inlinable operations let clients specialize the hot path for their key and value types.
@usableFromInline
struct LRUStorage<Key: Hashable, Value> {
    @usableFromInline var totalCostLimit: Int
    @usableFromInline var countLimit: Int
    @usableFromInline var cost = Cost()
    @usableFromInline var slotsByKey: [Key: Int] = [:]
    @usableFromInline var entries: ContiguousArray<Entry> = []
    @usableFromInline var oldest = -1
    @usableFromInline var newest = -1

    @inlinable
    init(totalCostLimit: Int, countLimit: Int) {
        self.totalCostLimit = totalCostLimit
        self.countLimit = countLimit
    }

    @inlinable
    var totalCost: Int { cost.clamped }

    @inlinable
    func hasValue(forKey key: Key) -> Bool {
        slotsByKey[key] != nil
    }

    @inlinable
    mutating func value(forKey key: Key, refreshingKey: Bool = false) -> Value? {
        let slot: Int
        if refreshingKey, !_isPOD(Key.self) {
            // A nontrivial key may retain references. Replace the key in both collections.
            guard let existing = slotsByKey.removeValue(forKey: key) else { return nil }
            slotsByKey[key] = existing
            slot = existing
        } else {
            guard let existing = slotsByKey[key] else { return nil }
            slot = existing
        }
        promote(slot)
        if refreshingKey { entries[slot].key = key }
        return entries[slot].value
    }

    @inlinable
    mutating func setValue(
        _ value: Value, forKey key: Key, cost: Int, discarded: inout Discarded,
        refreshingKey: Bool = false
    ) {
        guard countLimit > 0 else { return }

        if let slot = slotsByKey[key] {
            let previous = entries[slot]
            discarded.append(previous)
            if refreshingKey {
                if !_isPOD(Key.self) {
                    slotsByKey.removeValue(forKey: key)
                    slotsByKey[key] = slot
                }
                entries[slot].key = key
            }
            entries[slot].value = value
            entries[slot].cost = cost
            promote(slot)
            self.cost = self.cost.subtracting(previous.cost).adding(cost)
            trimIfNeeded(discarded: &discarded)
        } else {
            insertNewEntry(key: key, value: value, cost: cost, discarded: &discarded)
        }
    }

    @inlinable
    mutating func removeValue(forKey key: Key) -> Entry? {
        guard let slot = slotsByKey.removeValue(forKey: key) else { return nil }
        return removeEntry(at: slot)
    }

    @discardableResult
    @inlinable
    mutating func takeAll() -> Self {
        let discarded = self
        self = Self(totalCostLimit: totalCostLimit, countLimit: countLimit)
        return discarded
    }

    // Synchronous callers keep removed entries alive until they have released their lock.
    @usableFromInline
    struct Discarded {
        @usableFromInline var first: Entry?
        @usableFromInline var rest: [Entry] = []

        @inlinable
        init() {}

        @inlinable
        mutating func append(_ entry: Entry) {
            if first == nil {
                first = entry
            } else {
                rest.append(entry)
            }
        }
    }

    // The exact sum is value plus wraps times 2^Int.bitWidth.
    @usableFromInline
    struct Cost {
        @usableFromInline var value: Int = 0
        @usableFromInline var wraps: Int = 0

        @inlinable
        init() {}

        @inlinable
        var clamped: Int {
            if wraps > 0 { return .max }
            if wraps < 0 { return .min }
            return value
        }

        @inlinable
        func exceeds(_ limit: Int) -> Bool {
            wraps > 0 || (wraps == 0 && value > limit)
        }

        @inlinable
        func adding(_ cost: Int) -> Self {
            var result = self
            let (value, overflow) = value.addingReportingOverflow(cost)
            result.value = value
            if overflow { result.wraps += cost > 0 ? 1 : -1 }
            return result
        }

        @inlinable
        func subtracting(_ cost: Int) -> Self {
            var result = self
            let (value, overflow) = value.subtractingReportingOverflow(cost)
            result.value = value
            if overflow { result.wraps += cost > 0 ? -1 : 1 }
            return result
        }
    }

    // Links are indices into entries. A link of -1 denotes an end of the list.
    @usableFromInline
    struct Entry {
        @usableFromInline var key: Key
        @usableFromInline var value: Value
        @usableFromInline var cost: Int
        @usableFromInline var previous: Int
        @usableFromInline var next = -1

        @inlinable
        init(key: Key, value: Value, cost: Int, previous: Int) {
            self.key = key
            self.value = value
            self.cost = cost
            self.previous = previous
        }
    }

    @inlinable
    func orderedEntries<Element>(_ element: (Entry) -> Element) -> [Element] {
        entries.withUnsafeBufferPointer { entries in
            var result: [Element] = []
            result.reserveCapacity(entries.count)
            var slot = oldest
            while slot >= 0 {
                let entry = entries[slot]
                result.append(element(entry))
                slot = entry.next
            }
            return result
        }
    }

    @inlinable
    mutating func promote(_ slot: Int) {
        let tail = newest
        guard slot != tail else { return }

        // Borrow the array once for the link updates. All indices refer to live entries.
        // Since slot differs from newest, it has a successor.
        let newOldest = entries.withUnsafeMutableBufferPointer { entries in
            let previous = entries[slot].previous
            let next = entries[slot].next
            if previous >= 0 {
                entries[previous].next = next
            }
            entries[next].previous = previous
            entries[tail].next = slot
            entries[slot].previous = tail
            entries[slot].next = -1
            return previous < 0 ? next : -1
        }
        if newOldest >= 0 {
            oldest = newOldest
        }
        newest = slot
    }

    @inlinable
    mutating func insertNewEntry(key: Key, value: Value, cost: Int, discarded: inout Discarded) {
        let costAfterInsertion = self.cost.adding(cost)
        if entries.count < countLimit, !costAfterInsertion.exceeds(totalCostLimit) {
            let slot = entries.count
            slotsByKey[key] = slot
            entries.append(Entry(key: key, value: value, cost: cost, previous: newest))
            if newest >= 0 {
                entries[newest].next = slot
            } else {
                oldest = slot
            }
            newest = slot
            self.cost = costAfterInsertion
            return
        }

        // Reuse the final evicted entry's slot to avoid moving another entry or allocating storage.
        while oldest >= 0 {
            let slot = oldest
            let previous = entries[slot]
            let resultingCost = self.cost.subtracting(previous.cost).adding(cost)
            if resultingCost.exceeds(totalCostLimit) {
                discarded.append(evictOldest())
                continue
            }

            discarded.append(previous)
            slotsByKey.removeValue(forKey: previous.key)
            slotsByKey[key] = slot
            entries[slot].key = key
            entries[slot].value = value
            entries[slot].cost = cost
            promote(slot)
            self.cost = resultingCost
            return
        }
    }

    // The caller removes the key from slotsByKey. Move the last entry into any gap.
    @inlinable
    mutating func removeEntry(at slot: Int) -> Entry {
        let removed = entries[slot]
        replaceLinks(to: removed, withPrevious: removed.previous, next: removed.next)
        let last = entries.removeLast()
        if slot < entries.count {
            entries[slot] = last
            slotsByKey[last.key] = slot
            replaceLinks(to: last, withPrevious: slot, next: slot)
        }
        cost = cost.subtracting(removed.cost)
        return removed
    }

    @inlinable
    mutating func replaceLinks(to entry: Entry, withPrevious previous: Int, next: Int) {
        if entry.previous >= 0 {
            entries[entry.previous].next = next
        } else {
            oldest = next
        }
        if entry.next >= 0 {
            entries[entry.next].previous = previous
        } else {
            newest = previous
        }
    }

    @inlinable
    mutating func evictOldest() -> Entry {
        let slot = oldest
        slotsByKey.removeValue(forKey: entries[slot].key)
        return removeEntry(at: slot)
    }

    @inlinable
    mutating func trimIfNeeded(discarded: inout Discarded) {
        while oldest >= 0, cost.exceeds(totalCostLimit) || entries.count > countLimit {
            discarded.append(evictOldest())
        }
    }

    @inlinable
    mutating func compactIfNeeded() {
        if entries.isEmpty {
            takeAll()
        } else if entries.count <= entries.capacity / 4 {
            // Preserve the slot numbers while returning excess capacity after a limit change.
            entries = ContiguousArray(entries.lazy.map { $0 })
            slotsByKey = Dictionary(uniqueKeysWithValues: slotsByKey.lazy.map { ($0.key, $0.value) })
        }
    }
}

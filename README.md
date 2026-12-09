# 💾 SwiftyCache

[![Swift Package Manager](https://img.shields.io/badge/SPM-Compatible-orange.svg?style=flat)](https://swift.org/package-manager/)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](./LICENSE)
[![Platform](https://img.shields.io/badge/platform-iOS%20%7C%20macOS%20%7C%20tvOS%20%7C%20watchOS-lightgrey.svg)](#)
[![Contact](https://img.shields.io/badge/contact-codingiran%40gmail.com-blue.svg)](mailto:codingiran@gmail.com)

**SwiftyCache** is a lightweight, elegant, and performant in-memory cache written purely in Swift.  
It supports Least-Recently-Used (LRU) eviction, with optional cost-based cleanup and memory warning handling for Apple platforms.

> Simple. Fast. Swifty.

---

## 🚀 Features

- ✅ LRU (Least-Recently-Used) eviction strategy
- ✅ Cost-based cleanup (`totalCostLimit`)
- ✅ Count-based cleanup (`countLimit`)
- ✅ Memory-pressure cleanup via `DispatchSourceMemoryPressure`
- ✅ Actor-isolated and synchronous thread-safe APIs
- ✅ No Objective-C / Foundation subclassing
- ✅ 100% Swift + SPM support
- ✅ Clean and minimal API

---

## 📦 Installation

### Swift Package Manager

```swift
dependencies: [
    .package(url: "https://github.com/codingiran/SwiftyCache.git", from: "1.0.0")
]
```

Then import where needed:

```swift
import SwiftyCache
```

### Requirements

SwiftyCache uses Swift 5.10 or newer and has no external package dependencies.

---

## 🧩 Usage

### Actor API

```swift
let cache = SwiftyCache<String, Data>(
    totalCostLimit: 10_000,  // Optional
    countLimit: 100          // Optional
)
```

### Store & retrieve values

```swift
func cacheAvatar(_ imageData: Data) async {
    await cache.setValue(imageData, forKey: "avatar", cost: imageData.count)

    let cachedData = await cache.value(forKey: "avatar")
}
```

### Eviction

- Least Recently Used items are automatically evicted when:
  - `countLimit` is exceeded
  - `totalCostLimit` is exceeded
  - Memory pressure ([DispatchSourceMemoryPressure](https://developer.apple.com/documentation/dispatch/dispatchsourcememorypressure)) is received

### Update runtime configuration

```swift
await cache.setCountLimit(50)
await cache.setTotalCostLimit(5_000)
await cache.setClearOnMemoryPressure(false)
await cache.setName("avatars")
```

### Remove items

```swift
await cache.removeValue(forKey: "avatar")
await cache.removeAllValues()
```

### Synchronous API

`SynchronousCache` offers the same initializer and operations as LRUCache 1.3.0 after changing the import and type name.

```swift
import SwiftyCache

let cache = SynchronousCache<String, Int>(countLimit: 100, clearsOnMemoryPressure: true)
cache.setValue(42, forKey: "answer", cost: 1)
let containsAnswer = cache.hasValue(forKey: "answer") // Keeps the current LRU order.
let answer = cache.value(forKey: "answer")
cache.countLimit = 50
cache.totalCostLimit = 100
let keys = cache.orderedKeys
cache.removeAll()
```

The synchronous API accepts signed costs and limits. It reports totals outside the `Int` range as `Int.min` or `Int.max` while keeping exact cost accounting internally. `keys` and `values` are snapshots in unspecified order, and `orderedKeys` and `orderedValues` follow LRU order. A synchronous cache can store a non-`Sendable` value for use in its current isolation domain. Sharing the cache across concurrency domains requires `Value: Sendable`.

With Swift 6, the synchronous cache uses `Synchronization.Mutex` where available, including iOS 18, macOS 15, Mac Catalyst 18, tvOS 18, watchOS 11, and visionOS 2 or later. Older Apple systems and the Swift 5.10 toolchain use `NSLock`. On supported Apple systems, the cache clears on memory pressure when `clearsOnMemoryPressure` is enabled.

---

## 🧪 LRU Example

```swift
func lruExample() async {
    let cache = SwiftyCache<String, Int>(countLimit: 3)

    await cache.setValue(1, forKey: "A")
    await cache.setValue(2, forKey: "B")
    await cache.setValue(3, forKey: "C")

    _ = await cache.value(forKey: "A") // A is now most recently used

    await cache.setValue(4, forKey: "D") // B is evicted (least recently used)

    print(await cache.allKeys) // ["C", "A", "D"]
}
```

---

## 🧱 Implementation Highlights

- Both APIs share the same LRU storage.
- Implements `NSCache`-like API for easy integration
- A dictionary maps keys to entries stored contiguously. Array indices link entries in LRU order.
- Lookups, updates, and single-entry evictions take expected amortized O(1) time. Evicting multiple entries takes time proportional to the number evicted.
- Integrates with `DispatchSourceMemoryPressure` for memory warnings on Apple platforms.

---

## 📁 Project Structure

```swift
SwiftyCache/
├── Sources/
│   └── SwiftyCache/
│       ├── LRUStorage.swift
│       ├── SwiftyCache.swift
│       ├── SynchronousCache.swift
│       └── Resources/
│           └── PrivacyInfo.xcprivacy
├── Tests/
│   └── SwiftyCacheTests/
│       ├── SwiftyCacheTests.swift
│       └── SynchronousCacheTests.swift
├── Package.swift
├── Package@swift-5.10.swift
└── README.md ← You are here
```

---

## 📄 License

This project is licensed under the MIT License.  
See [LICENSE](./LICENSE) for more information.

---

## 🤝 Contributing

Pull requests are welcome!  
If you'd like to add a feature, fix a bug, or improve documentation:

- Fork the repo
- Create your feature branch: `git checkout -b feature/your-feature`
- Commit your changes: `git commit -m "Add some feature"`
- Push to the branch: `git push origin feature/your-feature`
- Open a Pull Request

---

## 📬 Contact

Feel free to reach out:

**📧 Email**: [codingiran@gmail.com](mailto:codingiran@gmail.com)  
**📦 GitHub**: [github.com/codingiran/SwiftyCache](https://github.com/codingiran/SwiftyCache.git)

---

> Made with ❤️ by @codingiran

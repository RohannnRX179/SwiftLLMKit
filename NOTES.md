# Notes

Decisions, bugs and measurements, written as I build. Source material for blog
posts and interview stories.

## 2026-11-25: Package setup

- **Swift tools 6.0, Swift 6 language mode.** Strict concurrency is on by
  default in Swift 6 mode, so `Sendable` problems show up from day one.
- **Minimum platforms iOS 16 / macOS 13.** `URLSession.bytes(for:)` needs
  iOS 15; iOS 16 adds `Task.sleep(for:)` and `Duration`, which keep
  `RetryPolicy` clean. Low enough that most apps can adopt the package.
- **Swift Testing** (`@Test`, `#expect`) instead of XCTest.
- **SSE fixtures** live in `Tests/SwiftLLMKitTests/Fixtures` as a copied
  resource, loaded with `Bundle.module`.
- **Toolchain gotcha:** a `swiftly` install put Swift 5.0.3 ahead of Xcode's
  toolchain on `PATH`, so a bare `swift build` used the wrong compiler. Fix:
  `swiftly use xcode`, or run `xcrun swift ...`.

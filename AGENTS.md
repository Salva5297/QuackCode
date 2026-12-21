# QuackCode — agent notes

QuackCode is an iOS client for OpenCode, built with `QuackCode.xcodeproj`. The
pure logic is also a SwiftPM package (`QuackCodeCore`) so it can be tested on the
Mac without a simulator or a server.

## Commands

```sh
# Fast logic tests (no simulator, no server)
swift test

# Build the iOS app without signing
xcodebuild -project QuackCode.xcodeproj -scheme QuackCode \
  -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO build
```

CI runs both in `.github/workflows/ci.yml` on the `xcode-27` runner.

## Rules

- `QuackCodeCore` only compiles files listed in `coreSources` in `Package.swift`.
  A new pure-logic file must be added there; keep it free of SwiftUI/UIKit so it
  builds on macOS. That includes `Networking/DemoServer.swift`, the sample
  OpenCode server the app runs on the loopback interface for the built-in demo
  (tests in `DemoServerTests.swift`; its endpoints and the demo data must stay
  in step with `OpenCodeClient` and the app's screens).
- Views, `AppModel`, `ChatSessionModel`, `TerminalSession` and other UI-bound
  types are excluded from the package. Put state transitions and parsing rules in
  `Models/`, `Networking/` or `Support/` helpers and test them from
  `Tests/QuackCodeCoreTests`.
- Every visible string uses `L("es", "en")` in core/views helpers or
  `model.t("es", "en")` when an `AppModel` is in scope; keep both languages.
  Tests that assert copy set the language with `withLanguage(...)`. The demo's
  texts use `L(...)` too, so they follow the app's language.
- Notifications for the end of a turn go out only when the main agent has
  finished its final round: `TurnGate` holds that decision and must never let
  a subagent ending finish the turn (or send the notification) on its own.
- `SelfCheck.run()` in `QuackCode/Support/SelfCheck.swift` mirrors the pure
  checks shown in Settings; update it together with the tests.
- Do not commit credentials, server passwords, pairing codes or `.build/`
  artifacts. `QuackCode/Info.plist` keeps `NSAllowsLocalNetworking` and
  `NSAllowsArbitraryLoadsInWebContent`, not a global `NSAllowsArbitraryLoads`.

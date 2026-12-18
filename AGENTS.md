# QuackCode — agent notes

QuackCode is an iOS client for OpenCode, built with `Opencode.xcodeproj`. The
pure logic is also a SwiftPM package (`OpencodeCore`) so it can be tested on the
Mac without a simulator or a server.

## Commands

```sh
# Fast logic tests (no simulator, no server)
swift test

# Build the iOS app without signing
xcodebuild -project Opencode.xcodeproj -scheme Opencode \
  -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO build
```

CI runs both in `.github/workflows/ci.yml` on the `xcode-27` runner.

## Rules

- `OpencodeCore` only compiles files listed in `coreSources` in `Package.swift`.
  A new pure-logic file must be added there; keep it free of SwiftUI/UIKit so it
  builds on macOS.
- Views, `AppModel`, `ChatSessionModel`, `TerminalSession` and other UI-bound
  types are excluded from the package. Put state transitions and parsing rules in
  `Models/`, `Networking/` or `Support/` helpers and test them from
  `Tests/OpencodeCoreTests`.
- Every visible string uses `L("es", "en")` in core/views helpers or
  `model.t("es", "en")` when an `AppModel` is in scope; keep both languages.
  Tests that assert copy set the language with `withLanguage(...)`.
- `SelfCheck.run()` in `Opencode/Support/SelfCheck.swift` mirrors the pure
  checks shown in Settings; update it together with the tests.
- Do not commit credentials, server passwords, pairing codes or `.build/`
  artifacts. `Opencode/Info.plist` keeps `NSAllowsLocalNetworking` and
  `NSAllowsArbitraryLoadsInWebContent`, not a global `NSAllowsArbitraryLoads`.

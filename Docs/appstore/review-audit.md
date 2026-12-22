# App Store publication review audit · QuackCode 1.0 (1)

Date: 2026-12-22 · Base commit: `0efc473db5edf1287ccc9b16cd638d71a5fd0121` ·
Branch: `feat/multi-harness` · App: QuackCode 1.0 (1), bundle
`com.salva.QuackCode` · Platform: iPhone/iPad/iPhone Duo, iOS 18.0+.

This audit records the external App Store review skill run, the triage of every
finding, and what remains manual. Linux source tests and the static scanner do
not replace Xcode, a signed build, App Store Connect, or device review.

## External skill record

- Repository: `https://github.com/furkancingoz/app-store-review-skill`
- Commit: `c388ce818f4b3cac8fa9b1c7965db2e4b56ea571` (`main` at fetch time)
- Version: `v1.1.0` (MIT), fetched `2026-12-22`
- Local clone: `/home/opencode/tmp/app-store-review-skill` (outside the
  repository; full clone at the pinned commit, including `scripts/preflight.py`,
  `scripts/extra_checks.py`, `scripts/review_notes.py`,
  `scripts/guideline_watch.py`, `scripts/ocr.swift`, `references/field-tips.md`,
  `references/guideline-4.3.md`, `references/rejection-log.template.md`,
  `SKILL.md`, `CHANGELOG.md`; no skill files are committed)
- **Fetch result: OK** (`git clone` exit 0, `git checkout
  c388ce818f4b3cac8fa9b1c7965db2e4b56ea571` exit 0; full clone at the pinned
  commit; no skill files committed in the target repository)

## Scanner record

- **Scanner status: RAN**
- Command:
  `python3 /home/opencode/tmp/app-store-review-skill/scripts/preflight.py --project . --format json --fail-on never`
- Working directory: `/home/sparky-slave/Developer/GitHub/QuackCode`
- Options: no `--app-bundle`, no `--asc-app`, no `--shots` (unavailable on
  Linux); JSON output was captured from stdout, stderr was empty (0 bytes),
  stdout was 10606 bytes.
- **Exit code: 1** (recorded from the shell; see note below)
- JSON summary:

```json
{
  "version": "1.1.0",
  "summary": {
    "blocker": 0,
    "warning": 28,
    "manual": 4
  }
}
```

Exit-code note: the fetched `preflight.py` `emit()` maps `--fail-on never` to
threshold `99` and calls `sys.exit(1 if threshold else 0)`; because `99` is
truthy, the script exits `1` even with 0 blockers. The JSON output itself
reports 0 blockers, 28 warnings and 4 manual checks; no stderr error was
produced. This is a skill exit-code bug, not an app failure.

### Findings triage (all 32 findings)

Severity levels used: `BLOCKER`, `WARNING`, `MANUAL`. Test-only matches are
kept separate from shipped-app findings below.

| ID | Level / guideline | Locations / finding | Disposition and evidence |
| --- | --- | --- | --- |
| W1 | WARNING · 2.5.5 network | 13 test files (`Tests/QuackCodeCoreTests/`: LocalEndpointClientTests, LocalChatEngineTests, LocalEndpointDetectorTests, LocalChatRequestBuilderTests, LocalEndpointSecurityTests, NetworkTests, LocalEndpointStoreTests, TabTests, PairingTests, HandoffTargetDirectoryTests, LocalEndpointURLTests, DemoLocalFixturesTests, LocalRunLogTests): `http://127.0.0.1` or `http://0.0.0.0` | **Test-only false positive.** These are offline test fixtures, not shipped networking. Source test scans exclude `Tests/`; no app change. |
| W2 | WARNING · 2.5.5 network | 8 shipped files: `QuackCode/Store/AppModel.swift` (`http://0.0.0.0:3000` fallback example), `QuackCode/Models/ConnectionSettings.swift` (default example `http://127.0.0.1:4096`), `QuackCode/Views/PairServerSheet.swift` (placeholder/error example `http://0.0.0.0:4096`), `QuackCode/Views/SettingsView.swift` (placeholder), `QuackCode/Views/RootView.swift` (placeholder), `QuackCode/Support/SelfCheck.swift` (normalization/demo fixtures), `QuackCode/Browser/BrowserPane.swift` (placeholder), `QuackCode/Networking/DemoServer.swift` (loopback demo URL) | **False positive / intentional local behavior.** These are user-entered address placeholders, local-host examples, self-check fixtures and the loopback demo listener; the app also supports IPv6/Happy Eyeballs via `URLSession` and never hard-codes a remote backend. Do not change product behavior or help text for this warning. |
| W3 | WARNING · 2.5.19 / 2.3.1 / 2.5.2 remote config | 2 test files: `Tests/QuackCodeCoreTests/NetworkTests.swift` (matches `/api/experimental/...` route test) and `Tests/QuackCodeCoreTests/TabTests.swift` (matches `ab_?test` in the class name `TabTests`) | **Test-only false positive.** No remote config, feature flag or experiment; tests excluded from shipped-root scan. |
| W4 | WARNING · 2.5.19 / 2.3.1 / 2.5.2 remote config | 5 shipped files: `QuackCode/Models/PtyModels.swift`, `QuackCode/Terminal/TerminalSession.swift`, `QuackCode/Networking/DemoServer.swift`, `QuackCode/Networking/PtySocket.swift`, `QuackCode/Networking/OpenCodeClient.swift` | **False positive.** All matches are the real OpenCode v2 API paths `/api/experimental/session/{id}/terminal` and `/api/experimental/persistent-pty/...`, including `DemoServer`'s `case (_, "experimental"):` / `routeExperimental`. They are protocol routes, not feature flags or remote config; never rename the API paths. Shipped-root hygiene scan strips these known route tokens before checking. |
| W5 | WARNING · remote-config regex (existing tests) | No other warning locations: 13 + 8 network + 2 + 5 remote = 28 warnings; JSON summary verified. | Counts match; no un-triaged in-repo warning. |
| M1 | MANUAL · 2.4.1 iPad | The app supports iPad: test on iPad and upload iPad screenshots. | **Manual, unverified on Linux.** Listed in the manual/Xcode/ASC checklist below. |
| M2 | MANUAL · build | No `--app-bundle`: entitlement and framework checks were skipped. | **Manual, unverified on Linux.** No build/`.app` available; `ENT_USE` and the unused app-group entitlement are recorded below. |
| M3 | MANUAL · 2.3.3 iPhone Duo screenshots | From April 2027, submissions must include iPhone Duo screenshots. | **Manual, unverified on Linux.** Listed below (April 2027). |
| M4 | MANUAL · 2.x iOS 27 SDK | From April 2027, uploads must be built with iOS 27 SDK (Xcode 27) or later. | **Manual, unverified on Linux.** Listed below. |

### False positives and exceptions documented for source tests

- `/api/experimental/...` is a real OpenCode API route family (terminal and
  persistent PTY); the remote-config regex matches it. Never rename it.
- `TabTests` matches the skill's `ab_?test` regex only because of the class
  name; it is not an A/B experiment.
- The 13 test files' loopback URL fixtures and the 8 shipped local/loopback
  URL examples are intentional; no remote backend is configured.
- PairServerSheet's `Allow camera access in the iPhone's Settings…` notice is a
  post-denial explanation, not a pre-permission prompt/button; its
  `Add and connect` button is a non-permission action. The pre-permission
  source check scopes to requester files and quoted Button/alert/dialog
  permission-steering tokens, with these two documented non-steering
  exceptions (test-only false-positive checks stay separate).
- Brand-word terms in metadata (`OpenCode`, iPhone, iPad, iPhone Duo, iOS) are
  truthful product/compatibility names, not a competing-platform or misleading
  brand claim: **false positive**.

## QA fix verification (2026-12-22, S9-E1..S9-E4)

- **S9-E1 contact email:** `Docs/appstore/notas-de-revision.md` EN and ES
  contact lines now carry the same actual email address as `PRIVACY.md`
  (extracted programmatically from `PRIVACY.md`, not a placeholder).
  `AppStoreReadinessSourceTests.testAppReviewNotesEnglishSpanishAndCurrentFeatures`
  reads the email from `PRIVACY.md`, rejects a redacted token, and asserts both
  review-note languages contain that same address so they stay in sync.
  Red evidence before the doc fix: those two email-sync assertions failed
  (the old notes had the placeholder); green evidence after the fix: 0
  failures. The QA-fix test run also failed on the old wording for the parallel
  session and browser/demo-label assertions before the wording below was
  corrected.
- **S9-E2 demo parallel session:** EN/ES now say the sample parallel session
  includes a subagent step and that live subagent child sessions need a real
  OpenCode server; it no longer claims the demo seeds a child session.
- **S9-E3 browser/demo labels:** EN/ES step 5 says the new-browser address field
  starts empty with a placeholder, empty **Open** uses `settings.baseURL`,
  **Use the demo page** fills the demo page in the demo; visible labels now use
  **Exit the demo** / **Salir de la demo** and **Chat with a local model** /
  **Chat con un modelo local**.
- **S9-E4 test hardening:** `AppStoreReadinessSourceTests` now associates local
  network usage with real source/API checks (`NWPathMonitor`, `NWListener`,
  `URLSession.shared.data(for:)`/`bytes(for:)`), asserts exact usage-key set
  equality, checks base Info.plist usage content and equality with the Spanish
  localization, includes case-sensitive subscription/purchase tokens in the
  forbidden SDK list, scans `.xcstrings` when present, and replaces force
  unwraps with `XCTFail`-safe guards.
- Scanner re-run after the test/doc fixes: exact recorded command, exit 1 (same
  skill exit-code bug), stdout 10606 bytes, JSON summary **0 blockers, 28
  warnings, 4 manual**, no new test-file findings. Linux lane after fixes:
  exit 0, **567 tests, 0 failures**; parse **110 files, 0 failures**.

## Skill limitations and unrun tools

Not run or unavailable in this Linux environment (and not claimed as run):

- `scripts/review_notes.py` — interactive review-notes generator; review notes
  were authored and source-checked manually in `Docs/appstore/notas-de-revision.md`.
- `scripts/guideline_watch.py` — live Apple guidelines were not fetched; the
  fetched skill references are dated guidance, not live law.
- `scripts/ocr.swift` and `--shots` — Apple Vision OCR needs macOS; screenshot
  OCR was not run.
- `references/rejection-log.template.md` — template only; no rejection history
  is recorded in this repo.
- `--app-bundle`, `--asc-app`, `asc`, `codesign`, `otool`, Xcode — no built
  `.app`/`.ipa`, no signed-in App Store Connect CLI, and no Xcode on Linux.

Skill gaps found: **no encryption export-compliance check**; preflight **does
not inspect privacy-manifest contents**; and **no IPv4-literal check** beyond
its `http://` URL regex (README mentions IPv4 literals; the 21 network warnings
are that URL regex, not general IPv4/IPv6-only validation).

## Export compliance

`ITSAppUsesNonExemptEncryption` is **absent** from `QuackCode/Info.plist` (no
unsupported or guessed declaration is set). The app links `swift-nio-ssh` and
`swift-nio`, uses `CryptoKit` (DemoServer WebSocket accept key), `Keychain` for
passwords/API keys and `TLS` for HTTPS connections. The owner/legal team must
confirm whether the export-compliance answer is exempt or non-exempt before
submitting the App Store Connect questionnaire; do not set
`ITSAppUsesNonExemptEncryption` without that confirmation.

## Manual / Xcode / App Store Connect checklist (not verified on Linux)

- **Build and bundle:** build with Xcode 27.1 / iOS 27 SDK; inspect launch
  screen, frameworks and bundle contents; run preflight `--app-bundle` with
  `codesign`/`otool` checks; verify `ENT_USE` and the unused
  `group.com.salva.QuackCode.shared` app-group entitlement declared in both
  `QuackCode/QuackCode.entitlements` and
  `QuackCodeWidgets/QuackCodeWidgets.entitlements` (no source uses
  `UserDefaults(suiteName:)` or a shared container; keep entitlements unchanged
  unless the owner/Xcode signing setup confirms removal is safe).
- **Devices/screenshots:** test on iPad and upload iPad screenshots; upload
  iPhone Duo screenshots required from April 2027.
- **App Store Connect:** metadata fields (name/subtitle/promo/keywords/
  description/What's New), logged-out privacy/support URLs (`https://github.com/Salva5297/QuackCode`
  and `https://github.com/Salva5297/QuackCode/blob/main/PRIVACY.md`), App
  Privacy answers (no data/no tracking), age rating including
  `datingAndRelationships`, `sharedLocation`, `socialMedia`,
  `messagingAndChat`, `userGeneratedContent` and `advertising`, unrestricted
  web access for the built-in browser, **demo account = false** (no login),
  review notes pasted, build attached.
- **Export compliance:** owner/legal answer per section above.
- **Images and live rules:** screenshot OCR (`--shots`, `ocr.swift`) and
  `--asc-app` with `asc`; live Apple guidelines / `guideline_watch.py`.
- **Manual QA:** VoiceOver, tap-target and UI audit; device background/foreground
  behavior and `BGAppRefresh` timing (iOS does not guarantee continuous
  background connectivity).

## Verification evidence

- Skill fetch and preflight output recorded above (branch `Scanner status: RAN`;
  `Fetch result: OK`; exit 1 explained; 0 blockers, 28 warnings, 4 manual).
- Linux source tests: `AppStoreReadinessSourceTests` adds 9 tests covering
  plist/project identity, usage strings/localization, icon/widget/entitlements,
  privacy manifest/required-reason APIs/PRIVACY, forbidden SDKs/accounts,
  release hygiene/permission steering/dev files, metadata limits/features,
  EN/ES review notes, and this audit/README/evaluation evidence.
- Linux lane verified (2026-12-22, configured runner from repo root): exit 0,
  **567 tests** with 0 failures (558 prior + 9 new); `ChangedSwiftParseTests`
  passes; manual `swiftc -frontend -parse` over **110** changed/new Swift files
  (109 prior + the new test file) exits 0 with 0 failures. The preflight was
  run again after adding the test file and still reported the same summary
  (`blocker: 0`, `warning: 28`, `manual: 4`) with no new test-file findings.
  The 110 parsed count holds because no existing Swift file was modified; any
  minimal compliance fix touching existing Swift would update the parsed count
  and this evidence.
- Manual/Xcode/ASC items above are listed as unverified; Linux cannot run
  them. `Docs/multi-harness-evaluation.md` records the complete Sprint 9
  verification; no S10 work is planned.

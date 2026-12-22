# QuackCode multi-harness evaluation

Run: `20261222-quackcode-multi-harness-1`. This document records the research
inputs, scope decisions and verification evidence sprint by sprint.

## Research matrix

Sources checked 2026-12-22: Orca (`orca.dev`, `www.onorca.dev/docs/*`), Ownlight
(`ownlight.ai`, `/local-ai`, `/simple-mode`, `/bench`, `/benchmarks`), Ollama
OpenAI compatibility and API docs, llama.cpp server README, and LM Studio REST
representative fixtures and snippets.

| Feature | Source | Decision | Rationale | Sprint |
| --- | --- | --- | --- | --- |
| Connect multiple local runtimes (Ollama, LM Studio, llama.cpp, llama-swap, vLLM, generic OpenAI-compatible) | Ownlight Local | In scope | HTTP is reachable from iPhone; one tolerant OpenAI-compatible chat protocol covers the field | S2 |
| Catalogue with context, quantization, parameter size, disk size, family, capabilities, loaded state | Ownlight Local / Models | In scope | Native probes expose metadata; OpenAI `/v1/models` alone only gives ids | S2 |
| Load / unload a model | Ownlight Local | Partial (Ollama only) | Ollama documents `keep_alive` through `/api/generate`; LM Studio load API was not verified | S2 |
| Download models | Ownlight Local | Out | Large storage/downloads and registry API are unsafe/unbounded for this run | — |
| Local chat streaming | Ownlight Local | In scope | OpenAI-compatible SSE, reuse `SSEParser` | S3 |
| tok/s, first token, prompt/output tokens, context used, elapsed | Ownlight Local readout | In scope | Usage from `stream_options.include_usage`, llama.cpp `timings`, client timings | S3 |
| Peak tok/s bar, GPU power, memory sensors, SSH machine fleet | Ownlight Local | Out | Not exposed by standard APIs; machine-specific sensors | — |
| Activity / usage ledger | Ownlight Local | Partial (Activity) | Local run ledger and totals; no cloud-equivalent cost | S3 |
| Encrypted local chats with Keychain key | Ownlight Local | Partial | Conversations in app sandbox `UserDefaults` like the rest of QuackCode; endpoint API keys stay in Keychain | S3 |
| Simple mode, canvas, Vibe, archive, memory | Ownlight | Out | Desktop visualisations; QuackCode already has a transcript model | — |
| Multiple CLI agents (Claude Code, Codex, Gemini CLI) in one workspace | Orca, Ownlight | Out | No local shell on iOS; CLI agents expose no public network protocol | — |
| Remote Orca Server, Ownlight server, bots, Slack/GitHub connectors | Orca | Out | Private pairing/token protocol, no public wire spec | — |
| Needs-you overview across conversations | Orca mobile, Ownlight | In scope | Status data already exists for OpenCode chats; local turns add generating/failed/unread | S4 |
| Handoff "Send to…" between conversations/harnesses | Orca mobile, Ownlight | In scope | Client-side structured envelope and delivery to OpenCode or local conversations | S5 |
| Relay final answer on finish | Orca orchestration | Partial (one hop) | Rule per conversation, optional prompt, loop guard; no task graph/decision gates | S6 |
| Return inserts newline in composer | User requirement | In scope | Pure policy plus composer source change; only the send arrow sends | S1 |

Research gaps and honesty notes:

- `ownlight.ai/memory` returned 404; no Memory behaviour was verified or used.
- LM Studio official REST pages rendered as a JavaScript shell in fetch. Its
  fields are represented by tolerant fixtures (v1/v0); no live LM Studio is
  assumed. Tests assert against the representative fixtures in the spec.
- llama.cpp `timings` field names are accepted optionally and tolerated when
  absent; `/v1/models` `meta` and `/props` are parsed tolerantly.
- Ollama's OpenAI-compatible endpoint provides `usage` but not `timings`;
  client-side estimates are planned only as displayed timings, never as token
  counts (missing usage shows `—`).
- Orca docs describe features and CLI orchestration, not a remote mobile wire
  protocol. No reverse engineering was attempted.
- No live Ollama, LM Studio or llama.cpp server is available in this
  environment; tests use embedded fixtures and injected transports.

## Verification

### Linux lane (Sprint 1)

- Toolchain: Swiftly `1.2.0` from
  `https://download.swift.org/swiftly/linux/swiftly-aarch64.tar.gz`; installed
  user-locally with `swiftly init --no-modify-profile --quiet-shell-followup --assume-yes --skip-install`
  then `swiftly install latest --use --no-verify --assume-yes` with
  `TMPDIR=/home/opencode/.local/swift/tmp` (the workspace tmpfs is too small for
  the download). Swift `6.4.4 (swift-6.4.4-RELEASE)`, target
  `aarch64-unknown-linux-gnu`.
- The Debian 12 image lacks `libxml2.so.2` (required by `swift-test`). Extracted
  `libxml2_2.9.14+dfsg-1.3~deb12u6_arm64.deb` and
  `libicu72_72.1-3+deb12u1_arm64.deb` into
  `/home/opencode/.local/swift/sysroot/usr/lib/aarch64-linux-gnu`; the test
  command passes `LD_LIBRARY_PATH` for that directory. No system packages were
  installed; no sudo was used.
- Non-interactive `run_tests` command is configured in the untracked
  `.opencode/test-runner.json` (excluded locally via `.git/info/exclude`); it
  runs `/usr/bin/env PATH=... LD_LIBRARY_PATH=... swift test`. The manifest was
  validated through `test_runner_mcp.py` with `TEST_RUNNER_ROOT` set to the
  repository: `run_tests` returned `isError: false`, `exit=0`.
- Recorded environment (2026-12-22):

  ```text
  $ command -v swift
  /home/opencode/.local/share/swiftly/bin/swift
  $ command -v swiftc
  /home/opencode/.local/share/swiftly/bin/swiftc
  $ echo "$PATH"
  /home/opencode/.local/share/swiftly/bin:/usr/local/bin:/usr/bin:/bin
  $ swift --version
  Swift version 6.4.4 (swift-6.4.4-RELEASE)
  Target: aarch64-unknown-linux-gnu
  ```

- Test run through the manifest command (non-interactive argv, no shell):
  `Executed 330 tests, with 0 failures (0 unexpected) in 1.939 (1.939) seconds`,
  exit 0. `ComposerSourceTests` (7 tests), `ChangedSwiftParseTests` (2 tests),
  `ComposerKeyPolicyTests` (2), `ComposerTextEditingTests` (2) all passed;
  `TerminalKeyTableTests`, `TerminalKeyboardStateTests`, `EventStreamTests`
  and `PtyControl` tests ran in the Linux lane.
- Manual parse check: the 23 changed/new Swift files from
  `git diff --name-only 9d6d2f3` plus untracked files were each passed to
  `swiftc -frontend -parse`; exit 0. `ChangedSwiftParseTests` makes that same
  check reproducible inside `swift test`.
- Sprint 1 diff includes `README.md`, `ChatPane.swift`, `HelpSheet.swift`,
  `SelfCheck.swift`, `SelfCheckTests.swift`, `Package.swift`,
  `ComposerKeyPolicy.swift`, new tests, this document, `EventStream.swift`,
  `PtySocket.swift`, `OpenCodeClient.swift`, `PairingHandshake.swift`,
  `ErrorText.swift`, `FilesTreeModel.swift`, and the guarded/import-fixed test
  files. `.opencode/` is local-only and not in the commit.

### Linux compatibility decisions

- `QuackCode/Networking/EventStream.swift` keeps `ServerEvent`, `EventRouter`,
  `SSEMessage` and `SSEParser` always compiled; only the `@MainActor final class
  EventStream` network implementation is wrapped in `#if canImport(Darwin)`.
  `EventStreamTests.swift` stays in the Linux lane and runs unchanged.
- `QuackCode/Networking/PtySocket.swift` has the conditional
  `FoundationNetworking` import and its network class is compiled on Linux;
  `PtyControl` and `TerminalTests.swift` stay in the Linux lane.
- `Package.swift` adds Linux-only exclusions under `#if os(Linux)`:
  `Files/TextLayout.swift`, `Networking/DemoServer.swift`,
  `Networking/TailscaleStatus.swift`, `Support/SelfCheck.swift`,
  `Views/LayoutMode.swift`; test exclusions: `DemoServerTests.swift`,
  `LayoutModeTests.swift`. Existing shared UI/SwiftUI excludes are unchanged.
- Additional compile-time Linux guard discovered while building:
  `QuackCode/Files/FilesTreeModel.swift` uses Combine (`ObservableObject`,
  `@Published`); only its `FilesTreeModel` class is guarded with
  `#if canImport(Combine)` (and `FileTreeRow` remains compiled). Its tests are
  guarded with the same condition; no whole-file Package.swift exclusion was
  needed.
- Existing test files kept in the Linux lane with targeted guards or imports:
  `NetworkTests.swift` (`TailscaleStatusTests` guarded `#if canImport(Darwin)`;
  conditional `FoundationNetworking`), `PairingTests.swift` (demo-flag test
  guarded `#if canImport(Network)`; conditional `FoundationNetworking`),
  `FilesTests.swift` (`TextLayoutTests` guarded `#if canImport(CoreGraphics)`,
  `FilesTreeModelTests` guarded `#if canImport(Combine)`),
  `SelfCheckTests.swift` (`SelfCheckTests` class guarded `#if canImport(Darwin)`;
  `LocalizationTests` runs on Linux), `TerminalLaunchTests.swift` (whole file
  `#if canImport(Darwin)`), and `ErrorTextTests.swift` (conditional
  `FoundationNetworking`). `EventStreamTests.swift` and `TerminalTests.swift`
  run whole on Linux. Language-sensitive existing tests
  (`ChatTests.testPermissionDefaultsAndFallbacks`,
  `SubagentTests.testWaitingForSubagentsPhase`) now set `.spanish` explicitly
  so they do not depend on the host locale.

### Sprint 2 — local model endpoints (F2)

Sources and design decisions remain the research matrix above (Orca, Ownlight,
Ollama OpenAI compatibility/native probes, llama.cpp, LM Studio representative
fixtures, OpenAI-compatible fallback). No live local runtime is assumed.

New Linux pure tests (all in `Tests/QuackCodeCoreTests`):

- `LocalEndpointURLTests`: normalize/validate/displayHost/resolve, real userinfo
  URLs returning `.userInfoInURL`, `.invalidURL` fallback, `/v1`/`/api`
  de-duplication.
- `LocalEndpointStoreTests`: `opencode.local.endpoints.v1`, round trip,
  upsert-by-normalized-URL keeping id, remove, missing optional fields, no
  `apiKey` key in encoded JSON, `keychainAccount == "local-<uuid>"`.
- `LocalModelCatalogTests`: Ollama tags/ps/show (context, capabilities in
  declaration order, parameter count, expiry), LM Studio v1/v0 + embedding
  fixture, llama.cpp meta/null-meta/vision/props override, generic listing,
  garbage JSON, `applyOllamaShow` merge.
- `LocalEndpointDetectorTests`: forced/auto `probePlan` order, Ollama
  tags+ps-from-transcript, LM Studio v1/v0, llama.cpp + props override, minimal
  v1 generic vs llama.cpp via props, mixed fallback (HTML tags + generic v1;
  non-data v1 + v0 data), malformed-then-valid, empty transcript/all transport
  failure → `.unreachable`, 401/403/503-loading precedence, all non-200 → first
  plan status, HTML all routes → `.notLocalModelServer`, malformed identifying
  route → `.malformed`.
- `LocalFormatTests`: EN/ES bytes and rate/seconds separators, fixed decimals,
  dot-only `parameterCount`, `"Q4_K_M · 7.6B · 32k"` and partial summaries.
- `LocalEndpointClientTests` over `StubLocalTransport` (conditional
  `FoundationNetworking` import): paths/stop rules, `Accept` on every request,
  Bearer auth only with non-empty key and never in URL, `Content-Type` on POSTs,
  5 s timeout on probes and POSTs, structural JSON body checks for `/api/show`
  and `/api/generate`, `models()` forced routes, details/load nil/false,
  401/403/503-loading/HTML/transport/cancellation mapping, auto minimal
  llama.cpp `/props` fetch, auto HTML-tags fallback.
- `LocalEndpointSecurityTests`: http+key warning, https/no-key false, exact
  bilingual `errorDescription` for every `LocalEndpointError` case.

Source checks (`LocalModelsSourceTests`, marker/brace slices fail if a marker is
missing): Settings `Modelos locales` section, row tap opening the sheet,
`OCSecondaryButtonStyle`, status colours, no `Actividad local` in S2;
`LocalServersSheet` identifiers `localServers.sheet/address/apiKey/check/add`,
direct `SecureField`, title/close/`presentationBackground`, `ProgressView`,
saved-row summary/chip/expiry, Ollama-only guard, forget alert, bilingual copy,
warning, disabled-until-valid-check logic and `onChange` invalidation, 44 pt/
VoiceOver, no hard-coded colours/shadows/hex, no demo badge; `AppModel` local
published properties/init; `AppModel+Local` check/add/remove/refresh/load
markers (`outcome.kind`, upsert-returned `saved.keychainAccount` for
save/delete, store save, catalogue/error keys, `localAPIKey(for:)`,
`refreshLocalEndpoint` using `.models()`); `LocalEndpoint` struct has no
`apiKey`; no `print(`/`NSLog(`/`os_log(`/`debugPrint(` in new non-source-test
files; SelfCheck three blocks call `LocalEndpointURL`/`LocalModelCatalog`/
`LocalEndpointDetector` and `SelfCheckTests.testLocalModelChecksArePresentAndPasses`
asserts `passed == true` for all three in both languages; Package.swift has the
six pure files in shared `coreSources` and the two app-only files in shared
exclude outside `#if os(Linux)`; README Local models/checks; this document.

Linux exclusions/guards for Sprint 2: none added. All six new pure files compile
on Linux with conditional `FoundationNetworking` in `LocalEndpointClient.swift`;
`AppModel+Local.swift` and `LocalServersSheet.swift` are in the shared Package
exclude list and never compiled on Linux. `SelfCheckTests` remains Apple-only
and is source-checked; `ChangedSwiftParseTests` dynamically parses every
changed/new Swift file against base `9d6d2f3`.

Parsed files for Sprint 2 (via `swiftc -frontend -parse` and
`ChangedSwiftParseTests`, 42 files changed/new against base `9d6d2f3` after the
QA fix):
`Package.swift`, `QuackCode/Chat/ChatPane.swift`,
`QuackCode/Files/FilesTreeModel.swift`, `QuackCode/Models/LocalEndpointDetector.swift`,
`QuackCode/Models/LocalEndpointModels.swift`, `QuackCode/Models/LocalEndpointStore.swift`,
`QuackCode/Models/LocalModelCatalog.swift`, `QuackCode/Networking/EventStream.swift`,
`QuackCode/Networking/LocalEndpointClient.swift`, `QuackCode/Networking/OpenCodeClient.swift`,
`QuackCode/Networking/PairingHandshake.swift`, `QuackCode/Networking/PtySocket.swift`,
`QuackCode/Store/AppModel+Local.swift`, `QuackCode/Store/AppModel.swift`,
`QuackCode/Support/ComposerKeyPolicy.swift`, `QuackCode/Support/ErrorText.swift`,
`QuackCode/Support/JSONValue.swift`, `QuackCode/Support/LocalFormat.swift`,
`QuackCode/Support/SelfCheck.swift`, `QuackCode/Views/HelpSheet.swift`,
`QuackCode/Views/LocalServersSheet.swift`, `QuackCode/Views/SettingsView.swift`,
`Tests/QuackCodeCoreTests/ChangedSwiftParseTests.swift`,
`Tests/QuackCodeCoreTests/ChatTests.swift`,
`Tests/QuackCodeCoreTests/ComposerKeyPolicyTests.swift`,
`Tests/QuackCodeCoreTests/ComposerSourceTests.swift`,
`Tests/QuackCodeCoreTests/ComposerTextEditingTests.swift`,
`Tests/QuackCodeCoreTests/ErrorTextTests.swift`, `Tests/QuackCodeCoreTests/FilesTests.swift`,
`Tests/QuackCodeCoreTests/LocalEndpointClientTests.swift`,
`Tests/QuackCodeCoreTests/LocalEndpointDetectorTests.swift`,
`Tests/QuackCodeCoreTests/LocalEndpointSecurityTests.swift`,
`Tests/QuackCodeCoreTests/LocalEndpointStoreTests.swift`,
`Tests/QuackCodeCoreTests/LocalEndpointURLTests.swift`,
`Tests/QuackCodeCoreTests/LocalFormatTests.swift`,
`Tests/QuackCodeCoreTests/LocalModelCatalogTests.swift`,
`Tests/QuackCodeCoreTests/LocalModelsSourceTests.swift`,
`Tests/QuackCodeCoreTests/NetworkTests.swift`, `Tests/QuackCodeCoreTests/PairingTests.swift`,
`Tests/QuackCodeCoreTests/SelfCheckTests.swift`, `Tests/QuackCodeCoreTests/SubagentTests.swift`,
`Tests/QuackCodeCoreTests/TerminalLaunchTests.swift`.

Sprint 2 verification results (2026-12-22):

- Toolchain: Swift 6.4.4 (`swift-6.4.4-RELEASE`), target
  `aarch64-unknown-linux-gnu`, run through the untracked non-interactive
  `.opencode/test-runner.json` (`swift test`). `command -v swift` /
  `command -v swiftc`: `/home/opencode/.local/share/swiftly/bin/swift` and
  `swiftc`; PATH includes `/home/opencode/.local/share/swiftly/bin`; runtime
  `libxml2`/`libicu72` from the user-local sysroot via `LD_LIBRARY_PATH`.
- `swift test`: **exit 0, 401 tests, 0 failures** (old 330 + 71 new Linux tests).
  New suites all passed: `LocalEndpointURLTests` 5, `LocalEndpointStoreTests` 6,
  `LocalModelCatalogTests` 17, `LocalEndpointDetectorTests` 14,
  `LocalFormatTests` 6, `LocalEndpointClientTests` 14,
  `LocalEndpointSecurityTests` 2, `LocalModelsSourceTests` 7.
- `ChangedSwiftParseTests` (both tests) and manual `swiftc -frontend -parse` on
  the 42 files above: exit 0.
- Source checks: all seven `LocalModelsSourceTests` passed, including
  Settings row-tap/`Actividad local` absence, sheet identifiers/SecureField/
  copy/visual rules, AppModel store/Keychain/catalogue/error markers,
  SelfCheck blocks + both-language `passed == true` assertions, Package.swift
  6/2 registration, README and this document.
- Linux exclusions/guards: unchanged from Sprint 1; no new exclusions.
  `LocalEndpointClient.swift` uses conditional `FoundationNetworking`; app-only
  `AppModel+Local.swift` / `LocalServersSheet.swift` are in shared exclude and
  not Linux-compiled.

### Sprint 2 — QA fix verification (S2-E1..S2-E8)

- **S2-E1 (MAJOR):** auto `/v1/models` now parses with
  `LocalModelCatalog.parseLlamaCppModels` (tolerant for generic id-only
  payloads), keeps the `llamaLooking`/props kind decision, and applies the
  `/props` `n_ctx` override after parsing. Probe semantics are unchanged.
  **Red → green:** added `LocalEndpointDetectorTests.testAutoLlamaCppPreservesMetadataAndArchitecture`
  first and ran `swift test --filter LocalEndpointDetectorTests.testAutoLlamaCppPreservesMetadataAndArchitecture`
  against old HEAD `cc22b0b`; it **failed** with `parameterSize nil` vs `"8.0B"`,
  `sizeBytes nil` vs `4683075271`, `contextLength nil` vs `32768` and vision
  `[]` vs `[.vision]`. After the detector fix the same test and the full suite
  pass. It asserts metadata without `/props` and `[.vision]` with image modality.
- **S2-E2:** `Cargado`/`Loaded` chip and Settings model/status rows use 10 pt
  type (no new 9 pt labels); source checks assert no `mono(9` in the new local
  row/sheet code.
- **S2-E3:** xmark close, saved-row and form `Comprobar`/`Check`, `Añadir`,
  load/unload, trash and Settings add button use `OCTheme.tapTarget`; source
  checks assert tapTarget around the specific controls and count.
- **S2-E4:** status dot is `accessibilityHidden(true)` and the combined
  VoiceOver label includes endpoint state (catalogue/error/unknown) and model
  count in Settings and the sheet; model rows announce loaded/not-loaded state.
- **S2-E5:** `LocalModelCatalog.int64` uses `Int64(exactly:)`; `JSONValue.intValue`
  range-checks before `Int(value)`. Added out-of-range fixture tests (size/context
  1e30) asserting tolerant nil instead of traps.
- **S2-E6:** saved endpoint panel shows the error line in addition to a stale
  catalogue when both exist; source check rejects the old `else if` form.
- **S2-E7:** dropped the redundant `kind` parameter from
  `addLocalEndpoint(name:baseURL:apiKey:outcome:)`; sheet caller and source
  checks updated; candidate still saves `outcome.kind`.
- **S2-E8:** added `parseLlamaCppModels` garbage → nil assertions, client
  forced `.lmStudio` unusable-v1 → v0 fallback, and explicit
  forced `.openAICompatible` no-`/props` test with full llama-shaped models.
- Final fix run: `swift test` exit 0, **401 tests, 0 failures**; manual parse of
  42 changed/new Swift files exit 0; `ChangedSwiftParseTests` passes.

### Sprint 3 — local chat with streaming, readout, model info, activity and demo parity (F3)

Research assumptions remain those in the matrix above; local chat uses the
OpenAI-compatible streaming protocol already validated for S2 probes, with
llama.cpp `timings` and usage preferred over any estimate. The S2 note that
Sprint 2 hid `Actividad local` and the demo badge is superseded: Sprint 3 shows
both in Settings and `LocalServersSheet`.

New Linux pure tests:

- `LocalChatStreamDecoderTests`: byte-by-byte feed incl. multi-byte UTF-8 splits,
  CRLF/LF, comments, event lines; multiple events/chunk; reasoning fields; llama
  timings; `[DONE]`; error objects/strings; non-stream completion; empty stream;
  null `finish_reason` emits no finish; realistic chunk order.
- `LocalChatRequestBuilderTests`: trimmed pending dedupe/append once, failure/
  empty exclusion, newest 40 cap, no-pending conversation, URL join with/without
  `/v1`, POST/headers/body/newlines, invalid URL, API key never in URL/body,
  Authorization only non-empty.
- `LocalMetricsTrackerTests`: first token latency/elapsed, usage-only, server
  timings fill/override, client formulas `58/(3.4−0.41)` and prompt/first token,
  nil without usage/timings, failed finish, cancel.
- `LocalReadoutTests` (`withLanguage`): pinned used 1204 tokens (`1.2k / 32k` EN,
  `1,2k / 32k` ES), full EN/ES rate/first/prompt/output/elapsed, missing metrics,
  live elapsed, context without limit, loaded sample values, `contextDetail`.
- `LocalChatEngineTests`: begin rejections, success text/reasoning/metrics,
  emptyResponse (`failed == true`, outcome failed, assistant row), pending stream
  error, fail/cancel partial & no-partial recovery, usage-only completed row,
  unread/markRead, requestMessages dedupe/cap/no-pending, recovery/retry, title/
  setModel, seed/live metrics with `finish→timings/usage→done` not finalizing,
  `LocalTurnEnd` fields/turnKey/outcomes incl. stopped-without-partial after an
  earlier assistant turn, preflight catalogue rules, all error mappings, copy.
- `LocalConversationStoreTests`, `LocalRunLogTests`, `DemoLocalFixturesTests`
  (fixtures, SSE chunks, sample metrics, install port change, cleanup preserving
  real data), `TabTests` extensions (`.localChat` round trip/helpers/workspace).
- `LocalEndpointClientTests` additions: `streamFailure(status:body:)` statuses,
  loading, malformed/bad payload, ChatFailure 404 mapping/cancel path.

Source checks in `LocalChatSourceTests` (Linux) and updated
`LocalModelsSourceTests`: pane composer/key-bar/identifiers/copy/tap targets,
session state machine (preflight, draft clear, single terminal token, retry,
stop/cancel), model info/activity sheets, AppModel/AppModel+Local wiring
(catalogue unknown preflight, non-blocking refresh, demo hooks/cleanup order,
Keychain only `local-<uuid>`, missing-conversation tab removal, run/turnEnd),
RootView/TabStrip settings/menus/callbacks, Settings/LocalServersSheet S3
controls and demo badge, HelpSheet topic, ChatPane Markdown visibility only,
Package.swift 10 pure / 4 app-only, DemoServer route order/fixtures/400/404,
Linux/Apple transport branches, no-print/no-secret checks. S2 obsolete absence
assertions (`Actividad local`, demo badge, old tapTarget slices) were replaced
in `LocalModelsSourceTests`.

Parsed files for Sprint 3: 71 changed/new Swift files against base `9d6d2f3`
(the 44 Sprint 3 files below plus 27 files from S1/S2 already in the branch
diff) were parsed by `ChangedSwiftParseTests` and manual
`swiftc -frontend -parse`. Sprint 3 new files (23): `QuackCode/Models/LocalChatModels.swift`,
`QuackCode/Support/LocalChatStreamDecoder.swift`, `LocalMetricsTracker.swift`,
`LocalReadout.swift`, `LocalChatEngine.swift`, `LocalConversationStore.swift`,
`LocalRunLog.swift`, `LocalDemo.swift`,
`QuackCode/Networking/LocalChatRequestBuilder.swift`, `DemoLocalFixtures.swift`,
`QuackCode/Chat/LocalChatSessionModel.swift`, `LocalChatPane.swift`,
`LocalModelInfoSheet.swift`, `LocalActivitySheet.swift`,
`Tests/QuackCodeCoreTests/LocalChatStreamDecoderTests.swift`,
`LocalChatRequestBuilderTests.swift`, `LocalMetricsTrackerTests.swift`,
`LocalReadoutTests.swift`, `LocalChatEngineTests.swift`,
`LocalConversationStoreTests.swift`, `LocalRunLogTests.swift`,
`DemoLocalFixturesTests.swift`, `LocalChatSourceTests.swift`.
Sprint 3 changed files (21): `Package.swift`, `README.md`,
`Docs/multi-harness-evaluation.md`, `QuackCode/Models/Tab.swift`,
`QuackCode/Networking/LocalEndpointClient.swift`, `DemoServer.swift`,
`QuackCode/Store/AppModel.swift`, `AppModel+Local.swift`,
`QuackCode/Chat/ChatPane.swift`, `QuackCode/Support/LocalFormat.swift`,
`SelfCheck.swift`, `QuackCode/Views/SettingsView.swift`,
`LocalServersSheet.swift`, `RootView.swift`, `TabStripView.swift`,
`HelpSheet.swift`, `Tests/QuackCodeCoreTests/TabTests.swift`,
`SelfCheckTests.swift`, `DemoServerTests.swift`,
`LocalEndpointClientTests.swift`, `LocalModelsSourceTests.swift`.
Exclusions/guards are unchanged from Sprint 1/2 (no new Linux exclusions; 10
pure files in shared `coreSources`, 4 app-only files in shared exclude,
`DemoServer` still Apple-only; `DemoServerTests` excluded Linux).

Sprint 3 verification results (2026-12-22):

- `swift test`: **exit 0, 453 tests, 0 failures** (prior 401 intact + 52 new
  Linux tests after QA fixes). `LocalChatStreamDecoderTests` 6,
  `LocalChatRequestBuilderTests` 4, `LocalMetricsTrackerTests` 4,
  `LocalReadoutTests` 5, `LocalChatEngineTests` 11,
  `LocalConversationStoreTests` 3, `LocalRunLogTests` 3,
  `DemoLocalFixturesTests` 4, `LocalChatSourceTests` 8,
  `LocalEndpointClientTests` 16 (2 new streamFailure tests), `TabTests` +2,
  `SelfCheckTests` updated, `LocalModelsSourceTests` 7 (S2 obsolete assertions
  replaced).
- `ChangedSwiftParseTests` both tests passed; manual `swiftc -frontend -parse`
  on all 71 files: exit 0.
- Source checks: `LocalChatSourceTests` 8/8 passed (pane/session/sheets/
  AppModel/Root/TabStrip/Settings/LocalServersSheet/HelpSheet/ChatPane/
  Package.swift/DemoServer route order/transport branches/no-print/tolerance)
  and `LocalModelsSourceTests` 7/7 passed after S3 presence/badge updates.

### Sprint 3 — QA fix verification (S3-E1..S3-E8)

- **S3-E1 (MAJOR):** SelfCheck `"Chat local: métricas y tok/s"` now compares
  seconds with tolerance (`abs((metrics.firstTokenSeconds ?? -1) - 0.41) < 0.001`
  and similarly for elapsed 3.4) instead of exact equality. Arithmetic proof on
  Linux: `Date(timeIntervalSince1970: 0).addingTimeInterval(0.41)` gives
  `firstTokenSeconds = 0.409999966621`, finished +3.4 gives
  `elapsedSeconds = 3.399999976158`; exact `==` fails, tolerance passes. Added
  Linux test `LocalChatSourceTests.testSelfCheckMetricsUseTolerance` asserts the
  source uses tolerance (no exact `== 0.41`/`== 3.4`) and exercises the same
  tracker/Date arithmetic: the exact comparisons are unequal while the tolerance
  comparisons pass; `SelfCheckTests` verifies the check passes in both languages.
  The adjacent readout SelfCheck was also comparing the English context string
  in Spanish; it now compares against `L("1,2k / 32k", "1.2k / 32k")` so all four
  local-chat checks pass in both languages (source-checked).
- **S3-E2:** `LocalChatSessionModel.startStreaming()` increments `turnToken`,
  resets `terminalHandled = false` and sets `isGenerating = true` before the
  endpoint/request guards, so nil endpoint/request after a prior turn finalizes
  the turn and clears generating state; source-checked.
- **S3-E3:** In the `LocalEndpointError` catch, when content already arrived and
  the mapped failure is `.endpointUnreachable`, the session finalizes with
  `.streamInterrupted`; cancel path unchanged; source-checked.
- **S3-E4:** `LocalChatSessionModel` sets `.endpointMissing` on init when
  `endpoint == nil`, preserves it in `syncFromEngine`, and updates/clears it on
  `updateEndpoint`; header/pane shows error state instead of green ready;
  source-checked.
- **S3-E5:** AppModel init refresh now includes demo endpoints; `openLocalChat`
  schedules a non-blocking refresh for the resolved endpoint and
  `localChatModel` refreshes every endpoint (demo refresh restores fixture
  catalogue); `LocalChatPane` model menu uses `app.localProbeOutcome(for:)`
  instead of raw `localCatalogs`; source-checked.
- **S3-E6:** `LocalChatPreflight.failure(endpoint:modelID:catalogue:isDemo:)`
  now takes a required `isDemo:` and uses `DemoLocalFixtures.models()` when a
  demo catalogue is absent; pure tests cover demo catalogue-absent allow/mismatch
  and loaded demo mismatch; session passes `endpoint?.isDemo ?? false` and
  existing preflight tests pass `isDemo: false`.
- **S3-E7:** Localized `LOCAL` eyebrow (`app.t("LOCAL","LOCAL")`), model-menu
  rows show caption summary + checkmark, config row order is model info then
  activity, both the info button and its config-menu item are disabled when the
  model is nil (sheet also guards `if let model`), model info uses a single
  `MODELO` section with capability chips, `openLocalChat` uses the endpointID
  parameter when present (resolving tab endpoint), and user eyebrow uses accent
  colour; source checks updated.
- **S3-E8:** Added `LocalChatEngineTests.testTurnEndPendingStreamErrorFailTurnAndDemoPreflight`
  (pending `.error` and direct `failTurn(.stream)` turn-end assertions + demo
  preflight) and source checks for endpointMissing init/update/pane state,
  init/localChatModel/openLocalChat refresh triggers, session outcome mapping
  and terminal engines, tolerance and UI alignment.
- Fix run: `swift test` exit 0, **453 tests, 0 failures**; manual parse of 71
  changed/new Swift files exit 0; `ChangedSwiftParseTests` passes.
- Apple-only/unverified on Linux: SwiftUI/AppModel/session/pane/sheets
  typecheck/runtime, Keychain, VoiceOver, rendered tap targets/readout/timeline,
  live URLSession streaming, DemoServer routes (`DemoServerTests` excluded;
  covered in macOS CI), SelfCheck runtime.

### Sprint 4 — harness board (F4)

Pure `QuackCode/Models/HarnessBoard.swift` (in shared `coreSources`) adds
`HarnessKind`, `HarnessPresence`, `HarnessTarget`, `HarnessBoardItem`,
`OpenCodeBoardInput`, `LocalBoardInput`, `HarnessBoardSection`,
`HarnessBoardBuilder` and `HarnessBoardCopy`; app-only
`QuackCode/Views/HarnessBoardSheet.swift` is in the shared `Package.swift`
exclude and not in the Linux lists. `AppModel+Local.swift` adds
`harnessBoardItems()` (active server tabs/chats union plus `localConversations`
and live `localChats`, exact server-name expression, `serverID: activeServerID`,
full local mapping, `isFailed` including `endpoint == nil` and persisted last
assistant failure) and `openHarness(_:)`. `TabStripView`/`RootView` add the
board menu entry after `Nueva sesión` (existing entries unchanged), both
`TabStripView` instances and both empty-state (`welcome`, `readyState`) entries,
and `HarnessBoardSheet` dismisses before rows/New session/local actions with
`@Environment(\.dismiss)` and refreshes from `@EnvironmentObject` `AppModel`.
`HelpSheet` topic 11, `SelfCheck` board check, `SelfCheckTests`
`testHarnessBoardCheckIsPresentAndPasses` (inside the class before `#endif`),
README Tabs bullet and heading, and this doc were updated.

Tests and evidence (2026-12-22):

- `HarnessBoardBuilderTests` (8): OpenCode permission > running > failed >
  unread > idle, local generating > failed > unread > idle, missing-endpoint
  local `isFailed` → failed; labels/titles/ids/kind/target/subtitle/detail/rate/
  updatedAt passthrough with untrimmed non-empty titles; EN/ES copy, labels and
  call-time snapshots; locale-independent date/title/id sorting; grouped
  non-empty order; `HarnessKind`/`HarnessTarget` Codable round-trip.
- `HarnessBoardSourceTests` (4): sheet navigation/title/close, `ScrollView`/
  `LazyVStack`, header derived from `presenceLabel(...).uppercased()` with
  `.isHeader` and no literal header strings, count 10 pt muted, glyphs/colours,
  10/12 pt text and tracking, unread chip/rate, row padding 10/spacing 8/
  radiusPanel/surface/borderSoft/`max(56, OCTheme.tapTarget)`, `.isButton`,
  combined a11y label and value precedence detail > unread > rate > `""`,
  `items.isEmpty`, `@EnvironmentObject private var app: AppModel` +
  `app.harnessBoardItems()`, `@Environment(\.dismiss)` actions, empty-state
  copy/buttons (`if app.client != nil` wraps only New session), identifiers and
  forbidden-token scans scoped to sheet/pure source; NewTabMenu order/callbacks
  and both RootView instances; AppModel openHarness/harnessBoardItems exact
  expressions; SelfCheck/SelfCheckTests slices; README Tabs/section, HelpSheet
  id 11, Package.swift core/exclude and untouched Linux lists.
- `swift test` via configured runner from repo root: **exit 0, 465 tests, 0
  failures** (453 prior intact + 12 new Linux tests).
- `ChangedSwiftParseTests` passes; manual `swiftc -frontend -parse` on all
  **75** changed/new Swift files vs `9d6d2f3`: exit 0.

Honest limitations and deviations: harness label uses 10 pt (not §8.2's 9 pt)
to keep the §4.6/QA floor; Spanish section header renders from frozen
`presenceLabel` `Te necesita` as `TE NECESITA` (not the spec's illustrative
`TE NECESITAN`); `AppModel.visibleTitle` never returns an empty string, so the
pure builder fallbacks `Sesión sin título`/`Untitled session` are unreachable
from the app today (kept pure-tested); the sheet re-evaluates on AppModel
publishes, not on nested `ChatSessionModel`/`LocalChatSessionModel` property
changes unless AppModel also publishes; a stored local conversation with a
missing endpoint is `.failed` in the board (`endpoint == nil`) and shows
`.endpointMissing` after opening; the empty-state `Chat local` button dismisses
the board and swaps to `LocalServersSheet` through `RootView.openLocalChatEntry`
when no endpoint exists, which remains unverified on Linux.

### Sprint 5 — handoff "Send to…" (F5)

Pure `QuackCode/Models/HandoffModels.swift` and
`QuackCode/Support/HandoffEngine.swift` (in shared `coreSources`, conditional
`FoundationNetworking` import for `URLError`) add `HandoffSource` (with optional
id defaults), `HandoffTarget.label`, `HandoffFormatter`, `HandoffComposer`,
`HandoffTargetDirectory`, `HandoffDeliveryPlanner`, `HandoffFailureMapper` and
`HandoffLog`. App-only `Store/AppModel+Harnesses.swift` (plus
`HandoffRequest: Identifiable, Equatable`) and `Views/HandoffSheet.swift` are in
the shared `Package.swift` exclude, Linux lists untouched. `AppModel` adds
published `handoffRequest`/`handoffs` and internal `scheduleRefresh`;
`LocalChatSessionModel.receiveHandoff` returns `Bool`; `OpenCodeClient.send`
preserves raw cancellation; `ChatPane`/`LocalChatPane` add user/assistant Send
to… menus (Copy preserved, tool/system Copy only) and `.sheet(item:)`;
`HelpSheet` topic 12, SelfCheck entries, SelfCheckTests new method, README and
this document were updated.

Tests and evidence (2026-12-22):

- `HandoffFormatterTests` (5): hop/prompt/verbatim/escaping; exact render
  literals for prompt-present and prompt-nil; parse round-trip, CRLF, leading
  whitespace, unknown/duplicate header keys and invalid/trailing cases;
  escaping-before-truncation boundary at 12,000/4,000; `sessionTitle` 60-char
  cap/fallback/delegation.
- `HandoffComposerTests` (2): nearest preceding non-empty user prompt for
  assistant targets, empty-user skip, user/tool/system/missing targets nil, same
  for `LocalMessage`.
- `HandoffTargetDirectoryTests` (4): active sessions + new session, other
  server new-session-only, local chat-capable models only (embedding-only
  excluded), conversations/source disabled with note and kind matching,
  deterministic ids/order, all four `HandoffTarget.label` values, EN/ES copy,
  empty inputs.
- `HandoffDeliveryPlannerTests` (2): all four target steps, active-only
  `openAndFocus`, new-session title from `sessionTitle(fromTitle:)`, local origin
  hop, new/existing local model/conversation ids.
- `HandoffLogTests` (5): prepend/cap 50, default recent 5/limit/clear, 8-key
  delivered and 9-key failed record JSON with no body/key, Codable round-trips
  for source/target/failure (incl `.http(503)`) and record ids, bilingual
  failure messages, full `HandoffFailureMapper` (all `OpenCodeClientError`
  cases incl `.network(.cancelled/.timedOut)`, raw cancellation/URLError) and
  `localReceive` precedence. `LocalConversationStoreTests` adds only the
  handoff-origin round-trip; its old-JSON test stays untouched.
- `HandoffSourceTests` (4): AC6–AC8 source checks for `AppModel+Harnesses`,
  `AppModel`, `OpenCodeClient` cancellation, `LocalChatSessionModel`,
  `ChatPane`/`LocalChatPane` menus and sheet; `HandoffSheet` tokens, colors
  (`OCTheme.green`/`amber`/`red`), copy, identifiers, recent shape, empty state
  and nested `HandoffSheet → LocalServersSheet` reload; SelfCheck fixture slices,
  SelfCheckTests 6 passed assertions inside class before `#endif`, README Tabs/
  section, HelpSheet id 12, Package.swift exclusions and no-S6 scan limited to
  S5 Swift sources (docs/tests excluded).
- `swift test` via configured runner from repo root: **exit 0, 488 tests, 0
  failures** (465 prior intact + 23 new Linux tests). `ChangedSwiftParseTests`
  passes; manual `swiftc -frontend -parse` on all **85** changed/new Swift files
  vs `9d6d2f3`: exit 0.

Limitations and S6 hooks: SwiftUI/AppModel/HandoffSheet runtime, preview/tap/
VoiceOver/Haptics, pane `.sheet(item:)` presentation, nested
`HandoffSheet → LocalServersSheet` swap/reload, Keychain non-active OpenCode
client live delivery, real local stream start, Apple-only `SelfCheckTests`
runtime and `xcodebuild` remain unverified on Linux. Missing existing local
conversation maps `.notFound`; loaded catalogue missing model maps
`.localModelMissing` (nil catalogue allowed only existing); localReceive
fallback `.localModelMissing`; no synchronous `LocalEndpointError` path; empty
panel shows when no enabled options. S6 can reuse Codable `HandoffSource`/
`HandoffTarget` with `label`/`HandoffRecord` (`id` preserved), internal
`deliverHandoff`, pure formatter/planner/failure mapper/log, and
`receiveHandoff -> Bool`; existing `LocalMessageOrigin`/`LocalTurnEnd`/
`onTurnEnd` are untouched. No `RelayRule`, `RelayEngine`, relay UI or relay
logic was added in S5.

### Sprint 6 — relay on finish + evaluation close-out (F6)

Pure `QuackCode/Models/RelayModels.swift` and `QuackCode/Support/RelayEngine.swift`
(shared `coreSources`) add `RelayOutcome`, `RelayTurn`, `RelayDeliveryStatus`,
`RelayRule`, `RelayDecision`, `RelayEngine`, `RelayStore` (`opencode.relays.v1`,
upsert/remove/rules/mark delivered/failed) and typed `RelayTurnBuilder`;
`Views/RelaySheet.swift` is app-only in the shared exclude. `AppModel` loads
`relayRules`; `announceTurnEnd` calls internal `scheduleOpenCodeRelays` only when
`outcome == .finished`, with the sound current-turn guard
`guard let last = chat.messages.last, last.role == .assistant, last.compaction == nil, chat.lastError == nil else { return }`
and synchronous token capture; `AppModel+Local` `onTurnEnd` calls both
`recordLocalTurnEnd` and `scheduleLocalRelays`. `runRelays` reuses
`deliverHandoff`, marks delivered/failed per rule, persists, isolates failures,
never calls `switchServer`. ChatPane/LocalChatPane add 44 pt relay buttons
(`relay.button`, `local.relay`) and `RelaySheet`; HelpSheet topic 13, SelfCheck
checks and SelfCheckTests method, README and this final evaluation document were
updated. No S7–S9 features, no relay multi-hop/task graphs/decision gates/fan-in/
scheduled/retry/subagent-result logic were added.

Tests and evidence (2026-12-22):

- `RelayEngineTests` (5): all decision guards (disabled, failed/stopped,
  nil/whitespace answer, duplicate lastDeliveredTurnKey, hop > 0, envelope
  prompt), kind+ids identity matching with differing label/title/hop, decision
  fields (`reason == .relay`, `hop == 1`, fixed `createdAt`, rendered equals
  `HandoffFormatter.render`), `includePrompt`, multiple-rule order, typed
  `RelayTurnBuilder.openCode`/`.local` turnKeys and hop rules.
- `RelayStoreTests` (5): key `opencode.relays.v1`, load/save round-trip, upsert
  replace in place/append, remove, `rules(for:)` identity matching including
  differing label/title/hop, `markDelivered`/`markFailed` only target rule and
  lastDeliveredTurnKey preservation, Codable round-trips for rules/status/
  targets/sources.
- `RelaySourceTests` (4): AC3–AC6 source checks for hooks (`scheduleOpenCodeRelays`
  guard with `last.compaction == nil` and `chat.lastError == nil`, synchronous
  `chat.turnToken`, local closure/guard/source expressions, `runRelays`/
  `deliverHandoff`/mark persistence/no `switchServer`), 44 pt pane buttons,
  full RelaySheet tokens/copy/theme/identifiers/empty-enabled condition/load and
  onDismiss reload, SelfCheck fixture slices and SelfCheckTests four passed
  assertions inside class before `#endif` (existing 6/8/2 unchanged), HelpSheet
  13, README tokens, retained evaluation tokens, Package.swift and non-goal
  naming-only scan on non-test S5/S6 Swift sources (excluding tests/docs).
- `swift test` via configured runner from repo root: **exit 0, 502 tests, 0
  failures** (488 prior intact + 14 new Linux tests). `ChangedSwiftParseTests`
  passes; manual `swiftc -frontend -parse` on all **91** changed/new Swift files
  vs `9d6d2f3` (85 prior + 6 new): exit 0.

Limitations and final notes: compaction completion is skipped by
`last.compaction == nil` and the 20 s timeout or failed refresh is skipped by
`chat.lastError == nil` (successful refresh clears `lastError`); failed refresh
and compaction/no-answer skips are intentional. Known limitation: OpenCode
`chat.turnToken` increments only on app-initiated/compact/markTurnStarted turns,
so a turn driven entirely by another client may reuse a token and duplicate
suppression can skip a legitimate relay. Other unverified areas: iOS/SwiftUI/
AppModel/RelaySheet runtime, 44 pt layout and explicit visual review of the
ChatPane configBar height exception, VoiceOver, sheet detents, nested
`RelaySheet → LocalServersSheet` reload, live OpenCode/local relay delivery,
Keychain, `SelfCheckTests` runtime and `xcodebuild`. No S7–S9 claims.

### Sprint 7 — session chats: pending prompts, subagents and back to main agent (F7)

Pure `QuackCode/Support/PendingPromptQueue.swift` (shared `coreSources`)
adds `PendingPromptState`, `PendingPrompt`, `PendingPromptError`,
`PendingPromptQueue` and `TurnStartPolicy`; `QuackCode/Models/ChatModels.swift`
adds `SubagentStatus`, `SubagentEntry`, `SubagentRoster` and
`SubagentParentLink` and extends `SubagentTracker` with entries, normalized
title/agent extraction, status transitions, fork pruning and `entries(for:)`.
`Chat/SubagentBar.swift` is app-only in the shared exclude; `ChatSessionModel`
queues prompts before the request, reconciles on refresh and keeps an active
turn untouched; `AppModel` rebuilds non-fork parent links from tracker entries,
opens/focuses child tabs and returns to the top-most main agent; `ChatPane`
shows pending rows (signature follows non-pending last row), the subagent bar
and the back button; HelpSheet topic 2, SelfCheck, README and this document
were updated.

Tests and evidence (2026-12-22):

- `PendingPromptQueueTests`, `TurnStartPolicyTests`, `SubagentRosterTests`,
  `SubagentParentLinkTests` and `SessionChatSourceTests` cover AC1–AC9,
  including synthetic known-ID handling, FIFO duplicates, anchor fallback,
  `afterMessageID`, fork pruning and rebuild, trimmed titles, cycle-safe back
  targets and source checks for UI/AppModel/docs/package rules.
- Linux `swift test`: exit 0, **525 tests** (502 prior intact plus 23 new
  Sprint 7 tests); `ChangedSwiftParseTests` passes and manual
  `swiftc -frontend -parse` covers **100** parsed Swift files (`91` prior + 2
  existing files first changed in S7, `Models/ChatModels.swift` and
  `Chat/ChatSessionModel.swift`, + 7 new files:
  `Support/PendingPromptQueue.swift`, `Chat/SubagentBar.swift` and the five new
  test files).

API assumptions/gaps and limitations: prompt payload is payload text-only
(`{"text": ...}`), with no delivery/steer/queue field; pending rows are pending memory-only
with no retry; forks and their descendants create no entry and a fork-descendant no button
is shown; `openSubagent` returns silent when the client is missing, the
session fetch fails and the title is nil/empty; `backToMainAgent` and
`openSession` return silent when the parent tab is not open and there is no
client or the fetch fails; no parent lookup fetch is added. No S8/S9 completion claims.

Linux cannot verify: `xcodebuild`/iOS compile and typecheck; SwiftUI/AppModel
runtime, layout/placement/44 pt/real taps/VoiceOver of pending rows,
`SubagentBar` and the back button; `openSubagent`/`backToMainAgent`/`openSession`
focus, fetch, fallback and silent-return runtime; live OpenCode queue/steer
behaviour (payload only `text`) and DemoServer/OpenCode sockets/SSE;
`SelfCheck.run()`/`SelfCheckTests` runtime (Darwin guard); reconnect link
persistence and `tearDownRuntime` reset runtime; rebuild/fork-pruning
publishing runtime.

### What cannot be verified here

- `xcodebuild` / iOS compile and typecheck of SwiftUI and `AppModel` files.
- Simulator or device rendering, real Return key behaviour, VoiceOver and
  Keychain behaviour.
- Live `DemoServer` sockets (Apple-only `Network`/`CryptoKit` code excluded from
  Linux) and live Ollama/LM Studio/llama.cpp servers.
- Sprint 2 app-only layers (`LocalServersSheet`, `SettingsView`, `AppModel+Local`,
  `Keychain`) are source-checked and syntax-parsed only on Linux; their runtime
  behaviour, Keychain writes and SwiftUI typechecking remain unverified here.
  `SelfCheck.run()` local entries are likewise source-checked, with pure logic
  covered by the Linux tests.
- `SelfCheck.run()` runtime on Linux: `SelfCheck.swift` and its
  `SelfCheckTests` class are Apple-only (excluded/guarded on Linux). The policy
  is covered by Linux `ComposerKeyPolicyTests`/`ComposerTextEditingTests` and
  the source check in `ComposerSourceTests`; macOS CI runs the runtime check.
- `swiftc -frontend -parse` catches syntax only; `ChangedSwiftParseTests` makes
  the parse run reproducible from `run_tests`.
- Sprint 6 app-only relay layer (`RelaySheet`, `AppModel` relay hooks,
  `AppModel+Harnesses`/`AppModel+Local` delivery) is source-checked and
  syntax-parsed only on Linux; runtime, live delivery and visual review remain
  unverified. Excluded Linux tests/files: `DemoServerTests.swift`,
  `LayoutModeTests.swift`, `SelfCheckTests` (inside `#if canImport(Darwin)`),
  and core files `DemoServer.swift`, `TailscaleStatus.swift`, `SelfCheck.swift`,
  `Files/TextLayout.swift`, `Views/LayoutMode.swift`. Run `swift test` from the
  repo root on Linux; excluded Apple-only tests run in macOS CI.

### Sprint 8 — connection survives background/foreground (F9)

Pure `QuackCode/Support/ConnectionRecovery.swift` adds `ConnectionRecovery`,
`ConnectionErrorClassifier`, phases, actions and retry/reveal rules.
App-only `BackgroundConnectionProbe` and `NetworkReachability` support the
existing `BGAppRefreshTask` probe and network regain notification. `AppModel`
applies recovery actions through `applyRecovery`, implements `resyncAll`,
`reconcileDemoRuntime` and `resumeTerminals`, observes
`.backgroundServerReachable`, and exposes `.reconnecting` through
`ConnectionState` and `RootView` without showing a banner. `EventStream` uses a shared cookie session with `waitsForConnectivity`
and `HTTPCookieStorage.shared`, typing 401/403 instead of surfacing a message;
`DemoServer` tracks listener readiness for loopback rebind, `TerminalSession`
adds `resumeAfterForeground`, `BackgroundPermissionCheck` runs
`BackgroundConnectionProbe`, and `ChatSessionModel.refresh` keeps transient
errors quiet. `SelfCheck` adds the background/reconnect check; README and this
document were updated. No S9/App Store work is included.

Tests and evidence (2026-12-22): `ConnectionRecoveryClassifierTests`,
`ConnectionRecoveryPhaseTests`, `ConnectionRecoveryFailureTests` and
`ConnectionRecoverySourceTests` cover the pure policy and source wiring.
Linux `swift test`: exit 0, **558 tests** (525 prior intact plus 33 new Sprint 8
tests); `ChangedSwiftParseTests` passes and manual `swiftc -frontend -parse`
covers **109** parsed Swift files (`100` prior + 2 existing files first
changed in S8, `TerminalSession.swift` and `BackgroundPermissionCheck.swift`,
+ 7 new files).

Fix verification (2026-12-22, S8-E1..S8-E4):

- S8-E1: `SelfCheck.swift` binds `var probeState = ConnectionRecovery()` before
  calling `backgroundProbeSucceeded(at:)`; `ConnectionRecoverySourceTests`
  forbids `ConnectionRecovery().` mutable temporaries. The source assertion
  failed on the old line (4 failures) and passes after the fix; macOS compile
  is inferred from Swift's mutating-member rule (compiler unavailable here).
- S8-E2: `DemoServer` `.failed`/`.cancelled` state cleanup runs after `.ready`
  too, with listener identity guards, clearing `listener`/`baseURL`/`ready`.
- S8-E3: `.restartEventStream` and `.reconnectServer` cancel and clear
  `recoveryRetryTask` before automatic reconnect; the retry task clears itself
  before calling `connect(resettingRecovery: false)`.
- S8-E4: `DemoServer.start()` coalesces concurrent starts in `pendingStarts`,
  resuming every waiter with the one loopback URL; no superseded listener or
  `.stopped` failure is produced while another start succeeds.

Unverified on Linux: real iOS suspension/resume, `beginBackgroundTask duration`
(target 25 s), `BGAppRefresh timing` (earliest 5 min, iOS decides),
`waitsForConnectivity`, real device foreground/background transitions,
demo listener restart after real suspension,
`SwiftUI compile/runtime`, `SelfCheckTests` runtime, live `DemoServer` sockets
and `xcodebuild`.

### Sprint 9 — App Store publication review (F10)

Applied the external skill `https://github.com/furkancingoz/app-store-review-skill`
at commit `c388ce818f4b3cac8fa9b1c7965db2e4b56ea571` (v1.1.0, fetched
2026-12-22) from a temp clone outside the repo. Audit document:
`Docs/appstore/review-audit.md`; updated metadata
`Docs/appstore/encabezado.md`, `Docs/appstore/resultados-de-busqueda.md`,
review notes `Docs/appstore/notas-de-revision.md` (EN + ES),
`Docs/appstore/README.md` limits/boundary, `PRIVACY.md`, and the README
privacy/review section.

Scanner evidence (branch `Scanner status: RAN`, `Fetch result: OK`): ran
`python3 /home/opencode/tmp/app-store-review-skill/scripts/preflight.py --project . --format json --fail-on never`
from the repo root; recorded exit code 1 (the skill maps `--fail-on never` to
a truthy threshold, its documented exit bug), JSON summary `0` blockers, `28`
warnings and `4` manual checks. All 28 warnings triaged: 21 network warnings
are test-only loopback fixtures or local/loopback examples (false positives),
and 7 remote-config warnings are test-only literals plus the real
`/api/experimental/...` OpenCode terminal/PTY routes (false positive; never
renamed). The 4 manual checks are iPad, missing `--app-bundle`, iPhone Duo
screenshots and Xcode 27/iOS 27 SDK; all are listed with manual/Xcode/App
Store Connect items in the audit, not claimed verified on Linux. Skill
limitations (`review_notes.py`, `guideline_watch.py`, `ocr.swift`,
`rejection-log.template.md`, `--shots`, `--asc-app`, `asc`, `codesign`,
`otool`) and the three skill gaps (no export-compliance check, no
privacy-manifest content inspection, no IPv4-literal check beyond its URL
regex) are recorded there. Export compliance leaves
`ITSAppUsesNonExemptEncryption` absent pending owner/legal confirmation; the
unused `group.com.salva.QuackCode.shared` app-group entitlement (`ENT_USE`) is
recorded as a manual/Xcode bundle risk, not removed. The manual checklist also
keeps `swift-nio-ssh`, `TLS`, `Keychain`, `CryptoKit`, `demo account = false`,
logged-out privacy/support URLs, the six newer age-rating fields, OCR/`asc`,
live Apple guidelines and the VoiceOver/UI audit unverified. No scanner
rerun is available to the Evaluator (no Python/shell); the Generator ran the
scanner before and after the new test file and recorded the evidence.

Linux source tests: new `Tests/QuackCodeCoreTests/AppStoreReadinessSourceTests.swift`
adds 9 methods — `testInfoPlistProjectIdentityAndCapabilities`,
`testUsageDescriptionsLocalizedAndSpecific`,
`testIconWidgetAndEntitlementsConsistent`,
`testPrivacyManifestRequiredReasonAPIsAndPolicy`,
`testNoTrackingAdsAnalyticsAccountsStoreKitOrAppleSignIn`,
`testReleaseHygieneAndNoPermissionSteeringOrDevFiles`,
`testAppStoreMetadataLimitsAndCurrentFeatureSet`,
`testAppReviewNotesEnglishSpanishAndCurrentFeatures`,
`testReviewAuditPolicyReadmeAndEvaluationEvidence` — covering plist/project
identity, usage strings (speech on iPhone when language allows), icon/widget/
entitlements, privacy manifest/required-reason APIs/PRIVACY, forbidden SDKs/
accounts/StoreKit, release hygiene/permission steering/dev files, metadata
limits and features (inline stale counts removed), EN/ES review notes and the
audit/README/evaluation evidence. Tests scan shipped roots only, split
forbidden literals so external preflight does not false-positive, and keep
`558` prior tests and `109` parsed files intact. Linux lane verified
(2026-12-22, configured runner from repo root): exit 0, `567` tests with 0
failures (558 prior + 9 new); `ChangedSwiftParseTests` passes and manual
`swiftc -frontend -parse` covers `110` changed/new Swift files with 0 failures
(109 prior + the new test file; no existing Swift file changed). Preflight
run after adding the test file still reported the same summary (`0` blockers,
`28` warnings, `4` manual) with no new test-file findings.
Unverified on Linux: `xcodebuild`, bundle/`codesign`/`otool`/`ENT_USE`,
Xcode 27.1/iOS 27, App Store Connect/`ASC`, export legal answer, OCR/`--shots`
and `--asc-app`, live guidelines, iPad/iPhone Duo screenshots, simulator/device
rendering, background timing and VoiceOver/UI. no S10 work is included.

QA fix verification (2026-12-22, S9-E1..S9-E4): both EN/ES review-note contact
lines now use the actual email from `PRIVACY.md`, and the test reads that
address from `PRIVACY.md` and asserts the notes share it (red on the old
placeholder, green after); the demo parallel-session and browser/label wording
now matches `DemoServer`/visible labels; `AppStoreReadinessSourceTests` was
hardened with real local-network API/source checks, exact usage-key set
equality, base Info.plist content checks, case-sensitive subscription/purchase
tokens, `.xcstrings` scanning and `XCTFail`-safe unwraps. Post-fix scan:
preflight rerun exit 1 (skill bug), 0 blockers/28 warnings/4 manual, no new
test findings; Linux lane exit 0, `567` tests, 0 failures; parse `110` files,
0 failures. Audit evidence is recorded in `Docs/appstore/review-audit.md`.

### Sprint history

- Sprint 1 (2026-12-22): F0 Linux `swift test` lane and F1 composer Return
  inserts newline. 330 tests pass on Linux; parse check exit 0; source checks
  and `ChangedSwiftParseTests` pass. The composer returns a newline on Return
  and key-bar `⏎`; only the arrow sends. Linux exclusions and guards are listed
  above; `SelfCheckTests` remains Apple-only and is source-checked on Linux.
- Sprint 2 (2026-12-22): F2 local model endpoints (connect/check, runtime
  detection, catalogue metadata, Ollama load/unload). 401 tests pass on Linux
  (71 new) after the QA fix cycle; parse check exit 0 on 42 files;
  `LocalModelsSourceTests` cover UI, AppModel/Keychain, SelfCheck and
  Package.swift source rules. No S3 chat/demo, download, scanning or
  LM Studio/llama.cpp load/unload was added.
- Sprint 3 (2026-12-22): F3 local chat with streaming, readout, model info,
  activity, persistence and demo parity. 453 tests pass on Linux (52 new after
  QA fixes); parse check exit 0 on 71 files; `LocalChatSourceTests` and updated
  `LocalModelsSourceTests` cover UI/session/AppModel/demo/transport/server
  source rules. No S4 board, S5 handoff, S6 relay or listed non-goals added.
- Sprint 4 (2026-12-22): F4 harness board (OpenCode active-server chats +
  local conversations, needs-you first). 465 tests pass on Linux (12 new);
  parse check exit 0 on 75 files; `HarnessBoardBuilderTests` and
  `HarnessBoardSourceTests` cover builder/UI/AppModel/SelfCheck/docs rules. No
  S5 handoff, S6 relay or listed non-goals added.
- Sprint 5 (2026-12-22): F5 handoff "Send to…" between OpenCode servers/sessions
  and local chats, with envelope, target directory, inline result/log, demo-aware
  local delivery and cancellation-preserving OpenCode client. 488 tests pass on
  Linux (23 new); parse check exit 0 on 85 files; no S6 relay UI/logic added.
- Sprint 6 (2026-12-22): F6 relay on finish (rules, engine loop guard, store,
  typed turn builder, OpenCode/local hooks, RelaySheet/pane buttons, SelfCheck,
  HelpSheet 13, README/final evaluation). 502 tests pass on Linux (14 new);
  parse check exit 0 on 91 files; no S7–S9 features added.

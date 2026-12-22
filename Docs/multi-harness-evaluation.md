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

### What cannot be verified here

- `xcodebuild` / iOS compile and typecheck of SwiftUI and `AppModel` files.
- Simulator or device rendering, real Return key behaviour, VoiceOver and
  Keychain behaviour.
- Live `DemoServer` sockets (Apple-only `Network`/`CryptoKit` code excluded from
  Linux) and live Ollama/LM Studio/llama.cpp servers.
- `SelfCheck.run()` runtime on Linux: `SelfCheck.swift` and its
  `SelfCheckTests` class are Apple-only (excluded/guarded on Linux). The policy
  is covered by Linux `ComposerKeyPolicyTests`/`ComposerTextEditingTests` and
  the source check in `ComposerSourceTests`; macOS CI runs the runtime check.
- `swiftc -frontend -parse` catches syntax only; `ChangedSwiftParseTests` makes
  the parse run reproducible from `run_tests`.

### Sprint history

- Sprint 1 (2026-12-22): F0 Linux `swift test` lane and F1 composer Return
  inserts newline. 330 tests pass on Linux; parse check exit 0; source checks
  and `ChangedSwiftParseTests` pass. The composer returns a newline on Return
  and key-bar `⏎`; only the arrow sends. Linux exclusions and guards are listed
  above; `SelfCheckTests` remains Apple-only and is source-checked on Linux.

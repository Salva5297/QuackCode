# QuackCode harnesses and Git CLI — evaluation

Run: `20261222-quackcode-harnesses-gitcli-1`. Target: `/home/sparky-slave/Developer/GitHub/QuackCode`,
branch `feat/multi-harness`. This document records the research inputs, scope
decisions and verification evidence sprint by sprint. Date: 2026-12-22.

## Research matrix

Sources checked 2026-12-22: GitHub REST docs (issues, pulls, reviews,
authentication), GitLab API v4 docs (merge requests, REST authentication),
Claude Code docs (`code.claude.com/docs`: hooks, settings, claude-directory,
mcp, sessions, agent-sdk/user-input, headless, cli-reference, sub-agents),
Codex docs (`developers.openai.com/codex`: noninteractive, mcp,
config-reference, app-server) and app-server JSON schemas, Antigravity docs
(`antigravity.google/docs`: cli/headless, cli/acp, mcp, hooks, skills,
settings), Agent Client Protocol v1 docs (initialization, session-setup,
prompt-turn, elicitation), and the representative community evidence noted in
the spec for Claude's undocumented stream-json control wire.

| Feature | Source | Decision | Rationale | Sprint |
| --- | --- | --- | --- | --- |
| Git hosts: GitHub/GitLab, public or self-hosted, base URL, token in Keychain, `/user` check | GitHub REST / GitLab API v4 | In scope | Same pattern as local endpoints; PAT auth covers every requested operation without OAuth | S1 (F1) |
| Git CLI engine: tokenizer/parser, request planner, REST requests, pagination, response parsing, output formatting, redaction | GitHub REST / GitLab API v4 | In scope | Pure `gh`/`glab`-style command layer testable on Linux with a stub transport | S2 (F2) |
| Git CLI console UI, history, demo Git host, `+`/Settings entry, Help/README | User requirement | In scope | Lets every Git flow work without a server or laptop | S3 (F3) |
| Harness connections: SSH host/user/password, kind, directory, command, posture, check | Claude/Codex/Antigravity CLI docs | In scope | Reuses SwiftNIO-SSH; check runs `command -v`, `--version` and directory test | S4 (F4) |
| Claude Code adapter: config/hooks/MCP/subagents, JSONL sessions, `stream-json` | Claude Code docs | In scope | All documented; tolerant parser for undocumented JSONL fields | S5 (F5) |
| Codex adapter: `config.toml`/`AGENTS.md`/skills, rollout JSONL, `exec --json` | Codex docs | In scope | Documented flags; rollout path parsed tolerantly | S6 (F6) |
| Antigravity adapter: hooks/MCP/skills inventory, `agy -p --output-format stream-json` (text fallback) | Antigravity docs | In scope | Documented headless format; native session storage undocumented so out of scope | S7 (F7) |
| Interactive question foundation + Claude `AskUserQuestion` | Agent SDK docs + observed CLI wire | In scope | User requires harness questions in the app; capability-gated with one-shot fallback | S8 (F8) |
| Codex app-server `item/tool/requestUserInput` questions | Codex app-server docs/schemas | In scope | Official JSON-RPC subset; `exec --json` fallback when app-server unavailable | S9 (F9) |
| Antigravity ACP form elicitation questions | ACP v1 + Antigravity ACP docs | In scope | `agy acp` elicitation forms map to the shared question card; headless `ask_question` cannot be answered | S10 (F10) |
| Completion notifications (main-agent full completion only) | Existing TurnNotifier/TurnGate + harness docs | In scope | Local end-of-turn notification only on full main completion; never subagent/intermediate/question/permission/failure/stop | S11 (F11) |
| Harness board integration (Needs you on pending questions), docs close-out | Existing board | In scope | Makes waiting questions visible | S12 (F12) |
| Final validation and polish | — | In scope | Full test/build/parse/docs/secret pass gate | S13 (F13) |
| Tool approval / permission prompt UI | Harness docs | Out (auto-deny with notice) | User asked for questions; auto-deny avoids hangs | S8–S10 |
| Git clone/branch/commit/push, repo browsing, push notifications (APNs), OAuth, webhooks | — | Out | Not requested; phone has no git working tree | — |
| Antigravity headless `ask_question`, native session list, Remote Control, SDK | Antigravity docs | Out | Not supported/documented as local formats; do not invent | — |

Research gaps: no live GitHub, GitLab, Claude Code, Codex, Antigravity or ACP
endpoint is available in this environment; tests use embedded fixtures and
injected transports. The app cannot be compiled with Xcode on Linux; iOS-only
files are source-checked and syntax-parsed.

## Verification

### Sprint 1 — Git hosts and provider API foundation (F1)

Scope: saved GitHub/GitLab hosts with tokens in the Keychain, `GET /user` check
with provider headers and typed errors, Settings *Servidores Git* section and
the add/check sheet. No CLI commands, console, demo host, issue/PR calls or
OAuth were added.

Frozen decisions implemented:

- `GitHostURL.normalize/validate`: adds `https://` when missing, lowercases the
  host, strips trailing `/`, query and fragment, keeps path and port
  (1...65535), rejects ftp/file/ssh/whitespace/empty/userinfo/malformed IPv6.
- `apiBaseURL`: `github.com`/`www.github.com` with no port and empty path →
  `https://api.github.com`; any other GitHub base → `<base>/api/v3`; GitLab →
  `<base>/api/v4` (plain http and self-hosted paths preserved).
- `GitHostStore`: `opencode.git.hosts.v1` and `opencode.git.active.v1`; tolerant
  decode; upsert keyed by provider + normalized base URL keeping the id;
  remove with active fallback; no token/`apiKey` key in stored JSON.
- `GitAPIClient.check`: `GET <apiBase>/user`, 20 s timeout; GitHub headers
  (`Accept: application/vnd.github+json`, `Authorization: Bearer <token>`,
  `X-GitHub-Api-Version: 2022-11-28`, `User-Agent: QuackCode`); GitLab headers
  (`Accept: application/json`, `PRIVATE-TOKEN: <token>`); 401/403 →
  `.unauthorized`, 403 with `RateLimit-Remaining`/`X-RateLimit-Remaining: 0` and
  429 → `.rateLimited(reset:)`, 404 → `.notFound`, other non-2xx →
  `.server(code, detail)` with the body sanitized (token redacted as `***`,
  whitespace collapsed, ≤ 200 characters), invalid host → `.invalidURL`
  without a request, transport failure → `.unreachable`, bad JSON/account →
  `.malformed`, cancellation → `.cancelled`.
- Keychain account `git-<uuid>`; token saved on add (under the upserted id),
  deleted on remove and never present in `@Published` state or stored JSON.
- UI: Settings *Servidores Git / Git servers* after *Modelos locales* with saved
  rows (name, provider, host, `@account` or `sin comprobar`/error, combined
  VoiceOver label, ghost *Comprobar*, context-menu *Olvidar servidor Git*) and
  *Añadir servidor Git*; `GitHostSheet` with segmented provider picker, name,
  base URL, 12 pt `SecureField` token, http+token warning, Keychain note,
  *Comprobar* with `ProgressView`, success/error line, *Añadir* enabled only
  after a matching successful check (provider + normalized base URL + token;
  changing any of them invalidates it), 44 pt close and canvas background.
- SelfCheck: `Git: direcciones y /user por proveedor` / `Git: addresses and
  /user per provider` (URL normalization + `/user` fixture parse through
  `Data(...utf8)`), mirrored in Apple-only `SelfCheckTests.testGitCheckIsPresentAndPasses`.

Tests added (Linux lane): `GitHostURLTests` (8 methods), `GitHostStoreTests` (7),
`GitAPIClientTests` (10), `GitSourceTests` (7); Apple-only `SelfCheckTests`
gains `testGitCheckIsPresentAndPasses`.

Verification evidence (Linux, Swift 6.4.4, 2026-12-22):

- Baseline before Sprint 1: `swift test` → `Executed 567 tests, with 0 failures`.
- Final `swift test`: exit 0, `Executed 599 tests, with 0 failures` (567
  baseline + 32 new: `GitHostURLTests` 8, `GitHostStoreTests` 7,
  `GitAPIClientTests` 10, `GitSourceTests` 7). `AppStoreReadinessSourceTests`
  passed (9 tests, 0 failures).
- `swift build`: exit 0, "Build complete"; no warnings in the new or changed
  core files (only pre-existing `PermissionAlertsTests.swift` warnings remain).
- `swiftc -frontend -parse` on every changed/new Swift file: `Parsed 13 files,
  0 failures` (`GitModels`, `GitHostStore`, `GitAPIClient`, `AppModel+Git`,
  `GitHostSheet`, `AppModel`, `SettingsView`, `SelfCheck`, `SelfCheckTests`,
  `GitHostURLTests`, `GitHostStoreTests`, `GitAPIClientTests`, `GitSourceTests`).
- `git var GIT_AUTHOR_IDENT`: failed (exit 128, `Author identity unknown`); no
  identity was fabricated or overridden. Commit outcome: **commit blocked:
  identity missing** — the frozen Sprint 1 changes are left uncommitted in the
  working tree (`feat/multi-harness` HEAD stays `2dbb170`).
- `git status --porcelain`: only the 15 frozen Sprint 1 files (5 modified:
  `Package.swift`, `QuackCode/Store/AppModel.swift`,
  `QuackCode/Support/SelfCheck.swift`, `QuackCode/Views/SettingsView.swift`,
  `Tests/QuackCodeCoreTests/SelfCheckTests.swift`; 10 new:
  `QuackCode/Models/GitModels.swift`, `QuackCode/Models/GitHostStore.swift`,
  `QuackCode/Networking/GitAPIClient.swift`,
  `QuackCode/Store/AppModel+Git.swift`, `QuackCode/Views/GitHostSheet.swift`,
  `Tests/QuackCodeCoreTests/GitHostURLTests.swift`,
  `Tests/QuackCodeCoreTests/GitHostStoreTests.swift`,
  `Tests/QuackCodeCoreTests/GitAPIClientTests.swift`,
  `Tests/QuackCodeCoreTests/GitSourceTests.swift`,
  `Docs/harness-and-git-cli.md`); `.opencode/` stays excluded locally.
- `git diff --stat 2dbb170`: 5 modified files, 181 insertions; plus the 10 new
  frozen files listed above (untracked). No files outside the frozen list were
  touched.

Limitations and unverified items:

- **Unverified**: live GitHub/GitLab `/user` responses and rate-limit headers,
  Xcode build and iOS rendering/VoiceOver runtime of the new section and sheet,
  and everything deferred to S2/S3 (CLI commands, console, demo host, README).
- iOS-only files (`GitHostSheet.swift`, `SettingsView.swift`, `AppModel+Git.swift`,
  `AppModel.swift`, `SelfCheck.swift`, `SelfCheckTests.swift`) are checked by
  `swiftc -frontend -parse` and source checks only on Linux.

### Sprint 2 — Git CLI engine and provider operations (F2)

Scope: pure `gh`/`glab`-style command line layer for Git operations:
tokenizer, typed command model, parser + localized help, host selection,
repo/URL normalization, pure request planner for GitHub REST v3 / GitLab API
v4, executor with injected transport, pagination, error mapping, response
parser, output formatter and in-memory demo fixtures/transport for both
providers. No console UI, `GitCLISheet`, history, `+`/Settings entry,
HelpSheet topic, README, native issue/PR screens, GraphQL/search,
clone/branch/commit/push or new dependencies were added (those remain S3 or
later). S1 QA minor residuals were not addressed in S2.

Files created (added to `coreSources` in `Package.swift`):

- `QuackCode/Support/GitCLI.swift` — `GitCLITokenizer`, `GitCLIProgram`,
  `GitCLIState`, `GitCLIStateChange`, `GitIssueListScope`,
  `GitIssueListOptions`, `GitCLIReviewEvent`, `GitCLIMergeMethod`,
  `GitCLIHelpTopic`, `GitCommand`, `GitInvocation`, `GitHostSelection`,
  `GitCLIParser`.
- `QuackCode/Models/GitCLIOutput.swift` — `GitIssue`, `GitChangeRequest`,
  `GitComment`, `GitResponseParser`, `GitOutputLine`, `GitOutputFormatter`.
- `QuackCode/Networking/GitCLIExecutor.swift` — `GitRequestRole`,
  `GitRequestStep`, `GitRequestPlan`, `GitRequestPlanner`, `GitCLIResult`,
  `GitCLIExecutor`.
- `QuackCode/Models/GitDemoFixtures.swift` — `GitDemoFixtures`,
  `GitDemoTransport`.

Files modified (frozen additive scope):

- `QuackCode/Models/GitModels.swift` — added `GitRepo`;
  `GitHostURL.parseRepoURL`, `GitHostURL.repoPath`,
  `GitHostURL.redactedRepoInput`; `GitUsageError`; new `GitError` cases
  (`usage`, `unsupportedForProvider`, `providerMismatch`, `hostMissing`,
  `tokenMissing`, `accountMissing`, `unprocessable`) and their bilingual copy.
- `QuackCode/Support/SelfCheck.swift` — new check `Git CLI: comandos, plan y
  salida` / `Git CLI: commands, plan and output` after the S1 Git check.
- `Tests/QuackCodeCoreTests/SelfCheckTests.swift` — Apple-only
  `testGitCLICheckIsPresentAndPasses()`.
- `Package.swift` — the four new pure files in `coreSources` only; zero
  `.package(`; shared `exclude` and Linux lists untouched.
- `Docs/harness-and-git-cli.md` — this section and the Sprint history bullet.

New test files: `GitCLIParserTests`, `GitRepoURLTests`,
`GitRequestPlannerTests`, `GitCLIExecutorTests`, `GitOutputFormatterTests`,
`GitDemoFixturesTests`, `GitCLISourceTests`.

Frozen decisions implemented:

- Tokenizer: whitespace splitting, kept quoted-empty tokens, single/double
  quotes, escapes (`\n`, `\t`, `\\`, `\"`, `\'`, `\x` → `x`, space), trailing
  lone `\` literal, adjacent quote concatenation, `--flag=value` single token.
- Parser: first token `gh`/`glab`, bare `help` exception (`program == nil`,
  host nil, empty hosts allowed), `gh help`/`glab help`; single flag scan with
  value flags consuming the next token unconditionally, unknown-flag rule,
  missing value vs missing required vs empty required, trimmed `--limit`
  validated 1...100 with raw error value, `--label` raw error value,
  `--assignee @me`, review exclusivity/body rules, create aliases, provider
  mismatch, host selection by name → normalized URL → displayHost.
- Repo rules: bare `owner/repo` (GitHub exactly 2 segments, GitLab `>= 2`),
  URL and `git@` forms, `.git` stripping, `percentEncodedPath` validation
  rejecting `%` segments, relative base-path stripping, normalized hostname
  comparison (port ignored), and credential-free `redactedRepoInput` (query/
  fragment dropped first, URL userinfo rebuild or `***@` fallback, whitespace
  collapse, max 120 Characters incl. `…`).
- Planner: single URL construction from `URLComponents(url: api,
  resolvingAgainstBaseURL: false)` mutating `percentEncodedPath` and ordered
  `queryItems` (port/IPv6/relative paths preserved); exact provider headers
  (token only in `Authorization`/`PRIVATE-TOKEN`); `Content-Type` only with
  bodies; plans for auth, issue list/view/create/comment/close/reopen, PR/MR
  list/view/create/comment/review/merge/close/reopen; GitLab project path
  `group%2Fsub%2Fproject`; state mapping; `Draft: ` prefix on GitLab MR create;
  GitHub `@me` from `host.account`; GitLab `@me` via executor `GET /user` →
  numeric `assignee_ids`; GitLab `request-changes` and `--method rebase`
  rejected with `unsupportedForProvider`.
- Executor: parse → help early return → token (`demo` for demo hosts without
  calling `tokenProvider`) → empty-token guard before `/user` → GitLab
  `issueCreate @me` account check via `GitAPIClient.check()` → plan → steps;
  status mapping (401/403/429 rate-limit/404/422 `.unprocessable`/server
  detail via `GitAPIClient.detail`), transport errors and post-send
  cancellation; pagination capped at 5 pages and limit, `Link rel="next"`
  same-origin only (scheme/host/effective port; cross-origin stops with no
  request), GitLab `X-Next-Page` with `currentPage` refreshed from fetched URL
  `page`; GitHub issue lists drop objects with `pull_request`; issue view
  2-step; GitLab approve + optional follow-up note; all output lines redacted
  except empty/`demo` tokens.
- Response parser: strict integral JSON numbers only (no `JSONValue.intValue`
  tolerance; strings/booleans/fractions rejected), GitLab `iid` fallback to
  `id` only when absent/null, GitLab `opened` → `open`, tolerant fields,
  optional comment id strings.
- Formatter: exact row layout, collapsed title capped at 72 (71 + `…`), `—`
  fallbacks, bilingual help with runnable `gh`/`glab` examples and no ANSI,
  view sections with labels/assignees/branches/comments (max 50), body pinned
  cap `prefix(4000)` without appended ellipsis + one muted note when longer,
  confirmations, web URLs and `error: …` line.
- Demo transport: fresh NSLock-guarded per-instance state seeded for GitHub
  `octo/demo` and GitLab `demo/app` (issues #1/#2, PRs/MRs #3/#4, comments,
  `/user` id 1), shared per-repo numbering across issues and PR/MR (first
  created item #5, second #6), provider-shaped filters (`filter`/`scope`,
  assignee/assignee_username, state including `all`, merged only with
  `--state all`), mutations create/comment/state/review/approve/note/merge
  and 404s.

Tests added (49 new Linux tests): `GitCLIParserTests` (5),
`GitRepoURLTests` (5), `GitRequestPlannerTests` (9),
`GitCLIExecutorTests` (10), `GitOutputFormatterTests` (9),
`GitDemoFixturesTests` (4), `GitCLISourceTests` (7, including the frozen-scope
guard against `2dbb170`). Apple-only `SelfCheckTests` gains
`testGitCLICheckIsPresentAndPasses`.

Verification evidence (Linux, Swift 6.4.4, 2026-12-22):

- Baseline before Sprint 2: `swift test` → `Executed 599 tests, with 0 failures`.
- Final `swift test`: exit 0, `Executed 648 tests, with 0 failures` (599
  baseline + 49 new). `ChangedSwiftParseTests` and
  `AppStoreReadinessSourceTests` (9 tests) pass.
- `swift build`: exit 0, "Build complete"; no warnings in the new or changed
  core files (only pre-existing `PermissionAlertsTests.swift` warnings remain
  in the test target).
- `swiftc -frontend -parse` on the 15 Sprint 2 Swift files (`Package.swift`,
  6 production files `GitCLI`, `GitCLIOutput`, `GitCLIExecutor`,
  `GitDemoFixtures`, `GitModels`, `SelfCheck`, and 8 test files `SelfCheckTests`
  plus the 7 new test files): `Parsed 15 files, 0 failures`.
- `git status --porcelain` / `git diff --stat 2dbb170`: only the frozen S1+S2
  files — 5 modified tracked files (`Package.swift`,
  `QuackCode/Store/AppModel.swift`, `QuackCode/Support/SelfCheck.swift`,
  `QuackCode/Views/SettingsView.swift`,
  `Tests/QuackCodeCoreTests/SelfCheckTests.swift`; 243 insertions) and 21 new
  untracked files (10 S1 + 11 S2: the four new core files, seven new test files,
  and `Docs/harness-and-git-cli.md`). No files outside the frozen lists were
  touched; `.opencode/` stays excluded locally.
- S2 files are **uncommitted at owner request** (owner commits and pushes
  later; no identity or commit attempt was made in S2).

Limitations and unverified items:

- **Unverified**: live GitHub/GitLab API behavior (including GitLab `/user`
  numeric id + `assignee_ids`, notes/approve shapes and `Link` pagination
  headers); requests are exercised only through injected stub and demo
  transports. Xcode/iOS build and rendering are not applicable on Linux.
- S3 work is not started: CLI console/`GitCLISheet`, history, demo host wiring
  in the app, Settings/`+` entry, HelpSheet topic and README were not touched.

### Sprint 3 — Git CLI console UI, demo host, Help/docs (F3)

Scope: terminal-like in-app Git CLI console (F3) with saved/demo host selection,
persisted command history, `+` and Settings entry points, a provider-specific
demo host, HelpSheet topic 14, README Git documentation and a SelfCheck for
history/demo host. S2's pure parser, planner, executor, formatter and
`GitDemoTransport` are reused unchanged; no native issue/PR list screens,
Markdown bodies, link opening, CLI harness connections, questions or completion
notifications were added.

Files created:
- `QuackCode/Models/GitCLIHistory.swift` — pure `GitCLIHistory` helper for
  `opencode.git.history.v1` (newest first, trim, consecutive dedupe, max 50,
  recent 5).
- `QuackCode/Views/GitCLISheet.swift` — app-only console sheet.
- `Tests/QuackCodeCoreTests/GitCLIHistoryTests.swift` (2 methods).
- `Tests/QuackCodeCoreTests/GitCLIViewSourceTests.swift` (5 methods).

Files modified:
- `QuackCode/Store/AppModel.swift` — `@Published gitConsoleHostID` and
  in-memory `gitDemoTransports` cache.
- `QuackCode/Store/AppModel+Git.swift` — `gitTokens(for:)`,
  `gitDemoTransport(for:)`, `gitTransport(for:)`, `addDemoGitHost(provider:)`,
  demo cleanup on `removeGitHost`, real-host cleanup on `addGitHost`, demo guard
  in `refreshGitHost`.
- `QuackCode/Views/GitHostSheet.swift` — *Probar con servidor de ejemplo / Try
  the demo server* action using the selected provider, no token/check.
- `QuackCode/Views/RootView.swift` — `@State showGitCLI`, `GitCLISheet` sheet,
  `openGitCLI(hostID:)`, `onGitCLI` in both `TabStripView` instances,
  `SettingsView` callback.
- `QuackCode/Views/TabStripView.swift` — `onGitCLI` after `onHarnessBoard` in
  `TabStripView`/`NewTabMenu` and the **GitLab / GitHub CLI** menu entry.
- `QuackCode/Views/SettingsView.swift` — host row tap opens the console for
  that host, `Demo` badge, demo status copy, Check hidden for demo hosts.
- `QuackCode/Views/HelpSheet.swift` — topic 14 in both languages.
- `README.md` — `### GitLab and GitHub CLI`, `+`/Settings bullets and Known
  limitations bullet.
- `QuackCode/Support/SelfCheck.swift` — `Git CLI: historial y host de ejemplo` /
  `Git CLI: history and sample host` check.
- `Package.swift` — `Models/GitCLIHistory.swift` in `coreSources`;
  `Views/GitCLISheet.swift` in shared `exclude`; Linux lists unchanged; zero
  `.package(`.
- Tests: `SelfCheckTests` (Apple-only
  `testGitCLIConsoleCheckIsPresentAndPasses`), `GitDemoFixturesTests`
  (`testDemoHostIDIdentityAndFreshState`), `GitCLISourceTests` (history
  architecture, logging/banned-token check, frozen S1+S2+S3 scope lists),
  `SessionChatSourceTests` (stale id-14 assertion updated).

Frozen decisions implemented:
- Console (`git.cli.sheet`): NavigationStack, canvas background, 44 pt close,
  host eyebrow/selector with multi-host menu (static no-host `Sin servidor` /
  `No server` + `Añade un servidor Git` / `Add a Git server`), provider/account
  (`Demo`/`@login`/`sin comprobar`), transcript with `GitOutputLine` style
  mapping via `OCTheme` only (mono 11–12, plain/heading/muted/success/error/
  link), `Spacer` bottom anchor, copy transcript (`git.cli.copy`, disabled when
  empty or busy), initial `GitOutputFormatter.help(nil)` banner, quick actions
  `Asignados`/`Assigned` (`gh`/`glab issue list` by host provider) and
  `Ayuda`/`Help` (local `help`), history recent row (`git.cli.recent` container
  + `git.cli.recent.<n>`), single-line input (`git.cli.input`, Return runs),
  44 pt Run (`git.cli.run`), busy `ProgressView` (`git.cli.progress`) and
  disabled states; `clear` local clears transcript (not recorded), `help`
  local prints formatter help (recorded), other commands echo `› ` + command
  and run via `GitCLIExecutor` with transport resolved from the parsed target
  host, token map from `model.gitTokens(for:)` (Keychain only for real hosts;
  demo uses cached `GitDemoTransport` and executor's `demo` token); inline
  `.error` lines, no alerts, no direct Keychain/token access in the view.
- Empty state (`git.cli.empty`) offers `Añadir servidor Git` (`git.cli.addHost`)
  opening nested `GitHostSheet`; `onDismiss` resyncs host selection.
- Entry points: both `+` menus carry `GitLab / GitHub CLI`; RootView owns the
  sheet; Settings info row (`git.server.open`, plain button with 44 pt label)
  opens the console for that host while the Check button remains separate;
  `onGitCLI`/`onOpenGitCLI` memberwise order frozen.
- Demo host: `addDemoGitHost` reuses an existing demo host for the provider or
  appends `GitDemoFixtures.host(provider:)` (no `upsert`, no token save; deletes
  any token entry), makes it active; `gitDemoTransports` caches one
  `GitDemoTransport` per host id; `removeGitHost` drops cache and console host;
  real `addGitHost` clears a stale demo cache; `refreshGitHost` is a no-op for
  demo.
- Help/README/docs: HelpSheet topic 14 (`GitLab y GitHub desde la app` /
  `GitLab and GitHub from the app`) covers hosts, `/user`, Keychain tokens,
  demo, console commands, history, `help`/`clear`, GitLab request-changes/
  rebase limitation and no OAuth; README documents hosts, tokens, base URLs,
  demo, console, history key `opencode.git.history.v1`, examples and
  limitations; research matrix corrected to S11/F11, S12/F12, S13/F13 and
  `push notifications (APNs)` out.

Tests added/changed: `GitCLIHistoryTests` (2), `GitCLIViewSourceTests` (5),
`GitDemoFixturesTests` +1 (now 5); `SelfCheckTests` +1 Apple-only;
`GitCLISourceTests`, `SessionChatSourceTests` updated for superseded S2
assertions and S1+S2+S3 scope. All prior tests remain intact.

Verification evidence (Linux, Swift 6.4.4, 2026-12-22):
- Baseline before Sprint 3: `swift test` → `Executed 648 tests, with 0 failures`.
- Final `swift test`: exit 0, `Executed 656 tests, with 0 failures` (648
  baseline + 8 new Linux tests: `GitCLIHistoryTests` 2, `GitCLIViewSourceTests`
  5, `GitDemoFixturesTests` +1). `ChangedSwiftParseTests` and
  `AppStoreReadinessSourceTests` pass; `SelfCheckTests` is Apple-only.
- `swift build`: exit 0, "Build complete"; zero warnings in new/changed core
  files (only pre-existing `PermissionAlertsTests.swift` warnings remain in the
  test target).
- `swiftc -frontend -parse` on the 17 S3-touched Swift files (`Package.swift`,
  `GitCLIHistory`, `GitCLISheet`, `AppModel`, `AppModel+Git`, `SettingsView`,
  `GitHostSheet`, `RootView`, `TabStripView`, `HelpSheet`, `SelfCheck`,
  `SelfCheckTests`, `SessionChatSourceTests`, `GitDemoFixturesTests`,
  `GitCLISourceTests`, `GitCLIHistoryTests`, `GitCLIViewSourceTests`):
  `Parsed 17 files, 0 failures`.
- `git status --porcelain` / `git diff --stat 2dbb170`: only frozen S1+S2+S3
  files — 10 modified tracked files (`Package.swift`,
  `QuackCode/Store/AppModel.swift`, `QuackCode/Support/SelfCheck.swift`,
  `QuackCode/Views/HelpSheet.swift`, `QuackCode/Views/RootView.swift`,
  `QuackCode/Views/SettingsView.swift`, `QuackCode/Views/TabStripView.swift`,
  `README.md`, `Tests/QuackCodeCoreTests/SelfCheckTests.swift`,
  `Tests/QuackCodeCoreTests/SessionChatSourceTests.swift`; 398 insertions,
  6 deletions) and 25 new untracked files (10 S1 + 11 S2 + 4 S3: `GitCLIHistory`,
  `GitCLISheet`, `GitCLIHistoryTests`, `GitCLIViewSourceTests`). No files outside
  the frozen lists were touched; `.opencode/` stays excluded locally.
- S3 changes are **uncommitted at owner request** (owner commits and pushes
  later; no identity or commit attempt was made in S3).

Limitations and unverified items:
- **Unverified**: live GitHub/GitLab API behavior, token Keychain reads and
  iOS/Xcode build, rendering, VoiceOver and tap-target runtime cannot be
  verified on Linux; console UI, AppModel, RootView, SettingsView and HelpSheet
  are source-checked and syntax-parsed only.
- S4 CLI harness connections were not started in S3; S3 did not address S1/S2 QA
  minor residuals. Rendered appearance remains unverified here.

### Sprint 4 — Harness connections, shell runner and check (F4)

Scope: CLI harness connections for Claude Code, Codex and Antigravity saved in
Settings and the add/manage sheet, check-before-add over SSH (SwiftNIO-SSH) or
the `/demo` connection, shell quoting, script building, sentinel framing and
check parsing. No harness chat, adapter config/sessions/runs (S5+), interactive
questions (S8), permission-prompt UI, bypass flags, `+` conversation entries or
new dependencies were added.

Files created:
- `QuackCode/Models/HarnessConnection.swift` — pure `HarnessKind` CLI cases
  and capabilities (`claude`/`codex`/`agy`, postures, config sources),
  `HarnessPosture`, `HarnessConnection` (`keychainAccount` `harness-<uuid>`,
  `displayName`, `sshProfile`), `HarnessConnectionError`, `HarnessConnection.validate`,
  `HarnessConnectionStore` (`opencode.harness.connections.v1`), `HarnessCheckResult`,
  `HarnessCheckFailure`, `HarnessCheckKey` fields.
- `QuackCode/Models/HarnessScript.swift` — `ShellQuote.single`, 8-line
  `HarnessCommandBuilder.check`, `CommandOutputFramer` (4 MB + 64-byte marker
  reserve, buffering until a complete sentinel, S5+ streaming note),
  `HarnessCheckParser`, `HarnessCommandRequest` (in-memory `password`),
  `HarnessCommandTransport`/`HarnessCommandEvent`, `HarnessRunError`.
- `QuackCode/Support/HarnessDemoFixtures.swift` — demo connections/check
  results and `DemoHarnessTransport` (`DIR_OK`, `CMD /demo/<cmd>`, `VERSION demo`,
  exit 0) without SSH or Keychain.
- `QuackCode/Networking/SSHCommandRunner.swift` — app-only SwiftNIO-SSH
  `HarnessCommandTransport` mirroring `SSHConnection.swift` (password auth,
  host key accepted automatically, shell request, framer, timeout, `.cancelled`),
  syntax/source-checked only on Linux.
- `QuackCode/Store/AppModel+Harness.swift` — `harnessPassword(for:)`,
  `harnessTransport(for:)`, `checkHarnessConnection`, `addHarnessConnection`,
  `removeHarnessConnection` (Keychain/`harness-<uuid>`, check-before-add,
  demo skips SSH/Keychain).
- `QuackCode/Views/HarnessConnectionsSheet.swift` — app-only sheet and
  reusable `HarnessConnectionRow`.
- Tests: `ShellQuoteTests` (3), `HarnessCommandBuilderTests` (4),
  `CommandOutputFramerTests` (6), `HarnessConnectionStoreTests` (3),
  `HarnessConnectionValidationTests` (4), `HarnessSourceTests` (6).

Files modified:
- `QuackCode/Models/HarnessBoard.swift` — `HarnessKind` CLI cases
  `.claudeCode`, `.codex`, `.antigravity`.
- `QuackCode/Support/RelayEngine.swift` — exhaustive `HandoffSource` switch adds
  `case .claudeCode, .codex, .antigravity:` returning `false`.
- `QuackCode/Store/AppModel.swift` — `@Published harnessConnections`,
  `harnessCheckResults`, `harnessErrors`; loads the connection store at init.
- `QuackCode/Views/SettingsView.swift` — **Arneses CLI / CLI harnesses** section
  after SSH servers, rows via `HarnessConnectionRow`, **Añadir conexión / Add
  connection** (`harness.connections.add`), sheet presentation.
- `QuackCode/Views/RootView.swift` — `@State showHarnessConnections`, sheet,
  `onHarnesses` in both `TabStripView` instances after `onGitCLI`.
- `QuackCode/Views/TabStripView.swift` — `onHarnesses` in `TabStripView` and
  `NewTabMenu` after `onGitCLI`, **Arneses CLI / CLI harnesses** `hammer` entry.
- `QuackCode/Support/SelfCheck.swift` — `Arneses: comillas, framer y validación` /
  `Harnesses: quoting, framer and validation` sync check.
- `README.md` — `### Arneses CLI / CLI harnesses`, `+`/Settings bullets,
  Known limitations bullet.
- `Package.swift` — 3 pure files in `coreSources`, 3 app-only files in shared
  `exclude`; zero `.package(`.
- Tests: `SelfCheckTests` (Apple-only `testHarnessCheckIsPresentAndPasses`),
  `GitCLISourceTests` (frozen S1–S4 scope: 12 modified tracked / 37 untracked).

Frozen decisions implemented:
- Connections: `HarnessConnection.validate` trims/normalizes and rejects
  unsupported kinds, empty/invalid host or user, port outside 1–65535, relative
  or control-character directory, command/model with whitespace or shell
  metacharacters; demo validation skips SSH parsing first and fills `demo`/`/demo`
  / default command; `HarnessConnectionStore` filters non-CLI kinds, tolerates
  missing keys and drops corrupt JSON; JSON never stores passwords.
- Shell/framer/parser: `ShellQuote.single` wraps in single quotes and escapes
  `'` as `'\''`; check script is the fixed 8-line literal, always prints
  `__QC_DONE_<nonce> <exitCode>` last, `makeNonce` is 16 lowercase hex (UUID
  hyphens stripped); framer emits only after a complete sentinel line, strips one
  preceding `\r\n`/`\n`, caps at `maxPayloadBytes` (4 MB) + `markerReserveBytes`
  (64), preserves wrong-nonce/malformed lines, `finish()` returns
  `.missingSentinel`/`.truncated`, and buffers until sentinel in S4 (S5+
  streaming may add an incremental frame API without changing this contract);
  parser reads `DIR_OK`/`DIR_MISSING`, `CMD`, `VERSION`, `exitCode`, reporting
  directory/command/execution failures in order.
- Runner/AppModel: `HarnessCommandRequest.password` stays in memory and is
  passed as `connection.isDemo ? "" : password`; `checkHarnessConnection` builds
  `let transport = harnessTransport(for: connection)` then `transport.run(request:)`,
  parser failures return `.success(result)` with `result.failure`, transport
  errors map to `HarnessRunError`; add requires a matching successful check key,
  saves only metadata and the Keychain password, skips Keychain for demo, and
  removal deletes Keychain/store/result/error entries; `canAdd` guards optional
  `lastResult`; sheet async check result is applied only when `currentKey == key`.
- UI: Settings section after **Servidores SSH** and before the active/new
  server ternary; sheet identifiers `harness.connection.sheet/kind/name/host/port/user/password/directory/command/model/posture/check/add/demo`;
  `modelText` state (not `model`), `ForEach(... id: \.self)`, `resetForm()`
  after Add, inline `validationMessage` returning `error.message`, password
  `SecureField`, demo toggle skips SSH fields, 44 pt close/forget buttons,
  row accessibility on `infoContent` only (`forgetButton` separate), glyph
  priority error before version before `circle`, bilingual copy, `OCTheme` only
  (mono 10–12, no hard-coded colors/shadows), no logging.
- README/docs: S4 section, bullets, Known limitations and this evaluation.

Tests added/changed: `ShellQuoteTests` (3), `HarnessCommandBuilderTests` (4),
`CommandOutputFramerTests` (6), `HarnessConnectionStoreTests` (3),
`HarnessConnectionValidationTests` (4), `HarnessSourceTests` (6);
`SelfCheckTests` +1 Apple-only; `GitCLISourceTests` scope lists updated for
S1–S4. All prior tests remain intact.

Verification evidence (Linux, Swift 6.4.4, 2026-12-22):
- Baseline before Sprint 4: `swift test` → `Executed 656 tests, with 0 failures`.
- Final `swift test`: exit 0, `Executed 682 tests, with 0 failures` (656
  baseline + 26 new Linux tests: `ShellQuoteTests` 3,
  `HarnessCommandBuilderTests` 4, `CommandOutputFramerTests` 6,
  `HarnessConnectionStoreTests` 3, `HarnessConnectionValidationTests` 4,
  `HarnessSourceTests` 6). `ChangedSwiftParseTests`,
  `AppStoreReadinessSourceTests` and `GitCLISourceTests` pass; `SelfCheckTests`
  is Apple-only.
- `swift build`: exit 0, "Build complete"; zero warnings in new/changed core
  files (only pre-existing `PermissionAlertsTests.swift` warnings remain in the
  test target).
- `swiftc -frontend -parse` on the 22 S4-touched Swift files (`Package.swift`,
  `HarnessBoard`, `RelayEngine`, `HarnessConnection`, `HarnessScript`,
  `HarnessDemoFixtures`, `SSHCommandRunner`, `AppModel`, `AppModel+Harness`,
  `HarnessConnectionsSheet`, `SettingsView`, `RootView`, `TabStripView`,
  `SelfCheck`, `SelfCheckTests`, `GitCLISourceTests`, `ShellQuoteTests`,
  `HarnessCommandBuilderTests`, `CommandOutputFramerTests`,
  `HarnessConnectionStoreTests`, `HarnessConnectionValidationTests`,
  `HarnessSourceTests`): exit 0, `Parsed 22 files, 0 failures`.
- `RelayEngine.swift` keeps exhaustive `HandoffSource` matching for the new CLI
  cases (`RelayEngineTests`/`RelaySourceTests` pass).
- `git status --porcelain` / `git diff --stat 2dbb170`: only frozen S1–S4 files —
  12 modified tracked files (`Package.swift`, `QuackCode/Models/HarnessBoard.swift`,
  `QuackCode/Store/AppModel.swift`, `QuackCode/Support/RelayEngine.swift`,
  `QuackCode/Support/SelfCheck.swift`, `QuackCode/Views/HelpSheet.swift`,
  `QuackCode/Views/RootView.swift`, `QuackCode/Views/SettingsView.swift`,
  `QuackCode/Views/TabStripView.swift`, `README.md`,
  `Tests/QuackCodeCoreTests/SelfCheckTests.swift`,
  `Tests/QuackCodeCoreTests/SessionChatSourceTests.swift`; 12 files changed,
  552 insertions(+), 6 deletions(-)) and 37 untracked files (25 S1–S3 + 12 S4:
  `HarnessConnection`, `HarnessScript`, `HarnessDemoFixtures`,
  `SSHCommandRunner`, `AppModel+Harness`, `HarnessConnectionsSheet`,
  `ShellQuoteTests`, `HarnessCommandBuilderTests`, `CommandOutputFramerTests`,
  `HarnessConnectionStoreTests`, `HarnessConnectionValidationTests`,
  `HarnessSourceTests`). No files outside the frozen lists were touched;
  `.opencode/` stays excluded locally.
- S4 changes are **uncommitted at owner request** (owner commits and pushes
  later; no identity or commit attempt was made in S4).

Limitations and unverified items:
- **Unverified**: SwiftNIO-SSH runner compilation/execution, live SSH/host key
  handling, Keychain reads/writes and iOS/Xcode build, rendering, VoiceOver and
  tap-target runtime cannot be verified on Linux; `SSHCommandRunner`,
  `AppModel+Harness`, `HarnessConnectionsSheet` and the Settings/Root/Tab UI are
  source-checked and syntax-parsed only.
- S5+ adapters/sessions/runs, S8 interactive questions, permission prompts and
  bypass flags are not started; S4 only saves and checks connections. Prior
  S1–S3 QA minor residuals remain out of S4 scope.

### Sprint 5 — Claude Code adapter and harness chat (F5)

Scope: Claude Code on top of S4 — discovered config inventory, native JSONL
sessions/transcript parsing, safe one-shot/resume command builder with `--`
end-of-options, incremental `stream-json` decoding, persistent app conversations,
a `.harness` chat tab/pane, connection detail sheet, deterministic demo and
SelfCheck/Help/README. No Codex/Antigravity adapter (S6/S7), interactive
questions or control channel (S8), completion notifications/relay (S11), board
integration (S12), hooks/MCP writes, account config reads or cost display.

Files created:
- `QuackCode/Models/ClaudeHarness.swift` — limits, config records/script/parsers,
  session list/read scripts and parser, `ClaudeToolSummary`,
  `ClaudeHarnessCommandBuilder`, `ClaudeStreamDecoder`.
- `QuackCode/Models/HarnessChatModels.swift` — message/role/kind (Codable),
  `HarnessTokenUsage`, `HarnessStreamEvent`, `HarnessSessionSummary`,
  `HarnessTranscript`, `HarnessConversation`, `HarnessConversationStore`
  (`opencode.harness.conversations.v1`, max 30 newest first), `HarnessChatFailure`
  and pure `HarnessChatEngine`.
- `QuackCode/Chat/HarnessChatSessionModel.swift` — app-only send/stop lifecycle
  around the engine, transport/decoder wiring, single terminal transition.
- `QuackCode/Chat/HarnessChatPane.swift` — header, transcript rows, live row,
  empty state, failure banner and composer.
- `QuackCode/Views/HarnessConnectionDetailSheet.swift` — detail sheet with config
  inventory, native sessions and New conversation.
- Tests: `ClaudeHarnessConfigTests.swift` (6), `ClaudeTranscriptTests.swift` (4),
  `ClaudeStreamDecoderTests.swift` (7), `ClaudeHarnessCommandTests.swift` (5),
  `HarnessChatModelTests.swift` (6), `HarnessDemoTests.swift` (4),
  `HarnessChatSourceTests.swift` (7).

Files modified:
- `QuackCode/Models/Tab.swift` — `.harness(conversationID:connectionID:)`,
  `TabKind.harness` (`Arnés`/`Harness`, `hammer`), helpers and Codable.
- `QuackCode/Models/HarnessScript.swift` — incremental streaming
  `CommandOutputFramer(streaming:)` (S4 buffered default preserved),
  `isTruncated`, `HarnessCommandRequest.streaming`, `HarnessRunError`
  `.unsupportedKind`/`.commandFailed(Int)`.
- `QuackCode/Networking/SSHCommandRunner.swift` — framer gets
  `streaming: request.streaming`.
- `QuackCode/Support/HarnessDemoFixtures.swift` — Claude config/session/read/run
  fixtures and first-line exact marker dispatch; S4 check payload preserved.
- `QuackCode/Store/AppModel.swift` + `Store/AppModel+Harness.swift` — conversation/
  chat/config/session published state, `.harness` tab switches, new/open/focus,
  native-session seeding, config/sessions/read discovery, connection cleanup.
- `QuackCode/Views/RootView.swift`, `SettingsView.swift`,
  `HarnessConnectionsSheet.swift` — `.harness` pane and detail sheet entry points
  (`HarnessConnectionRow.onOpen`).
- `Package.swift` — pure files in `coreSources`, app-only files in shared
  `exclude`; Linux lists unchanged; zero `.package(`.
- `QuackCode/Support/SelfCheck.swift`, `Tests/QuackCodeCoreTests/SelfCheckTests.swift`,
  `QuackCode/Views/HelpSheet.swift` (topic 15 "Claude Code"), `README.md`,
  `Tests/QuackCodeCoreTests/TabTests.swift`,
  `Tests/QuackCodeCoreTests/CommandOutputFramerTests.swift` (+2 streaming tests),
  `Tests/QuackCodeCoreTests/GitCLISourceTests.swift` (frozen scope 14/49).

Frozen decisions implemented:
- Config: bounded project/user reads (64 KB per file, 256 KB total, 50 agents,
  never `~/.claude.json`); records `CONFIG_FILE`/`CONFIG_END`/`CONFIG_USER_AGENT`;
  hook event counts, MCP names/types only (no env/headers/secrets), agent
  frontmatter/fallbacks, instructions byte size; caps truncate per record and
  stop parsing past total budget.
- Sessions: discovery lists up to 200 newest JSONL paths and previews the newest
  30 (64 KB each); summary uses first main `sessionId`, skips sidechain for
  id/cwd/timestamps, title cap 60 (59 + `…`); transcript keeps 200 messages /
  512 KB with `truncated`, excludes sidechain, ignores tool_result, attaches
  assistant usage to the first emitted message; tool summary priority keys/cap 80.
- Commands: exact 3-line `# qc:claude-run` script with quoted dir/command and
  optional `--model`/`--resume`, always `--permission-mode plan|acceptEdits`,
  `--` end-of-options before the single-quoted prompt (assumed CLI behavior,
  `end-of-options`/`no live binary` noted honestly; option-injection test proves
  flag-shaped prompts stay positional). Never bypass flags, `--allowedTools` or
  `--continue`. Timeouts: config/sessions/read 20 s; chat run `timeout: nil`,
  `streaming: true`.
- Decoder: NDJSON across chunk splits/CRLF/UTF-8 boundaries, tolerant malformed/
  unknown record skipping, init slot only consumed by valid session id, streamed
  final-text dedupe, tool/usage events, error result/subtype/non-zero/empty
  stream handling, `finish` decodes buffered trailing line into events before
  cancelled/exit/missing-result suffix.
- Chat model: Codable tolerant shapes, terminal-once engine, stop keeps partial
  answer with cancelled status, title 48-char prefix, failure copy bilingual with
  resultError 200-char prefix; session model init sets `.missingConnection` when
  connection is nil; conversation store never stores passwords.
- UI: pane composer follows `ComposerKeyPolicy` (`submitLabel(.return)`, no
  `.onSubmit`, arrow sends), `harness.chat`/`harness.chat.send`/`harness.chat.stop`
  identifiers, tool/notice rows, live `Trabajando…` fallback, stopped/cancelled
  status, theme-only 10 pt floor/44 pt targets; detail sheet identifiers
  `harness.connection.detail`/`harness.connection.newChat`/`harness.sessions`,
  `openingSessionID` state, both combine+label accessibility; Settings/sheet row
  open wiring.
- Demo: `DemoHarnessTransport` matches only exact first-line markers for Claude
  Code; check fallback unchanged; deterministic config/session/read/stream
  fixtures parsed/decoded through the same core path.
- SelfCheck Claude check (config/stream/command), Help topic 15, README Claude
  section/bullets/Known limitations, Package registration.

Tests added/changed: `ClaudeHarnessConfigTests` (6), `ClaudeTranscriptTests` (4),
`ClaudeStreamDecoderTests` (7), `ClaudeHarnessCommandTests` (5),
`HarnessChatModelTests` (6), `HarnessDemoTests` (4), `HarnessChatSourceTests` (7),
`CommandOutputFramerTests` +2, `TabTests` +1; `SelfCheckTests` +1 Apple-only;
`GitCLISourceTests` scope lists updated for S1–S5. All prior tests remain intact.

Verification evidence (Linux, Swift 6.4.4, 2026-12-22):
- Baseline before Sprint 5: `swift test` → `Executed 682 tests, with 0 failures`.
- Final `swift test`: exit 0, `Executed 724 tests, with 0 failures` (682
  baseline + 42 new Linux tests: `ClaudeHarnessConfigTests` 6,
  `ClaudeTranscriptTests` 4, `ClaudeStreamDecoderTests` 7,
  `ClaudeHarnessCommandTests` 5, `HarnessChatModelTests` 6, `HarnessDemoTests` 4,
  `HarnessChatSourceTests` 7, `CommandOutputFramerTests` +2, `TabTests` +1).
  `ChangedSwiftParseTests`, `AppStoreReadinessSourceTests` and
  `HarnessChatSourceTests` pass; `SelfCheckTests` is Apple-only.
- `swift build`: exit 0, "Build complete"; 0 warnings.
- `swiftc -frontend -parse` on the 28 S5-touched Swift files (`Package.swift`,
  `Tab`, `HarnessScript`, `HarnessChatModels`, `ClaudeHarness`,
  `HarnessDemoFixtures`, `SSHCommandRunner`, `AppModel`, `AppModel+Harness`,
  `HarnessChatSessionModel`, `HarnessChatPane`, `HarnessConnectionDetailSheet`,
  `HarnessConnectionsSheet`, `SettingsView`, `RootView`, `SelfCheck`, `HelpSheet`,
  `SelfCheckTests`, `TabTests`, `CommandOutputFramerTests`, `GitCLISourceTests`,
  `ClaudeHarnessConfigTests`, `ClaudeTranscriptTests`,
  `ClaudeStreamDecoderTests`, `ClaudeHarnessCommandTests`,
  `HarnessChatModelTests`, `HarnessDemoTests`, `HarnessChatSourceTests`): exit 0,
  `Parsed 28 files, 0 failures`.
- `git status --porcelain` / `git diff --stat 2dbb170`: only frozen S1–S5 files —
  14 modified tracked files (`Package.swift`, `QuackCode/Models/HarnessBoard.swift`,
  `QuackCode/Models/Tab.swift`, `QuackCode/Store/AppModel.swift`,
  `QuackCode/Support/RelayEngine.swift`, `QuackCode/Support/SelfCheck.swift`,
  `QuackCode/Views/HelpSheet.swift`, `QuackCode/Views/RootView.swift`,
  `QuackCode/Views/SettingsView.swift`, `QuackCode/Views/TabStripView.swift`,
  `README.md`, `Tests/QuackCodeCoreTests/SelfCheckTests.swift`,
  `Tests/QuackCodeCoreTests/SessionChatSourceTests.swift`,
  `Tests/QuackCodeCoreTests/TabTests.swift`; 14 files changed, 777 insertions(+),
  6 deletions(-)) and 49 untracked files (25 S1–S3 + 12 S4 + 12 S5:
  `ClaudeHarness`, `HarnessChatModels`, `HarnessChatSessionModel`,
  `HarnessChatPane`, `HarnessConnectionDetailSheet`, `ClaudeHarnessConfigTests`,
  `ClaudeTranscriptTests`, `ClaudeStreamDecoderTests`,
  `ClaudeHarnessCommandTests`, `HarnessChatModelTests`, `HarnessDemoTests`,
  `HarnessChatSourceTests`). No files outside the frozen lists were touched;
  `.opencode/` stays excluded locally.
- S5 changes are **uncommitted at owner request** (owner commits and pushes
  later; no identity or commit attempt was made in S5).

Limitations and unverified items:
- **Unverified**: Xcode/iOS typecheck/build of SwiftUI views, `AppModel`
  extensions, `HarnessChatSessionModel`, `HarnessChatPane`,
  `HarnessConnectionDetailSheet` and NIOSSH runner; rendered appearance,
  VoiceOver, tap targets and Keychain runtime; real SSH and live Claude Code CLI
  (`-p`, `--include-partial-messages`, `--resume`, and the assumed `--`
  end-of-options acceptance — **no live binary** available; config/sessions
  paths and JSONL shapes beyond fixtures). Those files are source-checked and
  syntax-parsed only on Linux.
- S5 adds Claude Code only: Codex/Antigravity adapters arrive in S6/S7,
  interactive questions/permissions in S8, completion notifications in S11 and
  board integration/docs close-out in S12/S13; no hooks/MCP writes, no account
  config reads, no cost display, no relays/handoff.

### Sprint 6 — Codex adapter and harness chat parity (F6)

Scope: Codex on top of the S5 harness chat/detail infrastructure — config
inventory (`~/.codex/config.toml` via `${CODEX_HOME:-$HOME/.codex}`,
`<dir>/.codex/config.toml`, AGENTS.md, `.agents/skills`/`~/.agents/skills`),
native rollout JSONL sessions/transcripts, safe `codex exec --json` one-shot and
`resume` scripts, chunk-safe stream decoder, shared chat/tab/detail parity,
deterministic demo fixtures and SelfCheck/Help topic 16/README. No Codex
app-server or interactive questions (S9), completion notifications (S11),
board integration (S12) or Antigravity adapter (S7).

Files created:
- `QuackCode/Models/CodexHarness.swift` — limits, config records/script,
  TOML-subset parser and inventory, `CodexToolSummary`, rollout list/read
  scripts and parser, `CodexHarnessCommandBuilder` + `CodexPromptError`,
  `CodexStreamDecoder` and `HarnessStreamDecoderBox`.
- Tests: `CodexHarnessConfigTests.swift` (6), `CodexRolloutTests.swift` (4),
  `CodexStreamDecoderTests.swift` (7), `CodexHarnessCommandTests.swift` (5),
  `CodexSourceTests.swift` (7).

Files modified:
- `Package.swift` — `Models/CodexHarness.swift` in `coreSources` after
  `ClaudeHarness.swift`; Linux lists unchanged.
- `QuackCode/Models/HarnessChatModels.swift` — `HarnessChatFailure.invalidPrompt`
  and harness-neutral `processExit`/`streamFailed` copy (Claude `resultError`
  copy unchanged).
- `QuackCode/Support/HarnessDemoFixtures.swift` — Codex demo constants,
  config/rollout/run fixtures and exact first-line `.codex` dispatch (Claude
  branches unchanged).
- `QuackCode/Chat/HarnessChatSessionModel.swift` — Codex support via
  `CodexHarnessCommandBuilder.run` and `HarnessStreamDecoderBox`, leading-dash
  prompt rejection before `engine.beginTurn`, S5 Claude branch/tokens preserved.
- `QuackCode/Chat/HarnessChatPane.swift` — kind-aware Codex empty-state copy
  (Claude literals preserved).
- `QuackCode/Views/HarnessConnectionDetailSheet.swift` — New conversation and
  config/sessions for Claude Code and Codex, Codex availability/empty-session
  copy, `isSupported` helper; S5 tokens preserved.
- `QuackCode/Store/AppModel+Harness.swift` — Codex branches for new/open/native
  sessions, config, sessions and read; conversation kind uses
  `connection.kind`; S5 Claude literals preserved.
- `QuackCode/Support/SelfCheck.swift` + `Tests/QuackCodeCoreTests/SelfCheckTests.swift`
  — Codex check (`Codex: configuración, rollout y stream` / `Codex: config,
  rollout and stream`), Apple-only test.
- `QuackCode/Views/HelpSheet.swift` — topic 16 "Codex".
- `README.md` — Codex section, Tabs/Settings bullets, intro `S6 adds` / `S7 will
  add` update and Known limitations (S5 tokens preserved).
- Tests: `HarnessDemoTests.swift` +4 Codex methods, `GitCLISourceTests.swift`
  scope 14/55.
- `Docs/harness-and-git-cli.md` — this Sprint 6 section and history bullet.

Frozen decisions implemented:
- Config: bounded reads (64 KB/file, 256 KB total, 50 skills per scope) with
  `codex_home="${CODEX_HOME:-$HOME/.codex}"`; project/user `config.toml` and
  `AGENTS.md`, `.agents/skills`/`~/.agents/skills`; never `auth.json` or
  `.claude`/`.claude.json`; TOML subset top-level `model`, `model_provider`,
  `approval_policy`, `sandbox_mode`, direct `[mcp_servers.<name>]` `command`
  (`stdio`) vs `url` (`http`), nested tables/keys (env, headers, bearer, args)
  ignored and never rendered; zero-byte existing `AGENTS.md` yields `0 bytes`;
  non-empty unrecognized config yields one unparsed item; inventory order is
  ASCII project-before-user with settings/MCP alphabetical by name.
- Rollout: sessions script lists newest-first with portable `ls -t` over date
  globs of `rollout-*.jsonl` files and `head -n 200`, first 30 previews via the S5
  `wc -c` + 65536 cap;
  `readSession` reads `head -c 524289` (`maxSessionReadBytes + 1`) so
  `parseTranscript` proves truncation beyond 512 KB (S5 Claude residual:
  `ClaudeHarnessCommandBuilder.readSession` still uses `head -c 524288`,
  documented below); A.4 summary/title/cwd/updatedAt rules, titles from meta
  title or first user message (string content or text blocks, cap 60), filter by
  cwd (cap 30), transcript 200 messages/512 KB with tools
  `name › argumentsSummary`, ignoring function_call_output/reasoning/token_count.
- Commands: exact 3-line `# qc:codex-run` with
  `exec --json --sandbox read-only|workspace-write`, optional `-m` and `resume`
  before the quoted prompt; no standalone `--` end-of-options token; trimmed
  prompts starting with `-` rejected via `CodexPromptError` before any run;
  option-shaped resume IDs (leading `-`) and control characters omit the resume
  clause; never `--trust`, `--skip-git-repo-check`, `danger-full-access`,
  `--full-auto`, `--approve-for-me` or `--continue` (none appear in
  `CodexHarness.swift` raw text). Config/sessions/read timeouts 20 s; chat run
  `timeout: nil`, `streaming: true`.
- Decoder: NDJSON chunk/CRLF/UTF-8-safe, `thread.started` first valid id,
  every `item.started` emits toolStarted, completed with seen id only
  toolFinished, unseen/missing id start+finish, `agent_message` each completed
  emits assistantText (engine last-wins), `turn.completed` emits optional usage
  then `.result(nil, threadID, false)`, `turn.failed`/`error` failed events,
  non-zero/missing turn.completed/empty-stream/cancelled finish precedence with
  trailing partial-line events; demo `item_1` pair shares id.
- UI/demo/checks: shared S5 chat/tab/detail with Codex branches and preserved
  Claude source anchors; exact first-line `# qc:codex-*` demo dispatch (check
  fallback unchanged); SelfCheck/Help topic 16/README/docs mirror.

Tests added/changed: `CodexHarnessConfigTests` (6), `CodexRolloutTests` (4),
`CodexStreamDecoderTests` (7), `CodexHarnessCommandTests` (5),
`CodexSourceTests` (7), `HarnessDemoTests` +4; `SelfCheckTests` +1 Apple-only;
`GitCLISourceTests` scope lists updated for S1–S6. All prior tests remain intact.

Verification evidence (Linux, Swift 6.4.4, 2026-12-22):
- Baseline before Sprint 6: `swift test` → `Executed 724 tests, with 0 failures`.
- Final `swift test`: exit 0, `Executed 757 tests, with 0 failures` (724
  baseline + 33 new Linux tests: `CodexHarnessConfigTests` 6,
  `CodexRolloutTests` 4, `CodexStreamDecoderTests` 7,
  `CodexHarnessCommandTests` 5, `CodexSourceTests` 7, `HarnessDemoTests` +4).
  `ChangedSwiftParseTests`, `AppStoreReadinessSourceTests`, `GitCLISourceTests`
  and `HarnessChatSourceTests` pass; `SelfCheckTests` is Apple-only.
- `swift build`: exit 0, "Build complete"; zero warnings in new/changed files
  (only pre-existing `PermissionAlertsTests.swift` and
  `GitDemoFixturesTests.swift` warnings remain in the test target).
- `swiftc -frontend -parse` on the 18 S6-touched Swift files (`Package.swift`,
  `CodexHarness`, `HarnessChatModels`, `HarnessDemoFixtures`,
  `HarnessChatSessionModel`, `HarnessChatPane`, `HarnessConnectionDetailSheet`,
  `AppModel+Harness`, `SelfCheck`, `HelpSheet`, `SelfCheckTests`,
  `HarnessDemoTests`, `GitCLISourceTests`, `CodexHarnessConfigTests`,
  `CodexRolloutTests`, `CodexStreamDecoderTests`, `CodexHarnessCommandTests`,
  `CodexSourceTests`): exit 0, `Parsed 18 files, 0 failures`.
- `git status --porcelain` / `git diff --stat 2dbb170`: only frozen S1–S6 files —
  14 modified tracked files (`Package.swift`, `QuackCode/Models/HarnessBoard.swift`,
  `QuackCode/Models/Tab.swift`, `QuackCode/Store/AppModel.swift`,
  `QuackCode/Support/RelayEngine.swift`, `QuackCode/Support/SelfCheck.swift`,
  `QuackCode/Views/HelpSheet.swift`, `QuackCode/Views/RootView.swift`,
  `QuackCode/Views/SettingsView.swift`, `QuackCode/Views/TabStripView.swift`,
  `README.md`, `Tests/QuackCodeCoreTests/SelfCheckTests.swift`,
  `Tests/QuackCodeCoreTests/SessionChatSourceTests.swift`,
  `Tests/QuackCodeCoreTests/TabTests.swift`; 14 files changed, 876 insertions(+),
  6 deletions(-)) and 55 untracked files (49 S1–S5 + 6 S6: `CodexHarness` and
  five Codex test files). No files outside the frozen lists were touched;
  `.opencode/` stays excluded locally.
- S6 changes are **uncommitted at owner request** (owner commits and pushes
  later; no identity or commit attempt was made in S6).

Limitations and unverified items:
- **Unverified**: Xcode/iOS typecheck/build of SwiftUI views, `AppModel`
  extensions, `HarnessChatSessionModel`, `HarnessChatPane`,
  `HarnessConnectionDetailSheet` and NIOSSH runner; rendered appearance,
  VoiceOver, tap targets and Keychain runtime; real SSH and live Codex CLI
  (`codex exec --json --sandbox ... [-m] resume ...`, leading-dash prompt
  rejection, omitted option-shaped resume IDs and rollout path/schema beyond
  fixtures — **no live binary** available); `ls -t` equal-mtime tie order. Those
  files are source-checked and syntax-parsed only on Linux.
- **S5 Claude residual**: `ClaudeHarnessCommandBuilder.readSession` still uses
  `head -c 524288`, and `ClaudeSessionParser.parseTranscript` only flags
  truncation when content exceeds 512 KB, so a Claude session larger than
  512 KB can be reported with `truncated == false`; S6 leaves
  `Models/ClaudeHarness.swift` unchanged and records the gap here. Codex uses
  `head -c 524289` and proves truncation.
- S6 adds Codex only: Codex app-server/questions arrive in S9, interactive
  questions/permissions for Claude in S8, completion notifications in S11,
  board integration/docs close-out in S12/S13 and Antigravity in S7; no
  hooks/MCP writes, no account/auth reads, no cost display.

### Sprint 7 — Antigravity adapter (F7)

Scope: the documented Antigravity headless surface — bounded hooks/MCP/skills
inventory plus `AGENTS.md` presence, `agy` check/run/config builders,
`agy -p --output-format stream-json` one-shot decoding with plain-text fallback,
capability matrix and bilingual limitation copy, shared harness chat/detail
parity without native sessions or resume, deterministic demo fixtures, and
SelfCheck/Help topic 17/README. Interactive questions/ACP (S10), completion
notifications (S11) and board integration (S12) are out of scope.

Files created:
- `QuackCode/Models/AntigravityHarness.swift` — limits, `AntigravityCapabilities`
  + `AntigravityHarness` limitation/notice copy, config records/script and
  hooks/MCP/skills/AGENTS presence parser + inventory,
  `AntigravityHarnessCommandBuilder` + `AntigravityPromptError`,
  `AntigravityStreamDecoder` with plain-text fallback.
- Tests: `AntigravityHarnessConfigTests.swift` (6),
  `AntigravityHarnessCommandTests.swift` (5),
  `AntigravityStreamDecoderTests.swift` (7), `AntigravitySourceTests.swift` (7).

Files modified:
- `Package.swift` — `Models/AntigravityHarness.swift` in `coreSources` after
  `CodexHarness.swift`; Linux lists unchanged.
- `QuackCode/Models/CodexHarness.swift` — `HarnessStreamDecoderBox` adds
  `.antigravity(AntigravityStreamDecoder)` only; Claude/Codex cases intact.
- `QuackCode/Models/HarnessChatModels.swift` — `HarnessStreamEvent.notice(String)`
  + engine notice handling; `HarnessChatFailure.emptyOutput`/`.malformed` cases,
  copy, persistence codes and existing private `HarnessChatEngine.failure(forReason:)`
  mappings.
- `QuackCode/Support/HarnessDemoFixtures.swift` — Antigravity constants, config
  and run fixtures, text-fallback fixture and exact first-line `.antigravity`
  dispatch (`# qc:antigravity-config`, `# qc:antigravity-run`, demo-only
  `# qc:antigravity-text-fallback`); Claude/Codex unchanged.
- `QuackCode/Chat/HarnessChatSessionModel.swift` — Antigravity support via
  `AntigravityHarnessCommandBuilder.run(prompt:connection:nonce:)` and
  `AntigravityStreamDecoder`, leading-dash prompt rejection before `beginTurn`;
  S5/S6 Claude/Codex branches/tokens preserved.
- `QuackCode/Chat/HarnessChatPane.swift` — Antigravity empty-state copy alongside
  preserved Claude/Codex literals; shared identifiers/composer/status unchanged.
- `QuackCode/Views/HarnessConnectionDetailSheet.swift` — Antigravity limitation
  note (`AntigravityHarness.limitationES/EN`), config section, `hasNativeSessions`
  keeps sessions/refresh Claude/Codex-only; S5/S6 tokens preserved.
- `QuackCode/Store/AppModel+Harness.swift` — Antigravity new conversation/config
  branch; sessions/read/openNative remain Claude/Codex-only; S5/S6 tokens preserved.
- `QuackCode/Support/SelfCheck.swift` + `Tests/QuackCodeCoreTests/SelfCheckTests.swift`
  — Antigravity check (`Antigravity: configuración, stream y comando` /
  `Antigravity: config, stream and command`), Apple-only test.
- `QuackCode/Views/HelpSheet.swift` — Help topic 17 "Antigravity".
- `README.md` — `#### Antigravity (S7)` paragraph, Tabs/Settings bullets, intro
  updated (`S7 adds the Antigravity adapter and chat`) and Known limitations.
- Tests: `HarnessDemoTests.swift` +4 Antigravity methods,
  `GitCLISourceTests.swift` scope 14/60, `CodexSourceTests.swift` stale README
  token `S7 will add` → `S7 adds`.
- `Docs/harness-and-git-cli.md` — this Sprint 7 section and history bullet.

Frozen decisions implemented:
- Capability matrix in `AntigravityCapabilities`/`AntigravityHarness.capabilities`:
  native sessions false, structured stream true, config inventory true, headless
  prompt true, resume false, questions false, multiselect false; bilingual
  limitation/notice copy; detail note shown for Antigravity.
- Config: bounded records (64 KB/file, 256 KB total, 50 skills per root) for
  `.agents/hooks.json`, `~/.gemini/config/hooks.json`, `mcp_config.json`,
  `~/.gemini/config/mcp_config.json`, the three SKILL.md roots and project
  `AGENTS.md` presence via `CONFIG_PRESENT project AGENTS.md`; hooks show names,
  events, enabled and handler type/count (never commands/matchers/timeouts);
  MCP shows names, transport (`stdio` for command, `sse` only for explicit
  `type:"sse"`, any other/missing type with URL as `http`) and host only (never
  headers/env/OAuth/args/path/query); skills unique ids `skill:<scope>:<label>`;
  AGENTS presence only (`instructions file present`, never parsed); malformed
  JSON/entries muted or skipped; inventory sort ASCII `(categoryRank, path,
  name, id)`.
- Commands: `AntigravityHarnessCommandBuilder.check` delegates the S4 generic
  check with `agy` or an absolute command; run exact 3-line script
  `cd '<dir>' && '<cmd>' -p '<prompt>' --mode plan|accept-edits[ --model '<model>'] --output-format stream-json`
  plus sentinel; leading-dash prompts rejected with typed `AntigravityPromptError`
  before any run and mapped to `.invalidPrompt`; no `-c`, `--continue`,
  `--conversation`, `--sandbox`, `--project`, `--input-format`, `--mode auto`,
  bypass flags or standalone `--`; no sessions/read/resume methods; config
  timeout 20 s.
- Decoder: chunk/CRLF/UTF-8-safe NDJSON; `init` (conversation id + tools +
  permission mode, `ask_question` in tools emits one muted notice), `step_update`
  (`agent_response` ACTIVE/DONE text deltas; DONE usage via `JSONValue.intValue`;
  ask_question step object fields emit one notice, never a question card),
  `result` (SUCCESS dedupes response, result usage fallback when no step usage,
  `.result(nil, sessionID, false)`; error envelope/status/non-zero exit failures
  with cleaned 200-char error); empty output (`empty-output`), malformed-only
  NDJSON (`malformed`), valid-no-result (`missing-result`), plain-text fallback
  when no NDJSON seen, cancellation and trailing finish semantics; new failure
  cases and `.notice` event integrated with the shared engine.
- Demo: `antigravityConversationID`, `antigravityTextFallback`,
  `antigravityConfigOutput(nonce:)` (presence + 2-event hook + 1 http MCP server
  with secret header + 1 skill), `antigravityRunLines()` and exact first-line
  dispatch; check fallback unchanged. Shared UI/detail/AppModel branches and
  S1–S6 source anchors preserved.

Tests added/changed: `AntigravityHarnessConfigTests` (6),
`AntigravityHarnessCommandTests` (5), `AntigravityStreamDecoderTests` (7),
`AntigravitySourceTests` (7), `HarnessDemoTests` +4; `SelfCheckTests` +1
Apple-only; `GitCLISourceTests` scope lists updated for S1–S7;
`CodexSourceTests` one stale README token updated. All prior tests remain intact.

Verification evidence (Linux, Swift 6.4.4, 2026-12-22):
- Baseline before Sprint 7: `swift test` → `Executed 757 tests, with 0 failures`.
- Final `swift test`: exit 0, `Executed 786 tests, with 0 failures` (757
  baseline + 29 new Linux tests: `AntigravityHarnessConfigTests` 6,
  `AntigravityHarnessCommandTests` 5, `AntigravityStreamDecoderTests` 7,
  `AntigravitySourceTests` 7, `HarnessDemoTests` +4). `ChangedSwiftParseTests`,
  `AppStoreReadinessSourceTests`, `GitCLISourceTests`, `HarnessChatSourceTests`
  and `CodexSourceTests` pass; `SelfCheckTests` is Apple-only.
- `swift build`: exit 0, "Build complete"; zero warnings in new/changed files
  (pre-existing test-target warnings such as `PermissionAlertsTests.swift` and
  `GitDemoFixturesTests.swift` remain only).
- `swiftc -frontend -parse` on the 19 S7-touched Swift files (`Package.swift`,
  `AntigravityHarness`, `CodexHarness`, `HarnessChatModels`,
  `HarnessDemoFixtures`, `HarnessChatSessionModel`, `HarnessChatPane`,
  `HarnessConnectionDetailSheet`, `AppModel+Harness`, `SelfCheck`, `HelpSheet`,
  `SelfCheckTests`, `HarnessDemoTests`, `GitCLISourceTests`, `CodexSourceTests`,
  `AntigravityHarnessConfigTests`, `AntigravityHarnessCommandTests`,
  `AntigravityStreamDecoderTests`, `AntigravitySourceTests`): exit 0,
  `Parsed 19 files, 0 failures`.
- `git status --porcelain` / `git diff --stat 2dbb170`: only frozen S1–S7 files —
  14 modified tracked files (`Package.swift`, `QuackCode/Models/HarnessBoard.swift`,
  `QuackCode/Models/Tab.swift`, `QuackCode/Store/AppModel.swift`,
  `QuackCode/Support/RelayEngine.swift`, `QuackCode/Support/SelfCheck.swift`,
  `QuackCode/Views/HelpSheet.swift`, `QuackCode/Views/RootView.swift`,
  `QuackCode/Views/SettingsView.swift`, `QuackCode/Views/TabStripView.swift`,
  `README.md`, `Tests/QuackCodeCoreTests/SelfCheckTests.swift`,
  `Tests/QuackCodeCoreTests/SessionChatSourceTests.swift`,
  `Tests/QuackCodeCoreTests/TabTests.swift`; 14 files changed, 957 insertions(+),
  6 deletions(-)) and 60 untracked files (55 S1–S6 + 5 S7: `AntigravityHarness`
  and four Antigravity test files). No files outside the frozen lists were
  touched; `.opencode/` stays excluded locally.
- S7 changes are **uncommitted at owner request** (owner commits and pushes
  later; no identity or commit attempt was made in S7).

Limitations and unverified items:
- **Verified docs (fetched 2026-12-22):** Antigravity headless docs document
  `agy -p --output-format text|json|stream-json`, `--input-format stream-json`,
  `init`/`step_update`/`result` events, hooks/MCP/skills paths, ACP docs, and
  headless `ask_question` issue #1896.
- **Unverified:** live `agy -p` stream-json events and exact event shapes,
  `--mode` acceptance per CLI version, `--model` behavior, text fallback on older
  versions, headless `ask_question` live behavior, session storage
  (undocumented and out of scope), rules path/imports for instructions (only
  `AGENTS.md` presence reported), auth/OAuth requirements, default install path
  (`~/.local/bin/agy` vs PATH/absolute command); Xcode/iOS typecheck/build of
  SwiftUI views, `AppModel` extensions, `HarnessChatSessionModel`,
  `HarnessChatPane`, `HarnessConnectionDetailSheet` and NIOSSH runner; rendered
  appearance, VoiceOver, tap targets and Keychain runtime; real SSH.
  `SelfCheck.run()` is Apple-only; prior S5/S6 residuals are optional.
- S7 adds Antigravity one-shot headless support only: no ACP client or
  questions/permissions (S10), no completion notifications (S11), no board
  integration (S12), no native sessions/resume, no headless `ask_question`
  answering, no hooks/MCP/skills writes or account/auth reads.

### Sprint 8 — Interactive question foundation + Claude Code questions (F8)

Scope: shared interactive-question models/queue/persistence, bidirectional process
transport, Claude Code `AskUserQuestion` over `claude -p --input-format stream-json`
with `control_request`/`control_response`, pre-init one-shot fallback, question
card/session model integration, demo scripted flow, SelfCheck/Help/README. Codex
questions (S9), Antigravity ACP questions (S10), completion notifications (S11)
and board/docs integration (S12/S13) are out of scope; **no S9 work included**.

Files created:
- `QuackCode/Models/HarnessQuestionModels.swift` — option/question/source/batch/answer/
  response/state, FIFO `HarnessQuestionQueue`, `HarnessQuestionPersistence` summary
  masking (`HarnessQuestionCopy.secretMask`), answered/skipped/expired messages and
  cold-load expiry.
- `QuackCode/Models/HarnessQuestionCodecs.swift` — `ClaudeQuestionCodec` control
  request parsing (`AskUserQuestion`, `control_cancel_request`, non-question
  auto-deny), allow/deny/auto-deny envelopes, `answerValue`, interactive Claude
  command builder (`# qc:claude-interactive`), initial NDJSON user message and
  fallback policy; `HarnessQuestionCopy`.
- `QuackCode/Models/HarnessInteractiveProtocol.swift` — `HarnessProcessRequest`,
  `HarnessProcessEvent`, `HarnessProcessHandle` (`write` async throws, `close`),
  `HarnessProcessTransport`.
- `QuackCode/Chat/HarnessQuestionCard.swift` — app-only `HarnessQuestionCard` +
  `HarnessQuestionsPanel` with safe index/empty guard, `.id(batch.id)`, identifiers,
  44 pt rows, VoiceOver selected traits, ES/EN chrome and secure/free-text input.
- Tests: `HarnessQuestionModelsTests.swift` (6), `HarnessQuestionQueueTests.swift`
  (6), `ClaudeQuestionCodecTests.swift` (7),
  `HarnessInteractiveTransportTests.swift` (5), `HarnessQuestionSourceTests.swift`
  (7).

Files modified:
- `Package.swift` — three pure question files in `coreSources` after
  `HarnessChatModels.swift`; `Chat/HarnessQuestionCard.swift` in shared `exclude`;
  Linux lists unchanged.
- `QuackCode/Models/HarnessChatModels.swift` — pendingQuestions Codable field,
  question message kinds/stream events, engine enqueue/cancel/settle/expire and
  store load expiry; `static func load(defaults:now:)` declaration.
- `QuackCode/Models/ClaudeHarness.swift` — decoder control request/cancel hooks,
  `pendingControlWrites`/`drainPendingControlWrites()`, `sawInit`; S5 raw-scan
  tokens (`--input-format`, `AskUserQuestion`, etc.) stay absent.
- `QuackCode/Models/CodexHarness.swift` — `HarnessStreamDecoderBox` drains Claude
  pending control writes; Codex/Antigravity cases intact.
- `QuackCode/Models/HarnessConnection.swift` — Claude capabilities
  `supportsQuestions: true`, `supportsMultiSelectQuestions: true`; Codex and
  Antigravity remain false.
- `QuackCode/Networking/SSHCommandRunner.swift` — interactive NIOSSH runner
  conformance (`HarnessProcessTransport`), session channel/no PTY, shell request,
  raw protocol writes, framer, 15 s connect/start timeout only, EOF without
  sentinel → `.connectionClosed`; one-shot `run(request:)` preserved.
- `QuackCode/Support/HarnessDemoFixtures.swift` — `DemoHarnessProcessTransport`
  deterministic session start/write flow, tool name via
  `ClaudeQuestionCodec.askUserQuestionToolName`, `jsonLine` fileprivate access;
  one-shot demo unchanged.
- `QuackCode/Chat/HarnessChatSessionModel.swift` — interactive Claude run,
  ordered pre-init fallback (`handleInteractiveTerminal` decides before
  finish/fail; `applyFallbackEvents` ignores question events and discards pending
  writes), auto-deny write failure, submit/skip/stop/retry-once/expiry, cold-load
  expiry, composer state; `turnToken` only.
- `QuackCode/Chat/HarnessChatPane.swift` — question panel/auto-scroll, pending
  status before running, composer disabled/hinted, answered/skipped/expired rows.
- `QuackCode/Store/AppModel+Harness.swift` — `harnessProcessTransport(for:)` and
  `processTransportProvider:` wiring.
- Tests: `ClaudeStreamDecoderTests.swift` (fixture `fixtureLines()` + malformed
  method edits, +3 new), `HarnessChatSourceTests.swift` (+2),
  `HarnessDemoTests.swift` (+3; existing 12 unchanged),
  `HarnessConnectionValidationTests.swift` (Claude true/true only),
  `GitCLISourceTests.swift` (scope 14/69), `SelfCheckTests.swift` (+1 Apple-only).
- `QuackCode/Support/SelfCheck.swift` — `Preguntas de Claude: codec y cola` /
  `Claude questions: codec and queue` check (codec round-trip + queue).
- `QuackCode/Views/HelpSheet.swift` — topic 15 updated for S8 live questions,
  auto-denied approvals and S11 notifications; topic 18 `Preguntas de los arneses`
  / `Harness questions`; topics 1–14/16–17 unchanged.
- `README.md` — S8 intro note, Claude paragraph, question-card paragraph and
  Known limitations updated preserving S5–S7 tokens.
- `Docs/harness-and-git-cli.md` — this Sprint 8 section and history bullet.

Frozen decisions implemented:
- Models/queue: FIFO one active; dedupe by batch id or non-empty source request id;
  settle only current; cancel drops empty request id; expireAll FIFO; persisted
  `pendingQuestions` decode tolerant old JSON; cold load expires pending to
  `.questionExpired`; secret summaries always `••••`; no-non-empty-segment
  fallback `Sin respuesta`/`No answer`.
- Codec/runtime: A.3 fixture parsing, header trim/12-char cap, option label trim
  with contiguous ids, tolerant malformed skips, integer request_id decimal string
  conversion for both control/cancel; allow/deny/auto-deny envelopes + newline;
  `answerValue` option order + trimmed custom; initial user NDJSON; exact
  interactive flags/no prompt/bypass/`--permission-prompt-tool`; fallback policy.
- Session/UI: Submit/Skip write retry-once with inline error; Stop closes/expires;
  card safeIndex/currentQuestion/empty guard, progress/Other/secure input,
  Next/Submit disabled rule; pane auto-scroll/panel/status/composer hint; no
  tool-approval UI, no notifications, no secret persistence/logging.
- Demo: scripted `r7` control request with two questions, allow/deny echo and
  result success; first write checks support/JSON; close/error mapping; callbacks
  synchronous from write only.
- Verified docs/2026-12-22: Agent SDK `AskUserQuestion` schema (`canUseTool`),
  CLI `--input-format stream-json`, Appendix A.3 fixture, GitHub issue #24594
  unofficial envelope notes and open-stdin/auto-resolve notes
  (#50728/#30983/#60042); `--permission-prompt-tool` is never passed
  (community-only/undocumented).
- Unverified: live `claude -p --input-format stream-json` control_request/
  control_response behavior, open stdin requirement, auto-resolve/parallel races,
  live interactive NIOSSH writes, fallback live behavior, rendered SwiftUI card/
  VoiceOver/tap targets/Keychain runtime; no live binary or simulator on Linux.

Verification evidence (Linux, Swift 6.4.4, 2026-12-22):
- Baseline before Sprint 8: `swift test` → `Executed 786 tests, with 0 failures`.
- Final `swift test`: exit 0, `Executed 825 tests, with 0 failures` (786 baseline
  + 39 new Linux tests: `HarnessQuestionModelsTests` 6,
  `HarnessQuestionQueueTests` 6, `ClaudeQuestionCodecTests` 7,
  `HarnessInteractiveTransportTests` 5, `HarnessQuestionSourceTests` 7,
  `ClaudeStreamDecoderTests` +3, `HarnessChatSourceTests` +2,
  `HarnessDemoTests` +3; `SelfCheckTests` +1 Apple-only). `ChangedSwiftParseTests`,
  `AppStoreReadinessSourceTests`, `GitCLISourceTests`, `HarnessChatSourceTests`,
  `CodexSourceTests`, `AntigravitySourceTests` pass.
- `swift build`: exit 0, "Build complete"; zero warnings in the build and test
  logs (including new/changed files).
- `swiftc -frontend -parse` on the 27 S8-touched Swift files (`Package.swift`,
  `HarnessQuestionModels`, `HarnessQuestionCodecs`,
  `HarnessInteractiveProtocol`, `HarnessQuestionCard`, `ClaudeHarness`,
  `HarnessChatModels`, `HarnessConnection`, `CodexHarness`,
  `HarnessDemoFixtures`, `HarnessChatSessionModel`, `HarnessChatPane`,
  `AppModel+Harness`, `SSHCommandRunner`, `SelfCheck`, `HelpSheet`,
  `SelfCheckTests`, `HarnessQuestionModelsTests`, `HarnessQuestionQueueTests`,
  `ClaudeQuestionCodecTests`, `HarnessInteractiveTransportTests`,
  `HarnessQuestionSourceTests`, `ClaudeStreamDecoderTests`,
  `HarnessChatSourceTests`, `HarnessDemoTests`,
  `HarnessConnectionValidationTests`, `GitCLISourceTests`): exit 0,
  `Parsed 27 files, 0 failures`.
- `git status --porcelain` / `git diff --stat 2dbb170`: only frozen S1–S8 files —
  14 modified tracked files and 69 untracked files (60 S1–S7 + 9 S8); diff stat
  `14 files changed, 999 insertions(+), 6 deletions(-)`; `.opencode/` stays
  excluded locally. S8 changes are **uncommitted at owner request** (owner
  commits/pushes later; no commit attempt in S8).

Limitations and unverified items:
- Live Claude interactive protocol (`--input-format stream-json`, control
  envelopes, open stdin, auto-resolve/parallel races), live NIOSSH writes, live
  fallback behavior, and Xcode/iOS runtime of `HarnessQuestionCard`,
  `HarnessChatPane`, `HarnessChatSessionModel`, `AppModel` extensions and
  `SelfCheck.run()` remain unverified; those files are parse/source-checked only.
- S8 adds Claude Code questions only: no tool-approval UI (`can_use_tool` other
  than `AskUserQuestion` is auto-denied with a notice), no Codex app-server
  questions (S9), no Antigravity ACP questions (S10), no completion notifications
  (S11), no board integration (S12), no PTY/HTTP bridge, no secret persistence,
  and expired/closed questions are never resumed.

### Sprint 8 QA fix cycle 1 — S8-E1..S8-E5 (2026-12-23)

Scope: fix the five independent QA findings in place; no new files, no new
dependencies, no commits, and no weakened contract/source/security checks. The
frozen S1–S8 scope is unchanged (14 modified tracked / 69 untracked).

Files modified:
- `QuackCode/Models/HarnessInteractiveProtocol.swift` — pure
  `HarnessInteractiveTurnCoordinator` (interactive/fallback/finished phases,
  deferred events while a response write is outstanding, single terminal claim,
  atomic fallback claim so stale interactive callbacks are ignored) and
  `HarnessProcessStartLifecycle` (startup phase machine; close rejects later
  advances, script writes and `markReady`).
- `QuackCode/Chat/HarnessChatSessionModel.swift` — coordinator wiring in
  `runInteractiveClaude`/`handleInteractiveEvent`/`processInteractiveEvent`/
  `handleInteractiveTerminal`/`writeQuestionResponse`; response write settles the
  question before replaying deferred output/terminal events; terminal claim
  precedes fallback/finalize; `sync()` clears question feedback when pending is
  empty; shared `clearInteractiveTurnState()` used by `stop()` and
  `finishTerminal()`.
- `QuackCode/Networking/SSHCommandRunner.swift` — retains and cancels the start
  Task on close; `HarnessProcessStartLifecycle` guards after every await and
  immediately before writing the script; newly acquired channel/shell are closed
  if close wins the race; handle `attach` checks closed state and closes the
  session instead of starting it.
- Tests/docs: `HarnessDemoTests.swift` (+1), `HarnessInteractiveTransportTests.swift`
  (+2), `HarnessQuestionSourceTests.swift` (+1), `HarnessQuestionModelsTests.swift`
  (strengthened assertions), and this section/history.

Fixes and regression evidence (red before fix → green after):
- **S8-E1** — Events arriving while a question response write is outstanding are
  deferred by the coordinator; the app settles Answered/Skipped before replaying
  the deferred assistant/result/exited events, so terminal finalization expires
  only the promoted queued batch, never the answered/skipped batch.
  `HarnessDemoTests.testSynchronousSubmitAndSkipSettleBeforeTerminalExpiry` runs
  both Submit and Skip with the synchronous `DemoHarnessProcessTransport`, queues
  a second batch, asserts promotion and settlement before terminal expiry (red
  before fix: terminal handler finalized/expired the pending batch before the
  post-await settle ran).
- **S8-E2** — Startup lifecycle close aborts each phase (connect, auth, channel,
  shell, script write); start Task is retained/cancelled, every await is guarded
  by `!isFinished`/`!Task.isCancelled`/`!lifecycle.isClosed`, newly acquired
  channel/shell is closed, and `attach` honors handle closed state.
  `HarnessInteractiveTransportTests.testStartLifecycleAbortsClosingDuringEveryStartupPhase`
  closes during each phase and asserts no later advance/write/markReady; source
  assertions pin the NIOSSH wiring (red before fix: lifecycle helper/startTask
  cancellation and post-await guards absent).
- **S8-E3** — `claimInteractiveTerminal` atomically accepts one terminal event
  per turn and switches phase to fallback/finished; duplicate onEvent/catch calls
  and stale interactive callbacks are ignored.
  `HarnessInteractiveTransportTests.testCoordinatorDedupesTerminalAndAtomicFallbackOnTransportFailure`
  uses a transport whose write emits `.failed` synchronously and then throws,
  plus the reversed catch-first order, and asserts one fallback and one final
  message; source assertions pin coordinator wiring (red before fix: duplicate
  terminal handling could start fallback twice or fail the fallback).
- **S8-E4** — `sync()` clears `questionError`/`questionSubmissionInFlight` when
  `!isRunning || questionBatches.isEmpty` (pending batches still preserve
  deliberate in-flight state); source regression asserts the condition in the
  `sync()` block (red before fix: only `!isRunning`).
- **S8-E5** — `stop()` and `finishTerminal()` share `clearInteractiveTurnState()`,
  clearing decoder/start-engine/fallback script/nonce/password/connection and
  question feedback; source regression asserts both callers and every cleared
  field (red before fix: stop left stale interactive state).
- Minor gaps: `HarnessQuestionModelsTests.testEngineQuestionAskedCancelledSettleAndExpiry`
  now asserts direct `cancel(now:)` expiry/cancelled failure, and
  `testColdLoadExpiryAndLegacyConversation` asserts raw defaults bytes are
  unchanged across load and the second re-read (new message UUIDs mean the
  re-read is compared structurally).

Verification evidence (Linux, Swift 6.4.4, 2026-12-23):
- `swift test`: exit 0, `Executed 829 tests, with 0 failures` (786 baseline +
  43 new Linux tests: 39 original S8 + 4 QA regression methods: HarnessDemoTests
  +1, HarnessInteractiveTransportTests +2, HarnessQuestionSourceTests +1;
  `SelfCheckTests` +1 Apple-only).
- `swift build`: exit 0, "Build complete"; no warnings in new/changed files
  (pre-existing `PermissionAlertsTests.swift`/`GitDemoFixturesTests.swift`
  warnings remain only if the full test target is rebuilt).
- `swiftc -frontend -parse` on the 27 S8-touched Swift files: exit 0,
  `Parsed 27 files, 0 failures`.
- `git status --porcelain`: only frozen S1–S8 files, 14 modified tracked / 69
  untracked; `git diff --stat 2dbb170` remains `14 files changed, 999 insertions(+),
  6 deletions(-)`; changes remain uncommitted at owner request; no S9 work included.

### Sprint 9 — Codex app-server questions (F9)

Scope: F9 / Sprint 9 per contract v1.2 (S9 contract review rounds 1–2:
C1–C13 + minors resolved; no S9 QA fix cycle). Codex interactive runs use a
minimal documented `codex app-server` JSON-RPC session over the S8 interactive
SSH process transport; `codex exec --json` stays as the pre-`turn/start`
one-shot fallback. Frozen files: new pure `Models/CodexAppServer.swift`; new
tests `CodexAppServerTests` (6), `CodexQuestionCodecTests` (5),
`CodexAppServerDriverTests` (7), `CodexQuestionSourceTests` (5); modified
`Package.swift`, `SelfCheck.swift`, `SelfCheckTests.swift`, `HelpSheet.swift`
(topic 16), `README.md`, `Docs/harness-and-git-cli.md`, and the untracked S6–S8
files `CodexHarness.swift`, `HarnessConnection.swift`,
`HarnessChatSessionModel.swift`, `HarnessDemoFixtures.swift`,
`HarnessDemoTests.swift` (+4; existing 16 unchanged),
`HarnessQuestionSourceTests.swift` (+1; existing 8 → 9),
`HarnessConnectionValidationTests.swift` (Codex `supportsQuestions: true`),
`GitCLISourceTests.swift` (S9 untracked list). No new dependencies; no new
Xcode project edits; no commits.

Sources and verified vs unverified:
- **Verified docs/schema (research 2026-12-22/23)** — official `codex
  app-server` docs/README and JSON schemas, Appendix A.5b fixture:
  `initialize` with `experimentalApi: true` → `initialized`;
  `thread/start` / `thread/resume`; `turn/start` with `approvalPolicy:"never"`
  and sandbox policy; `turn/interrupt`; `item/tool/requestUserInput` params
  (`threadId`, `turnId`, `itemId`, `isBlocking`, `autoResolutionMs`,
  `questions[{id,header,question,options?,isOther?,isSecret?}]`) and response
  `{answers:{<qid>:{answers:[String]}}}`; `serverRequest/resolved`; approval
  request methods (`item/commandExecution/requestApproval`,
  `item/fileChange/requestApproval`, `item/permissions/requestApproval`) and
  `mcpServer/elicitation/request`; `codex exec --json` has no question channel.
- **Unverified live assumptions (fixture-tested only)** — no live Codex binary
  or NIOSSH session was available. Exact `thread/start` `{"cwd":...}` acceptance,
  `approvalPolicy:"never"` + minimal `sandboxPolicy` shapes
  (`{"type":"readOnly"}` / `{"type":"workspaceWrite"}`), decline response
  shapes (`{"decision":"decline"}`, permissions `{"permissions":{},"scope":"turn"}`,
  MCP `{"action":"decline"}`), absent/deprecated usage notification (omitted;
  no `.usage` invented), live app-server startup/handshake and fallback
  triggers. `SelfCheck.run`, SwiftUI/AppModel/NIOSSH sources and iOS compile,
  rendering, VoiceOver, Keychain runtime remain unverified on Linux.
- **Protocol/implementation** — JSON-RPC codec/framer preserves one trailing
  newline per line, chunk-safe/CRLF/UTF-8 framing, invalid non-null id → nil
  counted malformed; client ids 0 initialize, 1 thread start/resume, 2 turn
  start, 3 interrupt; `source.id` keeps the original JSONValue request id while
  batch id is `codex:<requestIDString(id)>` (Int-safe range aligned with
  `JSONValue.intValue`), so `serverRequest/resolved` cancels on the original id;
  `requestUserInput` maps to shared `HarnessQuestion`/`HarnessQuestionBatch`
  (single-select only, `multiSelect:true` ignored, options null/empty →
  free text, `isOther`/`isSecret` preserved, `autoResolutionMs` ignored);
  approvals/MCP elicitations auto-decline with bilingual notice and never a
  card; unknown server request → JSON-RPC `-32601` + notice; malformed question
  request → `-32602` + notice. Fallback is one-shot only before `turn/start` is
  emitted (`sawTurnStarted` boundary via `CodexAppServerFallback.shouldUseExec`);
  questions asked, cancel/Stop, already-fell-back or any failure after
  `turn/start` is a normal run failure, never fallback. Session model applies
  each `CodexAppServerStep.events` once, writes serialized step writes with
  do/catch (abort remaining on error; non-`HarnessRunError` → `.connectionClosed`,
  `CancellationError` → `.cancelled`), handles driver-terminal `.failed` via
  `engine.finish(exitCode: nil)` without re-applying and transport-only
  failures explicitly, and replays deferred question-write events through
  kind-aware `processDeferredQuestionEvents` (Codex → `processCodexAppServerEvent`,
  else `processInteractiveEvent`) from both write-success and retry replay.
  Stop sends `turn/interrupt` when active then closes; native session id is the
  thread id; per-turn process closes; secret answers mask as `••••` and are
  never persisted/logged; no `TurnNotifier`/approval UI/ACP/board changes.
- **Demo/UI/docs** — `DemoHarnessProcessTransport(kind: .codex)` supports first
  lines `# qc:codex-app-server` (scripted initialize/initialized/thread/turn,
  tool steps, 2-question `item/tool/requestUserInput` with options + free-text
  secret, masked echo, `serverRequest/resolved`, `turn/completed`) and
  `# qc:codex-app-server-fallback` (init error + `.exited(1)`), plus exact
  prompt `demo: approval` approval auto-decline; no card for approvals. Help
  topic 16 and README Codex paragraph now describe app-server as the primary
  path (replacing the stale `codex exec --json` primary-run sentences) with the
  exec fallback and preserve S4–S8 tokens. SelfCheck adds the Codex app-server
  codec/fallback check; Help/README copy stays bilingual.

Verification evidence (Linux, Swift 6.4.4, 2026-12-23; working tree vs `2dbb170`):
- `swift test`: exit 0, **857 tests, 0 failures** (baseline 829 + 28 new Linux
  methods: `CodexAppServerTests` 6, `CodexQuestionCodecTests` 5,
  `CodexAppServerDriverTests` 7, `CodexQuestionSourceTests` 5,
  `HarnessDemoTests` +4, `HarnessQuestionSourceTests` +1; `SelfCheckTests` +1
  Apple-only, not in Linux count).
- `swift build`: exit 0, `Build complete!`, 0 warnings; no warnings in
  new/changed files.
- `swiftc -frontend -parse` on the cumulative S8+S9 touched Swift set: S9 touched
  17 Swift files (12 modified + 5 new); prior S8 parse set 27 + 5 new =
  **32** files, exit 0, `Parsed 32 files, 0 failures`.
- Frozen scope: **14 modified tracked / 74 untracked**; `git diff --stat 2dbb170`
  = `14 files changed, 1061 insertions(+), 6 deletions(-)` (S1–S9 cumulative
  tracked changes; Docs is untracked).
- Changes remain uncommitted at owner request; no S10 work included.

### Sprint 10 — Antigravity ACP questions (F10)

Scope: F10 / Sprint 10 per contract v1.1 (contract review round 1 C1–C10
resolved; no S10 QA fix cycle yet). Antigravity conversations use the
documented ACP server (`agy acp`) as the primary path: initialize
(`protocolVersion: 1`, capability JSON only `elicitation.form`), `session/new`,
`session/load` when the agent advertises `loadSession` and a saved id exists,
`session/set_mode` with tolerance, `session/prompt`, `session/cancel` on Stop,
and `session/update` mapping. Form `elicitation/create` requests map to the
shared S8 question card/queue; `session/request_permission` is auto-rejected
(prefer the first valid `reject_once`, then `reject_always`, else cancelled
outcome) with a bilingual notice and is never a question or an approval; unknown
server requests receive `-32601`; URL-mode requests receive `-32602`; unsupported
schemas are declined with a notice; `elicitation/complete` is ignored. ACP
startup/transport failures before `session/prompt` is emitted fall back once to
the S7 headless `agy -p --output-format stream-json` path with the shared
questions-unavailable notice and no card; protocol mismatch and `auth_required`
are explicit localized failures with no fallback; after `session/prompt`
(`sawPromptSent`) all failures are normal run failures. Headless runs never show
a question card.

Sources: ACP v1 documentation
`agentclientprotocol.com/protocol/v1/{initialization,session-setup,prompt-turn,tool-calls,elicitation,schema}`
(verified request/method/param/response schemas), the Antigravity ACP docs
quote ("When the agent asks a question, clients that support ACP elicitation
forms show a native form"), and issue #1896 for the S7 headless `ask_question`
limit. Verified in this repo: JSON-RPC codec/framer, driver state machine,
elicitation mapping/encoding, fallback truth table, demo parity, source checks,
SwiftPM tests and Docs. Unverified: live `agy acp` conformance/version,
`session/set_mode` acceptance, `session/load`/`loadSession` behavior, real
elicitation schemas from Antigravity, live NIOSSH interactive writes, iOS
compile/render/VoiceOver/Keychain behavior, and `SelfCheck.run` runtime
(Apple-only). Property order is frozen alphabetically (`channels`, `notes`,
`strategy` for A.7) because `JSONValue` dictionaries are unordered.

Files created/modified: new pure `QuackCode/Models/ACPClient.swift`; new tests
`ACPClientTests.swift` (7), `ACPQuestionCodecTests.swift` (6),
`AntigravityACPDriverTests.swift` (7); `Package.swift` registers `ACPClient.swift`
after `AntigravityHarness.swift`; `AntigravityHarness.swift` adds the 2-line
`acp` builder (`# qc:antigravity-acp`), capabilities `supportsQuestions: true` /
`supportsMultiSelectQuestions: true`, and the new bilingual limitation copy;
`HarnessConnection.swift` updates the Antigravity capability matrix;
`HarnessChatSessionModel.swift` adds the ACP branch, S8 interactive
transport/coordinator/question queue, kind-aware deferred replay, `nativeSessionID`
ACP session id, per-turn close, Stop `session/cancel` + close, serialized ACP
writes with error mapping, pre-prompt headless fallback, and cleanup;
`HarnessQuestionCard.swift` adds inline numeric validation via
`ACPQuestionCodec.numericError` (integer/number) while preserving S8 layout,
identifiers, 10pt/44pt and `SecureField`; `HarnessDemoFixtures.swift` adds the
deterministic ACP demo flows (`# qc:antigravity-acp`,
`# qc:antigravity-acp-auth-required`, `# qc:antigravity-acp-unavailable`, exact
`demo: permission`, `demo: unsupported`, `demo: url`) using the same codec path;
`HarnessDemoTests.swift` +4 ACP tests; `AntigravitySourceTests.swift` +2 source
tests and the per-file forbidden arrays; `HarnessQuestionSourceTests.swift` +1
ACP-share test plus updated capability assertions; `AntigravityHarnessConfigTests.swift`,
`HarnessConnectionValidationTests.swift`, and `CodexQuestionSourceTests.swift`
update Antigravity capability/validation token assertions (including the
`CodexQuestionSourceTests` Antigravity capability slice and `XCTAssertTrue`
tokens); `GitCLISourceTests.swift` adds the 4 new untracked paths (78 untracked);
`SelfCheck.swift` adds the Antigravity ACP form/codec/fallback check;
`SelfCheckTests.swift` adds the Apple-only method; `HelpSheet.swift` updates
topic 17; `README.md` updates intro/Questions/Antigravity Nueva conversación/
Known limitations while preserving the Antigravity detail paragraph and S4–S9
tokens; `Docs/harness-and-git-cli.md` records this section and history. No new
dependencies, no new tracked files, no `.opencode` or run artifacts.

Design details: `ACPClient.swift` is Foundation-only pure code (no logging,
persistence, network, process or `Date()`); JSON-RPC encoding ends each line
with exactly one newline and `encodeError` omits `data`, while decoding
preserves an error `data` value (including `.null`) and ignores absent/null ids
on methods as notifications; non-null invalid ids are malformed and skipped by
the byte-chunk-safe `ACPLineFramer`. Client request ids are dynamic sequential
starting at `0` (initialize 0, session/load or session/new 1, set_mode next,
prompt next); `session/cancel` is a notification with no id. Auth detection
checks session/new error `message`/`data` or result `auth_required`; protocol
version must be integral `1`. `session/request_permission` auto-rejects with
bilingual notice and never allows; `session/update` maps text chunks, compact
tool rows and tolerant token usage while ignoring thoughts, plans, mode/config/
info/subagent/unknown updates. `ACPQuestionCodec` maps string enum, array enum,
free text, localized boolean, integer/number numeric rules, password secret,
required arrays (non-array ignored), `enumDescriptions` precedence over
`enumNames`; unsupported schemas decline; invalid ids are `.ignored`; accept
content preserves schema-shaped strings/arrays/booleans/numbers and raw secret
values travel only as protocol bytes (local transcript/persistence masks `••••`).
The session model applies each `ACPStep.events` once, writes serialized lines
with do/catch and `ACPWriteError.map` (`HarnessRunError` preserved,
`CancellationError` → `.cancelled`, other → `.connectionClosed`), routes
deferred events through `processDeferredQuestionEvents` (ACP →
`processAntigravityACPEvent`), closes one process per send and never calls
`TurnNotifier`/`UNUserNotificationCenter`/approval UI. Secret masking was
verified through `HarnessConversationStore` in an isolated `UserDefaults` suite;
headless fallback filters question events and never shows a card. No completion
notifications, board integration, URL/OAuth, native session listing, or
`session/resume` are added (S11/S12 remain future work).

Verification evidence (Linux, `swift --version` = Swift 6.4.4, 2026-12-23;
working tree vs `2dbb170`):
- `swift test`: exit 0, **884 tests, 0 failures** (baseline 857 + 27 new Linux
  methods: `ACPClientTests` 7, `ACPQuestionCodecTests` 6,
  `AntigravityACPDriverTests` 7, `HarnessDemoTests` +4,
  `AntigravitySourceTests` +2, `HarnessQuestionSourceTests` +1; `SelfCheckTests`
  +1 Apple-only, not in Linux count).
- `swift build`: exit 0, `Build complete!`, 0 warnings; no new warnings in
  changed/new files.
- `swiftc -frontend -parse` on the cumulative S8+S9+S10 touched Swift set: S10
  touched 20 Swift files (16 modified + 4 new); cumulative parse set = prior 32
  + 3 previously-unparsed modified (`AntigravityHarness.swift`,
  `AntigravityHarnessConfigTests.swift`, `AntigravitySourceTests.swift`) + 4 new
  = **39** (`CodexQuestionSourceTests.swift` was already in the prior 32); exit
  0, `Parsed 39 files, 0 failures`.
- Frozen scope: **14 modified tracked / 78 untracked**; `git diff --stat 2dbb170`
  = `14 files changed, 1138 insertions(+), 6 deletions(-)` (S1–S10 cumulative
  tracked changes; Docs is untracked).
- Changes remain uncommitted at owner request; prior S1–S9 QA residuals are
  optional polish, not required S10 scope; lowercase `no S11 work included`.
  Existing S1–S9 sections and markers, including `857`, `Parsed 32 files, 0
  failures`, and `no S10 work included`, are preserved.

### Sprint 11 — Completion notifications: main-agent full completion only (F11)

Sprint 11 adds one local completion notification, only when the main agent fully
completes a turn, across OpenCode and the Claude Code, Codex and Antigravity harness
chats. `TurnGate` in `ChatModels.swift` is kept unchanged: its job is the turn
lifecycle and card, while the notification decision lives in a separate pure gate at
the notification boundary (`CompletionNotificationGate` in
`QuackCode/Models/CompletionNotificationGate.swift`), so the existing turn semantics
cannot drift when notifications are narrowed. The policy is: a single notification
at most once per turn on main-agent full completion; never for subagents, intermediate
tasks or steps/tools, question cards, permissions/auto-denials, compaction, failure,
error, refusal, cancelled/stopped/interrupted turns, duplicate final signals or cold
relaunched turns that were not observed active; no notification for local chats.

Frozen gate signals and blockers (pure Foundation): `mainRunStarted`,
`mainIntermediateTaskEnded`, `stepOrToolCompleted`, `subagentStarted`,
`subagentFinished`, `parentWoke`, `reportArrived`, `questionAsked`,
`questionSettled`, `permissionRequested`, `permissionResolved`,
`compactionStarted`, `compactionEnded`, `mainFinalCompleted`, `mainFailed`,
`mainCancelled`. Decision precedence: not started/cold → `notStarted`; duplicate →
`duplicate`; blockers first (`subagentActive`, `awaitingWake`, `pendingQuestion`,
`pendingPermission`, `compacting`), then `notSettled`/`notCompleted`, then notify.
Unblocking signals never notify by themselves; a final arriving while blocked is
suppressed and is not replayed after the blocker clears. Terminal failures/cancels
clear active subagents/wake/questions/permissions/compaction via the terminal clearing
list. Turn keys are `opencode:<sessionID>:<turnToken>`,
`claude:<UUID>:<nonce>`, `codex:<UUID>:<threadID>:<turnID>`,
`codex:<UUID>:exec:<nonce>`, `antigravity:<UUID>:<acpSessionID>:<promptID>` and
`antigravity:<UUID>:<nonce>`. Harness notification/visibility keys are
`harness-<UUID>`; OpenCode keeps the session id.

Per-source completion signals (all through side-channel `drainCompletionEvents()`;
existing stream events/tests unchanged):
- **OpenCode**: `OpenCodeCompletionClassifier` + `CompletionNotificationGate` in
  `ChatSessionModel`; notify on settled thread result `.finished` with a result in
  the thread, no held subagents/wake, no permissions and no server-side compaction.
  Subagent signals, report alone, intermediate/stream updates, permission and real
  compaction signals never notify; `mainFailed`/`mainCancelled` never notify. The
  `/compact` turn sets a durable `compactionTurn` guard without emitting
  `.compactionStarted`, reset in `markTurnStarted`/`cancelTurnStart`/`markIdle`.
- **Claude**: `ClaudeStreamDecoder` appends completion signals; `parent_tool_use_id`
  / `isSidechain` subagent output is classified as subagent, not main; top-level
  success `result` plus clean exit 0 notifies once after any question settles;
  `AskUserQuestion`/control requests block/auto-deny as before; error results,
  non-zero exits, Stop/cancel and fallback failure never notify; one-shot fallback
  success uses the same decoder and notifies once.
- **Codex**: app-server `turn/completed` with status completed emits
  `.parentWoke` + `.mainFinalCompleted` (even in a single chunk where the driver
  reaches `.finished`; turn id is captured without gating on `phase == .inTurn`);
  `turn.failed`/error/interrupted/interrupt never notify. Approval requests are
  `permissionRequested`+`permissionResolved`; `requestUserInput`/resolved emit
  question signals; collab/subagent items emit paired subagent signals. Exec
  fallback `CodexStreamDecoder` notifies on `turn.completed` + exit 0 + final agent
  message, prepending `.parentWoke` to clear an awaiting-wake state; collab items
  plus final notify once.
- **Antigravity**: ACP `session/prompt` `end_turn` emits `.parentWoke` +
  `.mainFinalCompleted`; `session/request_permission` emits permission
  requested/resolved; `elicitation/create` emits `questionAsked` (declines emit
  intermediate); `subagent_update` emits paired subagent signals; `cancel()`,
  refusal, prompt error, startup/auth failures never notify. Headless
  `AntigravityStreamDecoder` notifies on final `result` `SUCCESS` + exit 0 and on
  plain text fallback exit 0 with non-empty output; ERROR, empty, malformed,
  non-zero, missing result and cancelled never notify; headless `ask_question`
  never creates a blocker.

`TurnNotifier` now exposes a completion-only `announce(decision:title:conversationID:connectionID:)`
that guards `decision.shouldNotify`, keeps the existing sound, identifier prefix
`opencode.turn.end.` and Settings key `opencode.turn.notifications`, uses the raw
chat/conversation title (fallback `Sesión terminada`/`Session finished`) and the
existing completion body, carries only chat/conversation identifiers, and never posts
failure/stop copy, question text, answer text or secrets. Foreground visible OpenCode
and harness chats are suppressed by their keys; tab selection, tab close, harness
connection removal and a new turn clear the notification; tapping routes via
`CompletionNotificationTarget` to the OpenCode chat or the `.harness` tab.
`AppModel` keeps relays scheduling on OpenCode `.finished` independently of the
notification gate/permission/visibility; a no-client idle passes
`markIdle(allowNotification: false)`. Local chat files contain no `TurnNotifier`
call and no gate (`local chat` unchanged). There is no push, no `APNs`, no new
entitlements, no background modes and no new notification permission; Info.plist and
entitlements remain byte-identical to `2dbb170`.

Files: 3 new Swift files (`QuackCode/Models/CompletionNotificationGate.swift`,
`Tests/QuackCodeCoreTests/CompletionNotificationGateTests.swift`,
`Tests/QuackCodeCoreTests/NotificationSourceTests.swift`), 29 modified Swift files
including `AppModel`, `AppModel+Harness`, `HarnessChatSessionModel`,
`ChatSessionModel`, the Claude/Codex/Antigravity/ACP decoders and drivers,
`TurnNotifier`, `PermissionNotifier`, `SettingsView`, `HelpSheet`, `SelfCheck`,
`SelfCheckTests`, `Package.swift` and the completion test files, plus `README.md`
and `Docs/harness-and-git-cli.md`. New Linux test methods: 35
(`CompletionNotificationGateTests` 9, `NotificationSourceTests` 8,
`SubagentTests` 2 new class `OpenCodeCompletionClassifierTests`,
`HarnessQuestionQueueTests` 2, `ClaudeStreamDecoderTests` 2,
`CodexAppServerTests` 2, `ACPClientTests` 2,
`AntigravityStreamDecoderTests` 2, `HarnessDemoTests` 3,
`RelaySourceTests` 1, `HarnessChatSourceTests` 1,
`HarnessQuestionSourceTests` 1) plus Apple-only `SelfCheckTests` 1.

Verification evidence (Linux, `swift --version` = Swift 6.4.4, 2026-12-23;
working tree vs `2dbb170`):
- `swift test`: exit 0, **922 tests, 0 failures** after QA fix cycle 1
  (initial evaluation 1 recorded 919 tests; baseline 884 + 35 original Linux
  methods + 3 regression methods: `ClaudeStreamDecoderTests` +1,
  `CodexStreamDecoderTests` +2; only documented amendment
  `AntigravitySourceTests` 78 → 81 and the listed additions; `SelfCheckTests`
  +1 Apple-only not in Linux count).
- `swift build`: exit 0, `Build complete!`, 0 warnings.
- `swiftc -frontend -parse` on the cumulative S8+S9+S10+S11 touched Swift set:
  S11 touched 32 Swift files (29 modified + 3 new), adding 12 files not in the
  prior 39 (`CompletionNotificationGate.swift`, `TurnNotifier.swift`,
  `PermissionNotifier.swift`, `ChatSessionModel.swift`, `AppModel.swift`,
  `SettingsView.swift`, `SubagentTests.swift`, `AntigravityStreamDecoderTests.swift`,
  `RelaySourceTests.swift`, `CodexStreamDecoderTests.swift`,
  `CompletionNotificationGateTests.swift`, `NotificationSourceTests.swift`) =
  **51**; exit 0, `Parsed 51 files, 0 failures` (S11-M1 correction; historical
  record said `Parsed 50 files, 0 failures`).
- Frozen scope: **19 modified tracked / 81 untracked**; `git diff --stat 2dbb170`
  = `19 files changed, 1660 insertions(+), 51 deletions(-)` (tracked files; Docs,
  README and the new files are untracked/working tree as listed in `GitCLISourceTests`).
- Changes remain uncommitted at owner request; S11 historical marker: lowercase
  `no S12 work included` (S12 now has its own section below). Existing S1–S10
  sections and markers, including `884`, `Parsed 39 files, 0 failures`,
  `14 modified tracked`, `78 untracked` and `no S11 work included`, are preserved.

Verified vs unverified: source/decoder/driver tests, pure gate tests, demo flows,
source checks and Linux `swift test`/`swift build`/parse are verified. Unverified
here (requires macOS/iOS/Xcode and a live device): iOS compile of SwiftUI views,
AppModel and NIOSSH interactive code, live `UNUserNotificationCenter` delivery,
tapping a real notification, SelfCheck runtime in the app, and live harness CLIs.

### Sprint 11 QA fix cycle 1 — S11-E1..S11-E4 (2026-12-23)

Fix cycle for the four QA findings from evaluation 1 (S11-E1 MAJOR, S11-E2/E3/E4
MINOR). No new files and no scope change: still **19 modified tracked / 81
untracked** and S11 touched 32 Swift files (29 modified + 3 new). Behavior and existing
markers are preserved; the only count change is the new regression methods
(919 → **922** Linux tests).

- **S11-E1 (MAJOR)**: `ClaudeHarness.swift` and `CodexHarness.swift` completion
  emission now treats `exitCode == nil || (exitCode ?? 0) != 0` as `.mainFailed`
  (unless cancelled), matching Antigravity's pattern. Legacy returned stream
  events stay unchanged (`[]` for a complete result/turn with nil exit), so only
  the completion side-channel changes. This closes the fallback `.missingSentinel`
  path (`finish(exitCode: nil)` → `feedCompletionEvents` → `engine.fail`), where
  a truncated/marker-lost fallback that had streamed a complete result could
  notify and then fail. Regression methods:
  `ClaudeStreamDecoderTests.testCompletionSignalsMissingSentinelNilExitIsFailure`
  and `CodexStreamDecoderTests.testCompletionSignalsCompletedTurnNilExitIsFailure`
  assert `.mainFailed`, no `.mainFinalCompleted`, no gate notify and
  `.notCompleted` for `finish(exitCode: nil)`; cancelled still emits
  `.mainCancelled`; `exitCode: 0` still emits parentWoke/final where expected.
- **S11-E2 (MINOR)**: Codex exec collab/subagent `item.started` now inserts the
  item id into `startedItemIDs` in `CodexHarness.swift`. Regression
  `CodexStreamDecoderTests.testCompletionSignalsCollabStartedCompletedExactSequence`
  asserts the exact drained sequence
  (`mainRunStarted`, `mainIntermediateTaskEnded`, `subagentStarted("c1")`,
  `subagentFinished("c1")`, `stepOrToolCompleted("m1")`,
  `mainIntermediateTaskEnded`, `parentWoke`, `mainFinalCompleted`) and one gate
  notification.
- **S11-E3 (MINOR)**: `HarnessChatSessionModel.stop()` applies `.mainCancelled`
  before `turnToken += 1`, then clears `completionTurnKey` and
  `lastCompletionDecision` after the existing Stop steps (`streamTask` cancel,
  driver interrupt/cancel, close, `clearInteractiveTurnState`, interactive
  finish and `engine.cancel`). The completion source test now asserts this
  ordering, so clearing before the increment fails.
- **S11-E4 (MINOR)**: `NotificationSourceTests` no longer has the vacuous
  `.parentWoke` OR check: `testCodexCompletionSignalsAndHarnessSource` slices
  `handleTurnCompleted` and checks the `completed` case (parentWoke, final,
  outcome, settled flag, terminal) and the collab id insert; topic preservation
  in `testSelfCheckHelpSettingsReadmeDocsPackageAndScopeSource` extracts each
  topic 0–6 and 8–17 and asserts concrete ES/EN content tokens (titles, body
  phrases, version markers), not just `id:` presence.

Red → green evidence: a temporary pre-fix mutation (Claude/Codex nil-exit
fallback to `let exitCode`, removed collab id insert, Stop clear moved before
`turnToken += 1`, `.parentWoke` moved out of `handleTurnCompleted`, and Help
topic 5 content token replaced) ran the six targeted test methods and produced
**6 failed tests / 16 assertion failures**; restoring the fixed
files (backup hashes verified byte-identical) produced 0 failures. No temporary
files or backups are in the repo (`/home/opencode/tmp` only, outside the
working tree); working tree contains only the frozen S1–S11 scope.

Verification after fix cycle 1 (Linux, `swift --version` = Swift 6.4.4,
2026-12-23; working tree vs `2dbb170`):
- `swift test`: exit 0, **922 tests, 0 failures** (884 baseline + 35 original
  S11 Linux methods + 3 regression methods; `SelfCheckTests` +1 Apple-only not
  in Linux count).
- `swift build`: exit 0, `Build complete!`, 0 warnings.
- `swiftc -frontend -parse` on the cumulative S8+S9+S10+S11 51-file set: exit 0,
  `Parsed 51 files, 0 failures` (historical record said `Parsed 50 files, 0 failures`).
- Scope unchanged: **19 modified tracked / 81 untracked**; `git diff --stat
  2dbb170` = `19 files changed, 1660 insertions(+), 51 deletions(-)`.
- Changes remain uncommitted at owner request; S11 historical marker: lowercase
  `no S12 work included`. Prior S11 section markers (`919`, `Parsed 50 files, 0
  failures`, `14 modified tracked`, `78 untracked`, `no S11 work included`) remain.

### Sprint 12 — Harness board integration and docs close-out (F12)

Sprint 12 adds Claude Code, Codex and Antigravity conversations to the existing
harness board and closes out Help, README and this evaluation document. Frozen
scope: **22 modified tracked / 81 untracked**; S12 touched 11 Swift files (no new
files; `GitCLISourceTests.swift` is already in the prior parse set) plus
`README.md` and `Docs/harness-and-git-cli.md`. No commits/push; changes remain
uncommitted at owner request.

Implementation: `HarnessTarget` gains `.harness(conversationID:connectionID:)`
(Codable round-trip); `HarnessBoardBuilder.items(openCode:local:harness: [])`
merges harness inputs with the existing OpenCode/local items, sorting/grouping
unchanged. Presence precedence is pending question → `.needsYou` (rank 0), then
working → `.working`, failed/missing connection → `.failed`, else `.idle`; detail
is the pending question header or `Pregunta pendiente`/`Question waiting` for
needs-you, otherwise normalized/capped last failure. Pure HarnessBoardInput
fields: conversationID, connectionID, connectionName, kind, title, isWorking,
isFailed, hasPendingQuestion, pendingQuestionHeader, lastFailure, lastMessageAt,
model, updatedAt. Labels are `Claude Code · <connectionName>`,
`Codex · <connectionName>`, `Antigravity · <connectionName>`; title fallback is
`Conversación`/`Conversation`, subtitle is trimmed model or nil, sorting date is
`lastMessageAt ?? updatedAt`, item id is `harness:<uuid>`, target is
`.harness(conversationID:connectionID:)`, unread is 0 and rate is nil.
AppModel harnessBoardInputs() dedupes stored/live conversations and keeps stored
failures when a live model exists (C2 formula: `isFailed` true for missing
connection, non-cancelled live failure, or stored non-cancelled failure when
live failure is nil; cancelled excluded; stored detail fallback
`El último turno falló.`/`The last turn failed.`). `openHarness(.harness(conversationID:connectionID:))`
opens or focuses the harness tab: existing `.harness` tabs are focused before
the stored-conversation guard, tabs can be added from stored or live
conversation data with its `connectionID`, and `harnessChatModel(for:)` resolves
stored or live conversations; missing connections keep the session's
`.missingConnection` error state. HarnessChatPane adds deferred
`.onAppear` + `DispatchQueue.main.async` scrolling to the pending question card
while preserving `.onChange`. `HarnessBoardSheet.swift` is unchanged (generic
row/glyph/label/detail/accessibility/theme layout; no `Conexiones a arneses`
button and no `HarnessConnectionsSheet` reference). Help topic 11 inserts the
harness-conversations sentence before its final caveat; topics 14–18 are
unchanged, bilingual, ordered 14–18, with no topic 19. README updates the board
section, inserts the prompt-exposure paragraph immediately before
`#### Claude Code (S5)`, adds token-scope guidance to the Git section, updates
Tabs/Settings/Known limitations, and preserves all S1–S11 token assertions.
SelfCheck extends the existing board check with the full `HarnessBoardInput`
fields and the combined three-argument call while preserving the old two-arg
call/assertions; `SelfCheckTests.testHarnessBoardCheckIsPresentAndPasses`
(existing, both languages, Apple-only) remains.

S11-M1: S11 touched 32 Swift files; cumulative S8–S11 parse is 51 (historical record said 50).
Prompt exposure: interactive stdin vs remote process list.
No fabricated iOS output: Xcode/iOS build was not run on Linux.
Pure HarnessBoardInput fields: conversationID, connectionID, connectionName, kind, title, isWorking, isFailed, hasPendingQuestion, pendingQuestionHeader, lastFailure, lastMessageAt, model, updatedAt.
AppModel harnessBoardInputs() dedupes stored/live conversations and keeps stored failures when a live model exists.
openHarness(.harness(conversationID:connectionID:)) opens or focuses the harness tab.

Tests added (7 Linux methods): `HarnessBoardBuilderTests` with
`testHarnessPresenceQuestionWorkingFailedIdleAndPrecedence`,
`testHarnessLabelsTitlesSubtitlesDetailSortingAndGrouping`,
`testHarnessTargetCodableAndDefaultHarnessParameter`; `HarnessBoardSourceTests`
with `testHarnessBoardAppModelOpenHarnessPaneAndSelfCheckSource`,
`testHarnessBoardCloseOutHelpReadmeDocsPackageAndScopeSource`;
`HarnessSourceTests` with `testHarnessBoardHelpTopicsAndCloseOutDocsSource`;
`HarnessChatSourceTests` with
`testHarnessBoardInputsOpenHarnessAndPaneAutoScrollSource`. Existing S1–S11
tests/source anchors stay intact except the documented `HarnessBoardSourceTests`
return-line token and `GitCLISourceTests` expectedChanged list (22 paths; 81
untracked unchanged).

Verification evidence (Linux, `swift --version` = Swift 6.4.4, 2026-12-23;
working tree vs `2dbb170`):
- `swift test`: exit 0, **929 tests, 0 failures** (922 baseline + 7 new Linux
  methods; `ChangedSwiftParseTests` and source checks included).
- `swift build`: exit 0, `Build complete!`, 0 warnings.
- `swiftc -frontend -parse` on the actual cumulative S8–S12 union (computed
  with git): **56** files; exit 0, `Parsed 56 files, 0 failures`.
- `git diff --stat 2dbb170`: `22 files changed, 2317 insertions(+), 62 deletions(-)`.
- `git status --porcelain`: only frozen S1–S12 scope, 22 modified tracked / 81
  untracked; uncommitted at owner request; no commits/push; S12 historical
  marker: lowercase `no S13 work included`.

### Sprint 13 — Final validation and polish (F13)

Final validation/polish only; no new features, no shipped-code behavior changes, and no commits/push. Frozen final scope: **22 modified tracked / 81 untracked**; working tree uncommitted at owner request; HEAD `2dbb170`. S13 touched `Docs/harness-and-git-cli.md` (untracked) and extended the existing S12 source-check assertions in `Tests/QuackCodeCoreTests/HarnessBoardSourceTests.swift` (tracked modified already in 22); no new files or test methods, so Linux test count remains **929** and cumulative S8–S13 parse remains **56**. S12-M1 corrected in the S11 Files paragraph (`29 modified Swift files`); the stale future-validation sentence was rewritten as a historical S12 marker while preserving lowercase `no S13 work included`.

Validation evidence (Linux, `swift --version` = `Swift version 6.4.4 (swift-6.4.4-RELEASE)`, Target aarch64-unknown-linux-gnu; working tree vs `2dbb170`; both `swift test` runs and final `swift build` run after the final edit):
- `swift test (run 1): exit 0, 929 tests, 0 failures`.
- `swift test (run 2): exit 0, 929 tests, 0 failures`.
- `swift build: exit 0`, `Build complete!`, `0 warnings` in the core/library target (and no new warnings in changed files). Known pre-existing test-target warnings under `swift test`/`swift build --build-tests` remain `PermissionAlertsTests` and `GitDemoFixturesTests` (`pre-existing test-target warnings`, not core build warnings). `swift build -Xswiftc -warnings-as-errors` (library target): exit 0, `Build complete!` (recorded actual outcome).
- Cumulative parse command (actual 56-file S8–S13 union):
  ```sh
swiftc -frontend -parse \
  Package.swift \
QuackCode/Models/CompletionNotificationGate.swift \
QuackCode/Models/ClaudeHarness.swift \
QuackCode/Models/CodexHarness.swift \
  QuackCode/Models/CodexAppServer.swift \
QuackCode/Models/AntigravityHarness.swift \
QuackCode/Models/ACPClient.swift \
QuackCode/Chat/ChatSessionModel.swift \
  QuackCode/Chat/HarnessChatSessionModel.swift \
QuackCode/Store/AppModel.swift \
QuackCode/Store/AppModel+Harness.swift \
QuackCode/Support/TurnNotifier.swift \
  QuackCode/Support/PermissionNotifier.swift \
QuackCode/Support/SelfCheck.swift \
QuackCode/Views/HelpSheet.swift \
QuackCode/Views/SettingsView.swift \
  Tests/QuackCodeCoreTests/CompletionNotificationGateTests.swift \
Tests/QuackCodeCoreTests/NotificationSourceTests.swift \
Tests/QuackCodeCoreTests/SelfCheckTests.swift \
Tests/QuackCodeCoreTests/SubagentTests.swift \
  Tests/QuackCodeCoreTests/HarnessQuestionQueueTests.swift \
Tests/QuackCodeCoreTests/ClaudeStreamDecoderTests.swift \
Tests/QuackCodeCoreTests/CodexAppServerTests.swift \
Tests/QuackCodeCoreTests/ACPClientTests.swift \
  Tests/QuackCodeCoreTests/AntigravityStreamDecoderTests.swift \
Tests/QuackCodeCoreTests/HarnessDemoTests.swift \
Tests/QuackCodeCoreTests/RelaySourceTests.swift \
Tests/QuackCodeCoreTests/HarnessChatSourceTests.swift \
  Tests/QuackCodeCoreTests/HarnessQuestionSourceTests.swift \
Tests/QuackCodeCoreTests/GitCLISourceTests.swift \
Tests/QuackCodeCoreTests/AntigravitySourceTests.swift \
QuackCode/Models/HarnessQuestionModels.swift \
  QuackCode/Models/HarnessQuestionCodecs.swift \
QuackCode/Models/HarnessInteractiveProtocol.swift \
QuackCode/Chat/HarnessQuestionCard.swift \
QuackCode/Models/HarnessChatModels.swift \
  QuackCode/Models/HarnessConnection.swift \
QuackCode/Support/HarnessDemoFixtures.swift \
QuackCode/Chat/HarnessChatPane.swift \
QuackCode/Networking/SSHCommandRunner.swift \
  Tests/QuackCodeCoreTests/HarnessQuestionModelsTests.swift \
Tests/QuackCodeCoreTests/ClaudeQuestionCodecTests.swift \
Tests/QuackCodeCoreTests/HarnessInteractiveTransportTests.swift \
Tests/QuackCodeCoreTests/HarnessConnectionValidationTests.swift \
  Tests/QuackCodeCoreTests/CodexQuestionCodecTests.swift \
Tests/QuackCodeCoreTests/CodexAppServerDriverTests.swift \
Tests/QuackCodeCoreTests/CodexQuestionSourceTests.swift \
Tests/QuackCodeCoreTests/ACPQuestionCodecTests.swift \
  Tests/QuackCodeCoreTests/AntigravityACPDriverTests.swift \
Tests/QuackCodeCoreTests/AntigravityHarnessConfigTests.swift \
Tests/QuackCodeCoreTests/CodexStreamDecoderTests.swift \
QuackCode/Models/HarnessBoard.swift \
  QuackCode/Store/AppModel+Local.swift \
Tests/QuackCodeCoreTests/HarnessBoardBuilderTests.swift \
Tests/QuackCodeCoreTests/HarnessBoardSourceTests.swift \
Tests/QuackCodeCoreTests/HarnessSourceTests.swift
  ```
  exit 0, `Parsed 56 files, 0 failures` (same union as S12; `HarnessBoardSourceTests.swift` already counted; no new parse file).
- `git diff --stat 2dbb170`: `22 files changed, 2339 insertions(+), 62 deletions(-)` (actual final tree; Docs is untracked).
- `git status --porcelain`: only frozen S1–S13 scope, **22 modified tracked / 81 untracked**; `.opencode/`/`.build/` ignored; no `.quacky/`, backups or run docs in the repo.
- `git rev-parse HEAD: 2dbb170` (`2dbb170af14b9ebabc6c9bac5ad3aa77f87211e4`) — `no new commits`, `no commits/push`, `uncommitted at owner request`; S13 history bullet appended; `roadmap complete (S1–S13)`, `no S14 work included`.

Final review checklist (scoped to S1–S12 new/changed code; pre-existing exceptions recorded rather than repo-wide absolutes):
- **Token/password leaks**: S1–S12 new/changed shipped files contain no `print(`/`NSLog(`/`os_log(`/`debugPrint(` logging; no pre-existing exceptions in untouched code claimed as clean; tokens/passwords remain only in Keychain and auth headers (`Authorization`, `PRIVATE-TOKEN`), never URLs/stored JSON/`@Published`/logs; no secrets in `HarnessConversation`/UserDefaults/notification payloads; concrete tests `GitSourceTests`, `AppStoreReadinessSourceTests`, `NotificationSourceTests`, `HarnessQuestionSourceTests`, `HarnessDemoTests`, `ClaudeQuestionCodecTests`, `CodexQuestionCodecTests`, `ACPQuestionCodecTests`, `HarnessQuestionModelsTests`, `HarnessQuestionQueueTests`, `LocalChatSourceTests` pass; `Info.plist`/entitlements byte-identical to `2dbb170`; PRIVACY unchanged.
- **Unbounded output/buffer caps**: S1–S12 new/changed code/tests preserve the 4 MB framer payload cap, 512 KB transcript read (+1 byte Codex truncation check), 64 KB/file and 256 KB config totals, 50 skills/agents caps, pagination limit 100/cap, and message/body caps; related parser/framer/config tests pass; no pre-existing exceptions reported.
- **Force unwraps/traps on parsed data**: S1–S12 new/changed parsers/builders were reviewed; no unguarded force unwraps/traps on parsed data found in that scope; tolerant parsing/fixture tests pass (existing `JSONValue.intValue` range check avoids `Int(1e30)` trap); no pre-existing exceptions reported.
- **Int(...) on JSON doubles**: integral-only fields in S1–S12 code use `integralInt`/`strictInt` (`x == x.rounded()`) where required; the four existing S1–S12 reads flagged for review — `GitModels.swift:438` (provider account numeric ID), `HarnessQuestionModels.swift:67` (codex/acp request ID), `CodexHarness.swift:1122` (process exit_code), `CodexAppServer.swift:546` (app-server exitCode) — are explicitly **accepted by design** (not mislabeled pre-existing): provider account IDs, JSON-RPC request IDs (already validated by the codec integral helpers before reaching `requestID`) and process exit codes are integral by contract, `JSONValue.intValue` is finite/range-checked (no trap), and no arithmetic/fractional semantics rely on truncation; usage counters (`CodexHarness.swift:1147-1150`) may use `intValue` by contract.
- **Date equality/tolerance in SelfCheck**: S1–S12 SelfCheck checks use fixed epoch dates (`Date(timeIntervalSince1970:)`) with no flaky tolerance; pre-existing `Date()` checks at lines 52–54 and 881–883 remain unchanged and are recorded as **pre-existing exceptions**.
- **SwiftUI typecheck hazards**: S1–S12 new/changed app-only files (SwiftUI/AppModel/NIOSSH) were reviewed for exact initializer labels, exhaustive switches, `Identifiable`, `@MainActor` isolation and missing imports; syntax-parsed by `ChangedSwiftParseTests`/`swiftc -frontend -parse`; no Xcode/iOS compile claim; any pre-existing untouched hazards are outside this validation scope.
- **10 pt floor / 44 pt targets / hard-coded colours**: checked only S1–S12 new views/cards and added lines (`GitCLISheet`, `GitHostSheet`, `HarnessBoardSheet`, `HarnessConnectionsSheet`, `HarnessConnectionDetailSheet`, `HarnessQuestionCard`, `HarnessChatPane`, `HelpSheet`): no `mono(9`/`Color(`/`Color(hex:`/`.shadow(`, `OCTheme.mono` >= 10 pt, 44 pt tap targets (`OCTheme.tapTarget`), sheet backgrounds/close preserved; source checks pass; untouched pre-existing views are not claimed clean repo-wide.
- **Bilingual copy coverage**: S1–S12 new/changed copy uses `L(...)`/`model.t(...)` with ES/EN; Help topics 11/14–18, README tokens and SelfCheck check names are bilingual; source tests pass; pre-existing untouched copy is outside this validation claim.

Question validation (fixture/source only; no live CLIs): all question suites pass — Claude (`ClaudeQuestionCodecTests`, `ClaudeStreamDecoderTests`, `HarnessInteractiveTransportTests`, `HarnessQuestionModelsTests`, `HarnessQuestionQueueTests`, `HarnessDemoTests`) covers `AskUserQuestion`, control response settlement, fallback, auto-denied non-question tools with notice, question card never for permissions, and S8-E1..S8-E5 regressions; Codex (`CodexQuestionCodecTests`, `CodexAppServerDriverTests`, `CodexAppServerTests`, `CodexStreamDecoderTests`, `HarnessDemoTests`) covers `item/tool/requestUserInput`, approvals/MCP `auto-denied` declines, single-chunk turn/start+completed, exec fallback/`sawTurnStarted`, questions-unavailable notice; Antigravity (`ACPQuestionCodecTests`, `AntigravityACPDriverTests`, `ACPClientTests`, `AntigravityStreamDecoderTests`, `HarnessDemoTests`, `AntigravitySourceTests`) covers ACP form `elicitation/create`, permission auto-reject, unsupported schema/URL-mode `-32602`, `auth_required`, headless `ask_question` auto-dismiss never shows `HarnessQuestionCard`, ACP fallback boundary. Grep/read of S1–S12 new/changed command/protocol builders confirms no bypass/auto-allow literals (`dangerously`, `bypassPermissions`, `full-auto`, `danger-full-access`, `approve-for-me`, `--trust`) except documented safe/forbidden-flag absence checks; secret answers never appear in encoded `HarnessConversation`/UserDefaults/logs (masked `••••`, never persisted, `secret` tests pass); pending questions `expired` on cold load and no answer write targets a closed transport; non-question permission requests are `auto-denied` with a notice and never rendered as a question card.

Notification validation (fixture/source only; no live device): `CompletionNotificationGateTests` (9), `NotificationSourceTests`, `RelaySourceTests`, `SubagentTests` (`TurnGateTests` unchanged + `OpenCodeCompletionClassifierTests`), `ClaudeStreamDecoderTests` (including `testCompletionSignalsMissingSentinelNilExitIsFailure`), `CodexAppServerTests`/`CodexStreamDecoderTests` (nil-exit, collab exact sequence, single-chunk), `ACPClientTests`, `AntigravityStreamDecoderTests` and `HarnessDemoTests` completion tests all pass. `TurnNotifier` post/announce call sites are only in AppModel/AppModel+Harness behind gate-approved `decision.shouldNotify`/full completion; `.failed`/`.interrupted` audit is scoped to those announce/post call sites (legacy `body(_:)` copy cases recorded as pre-existing unused, not repo-wide absence); no `TurnNotifier` in `HarnessChatSessionModel`/`HarnessChatPane`/`HarnessConnectionDetailSheet`/local chat (`LocalChatSessionModel`/`AppModel+Local`); no harness question/permission/intermediate/subagent path calls it. Relays still schedule on OpenCode `.finished` independently; `TurnGateTests` pass unchanged; local chat has no notification; visible foreground OpenCode/harness suppression (`harness-<conversationID>`), Settings toggle `opencode.turn.notifications`, tap routing, durable `compactionTurn` guard (`NotificationSourceTests` method 1) and nil-exit fallback no-notify are verified; no `push`/`APNs`/new entitlements/background modes (`Info.plist`/entitlements byte-identical), and no question/answer/secret content in notification payloads (only title/identifiers/completion body). `UNUserNotificationCenter` delivery/tap remains unverified on Linux.

Verified vs unverified: verified here are pure builder/gate/codec/decoder/driver tests, demo fixtures, source checks, AppStoreReadinessSourceTests, ChangedSwiftParseTests, GitCLISourceTests, package/Linux-list checks, `SelfCheckTests.testHarnessBoardCheckIsPresentAndPasses` source presence (Apple-only, not executed on Linux), and all listed review/question/notification checks. Unverified on Linux remain `xcodebuild`, `simulator`, iOS compile/SwiftUI/AppModel/NIOSSH typecheck, live SSH runner (including interactive stdin writes), live Claude Code control channel, live Codex app-server, live `agy acp` form `elicitation/create`, live GitHub/GitLab APIs, VoiceOver, Keychain runtime, tap targets, `SelfCheck.run()` runtime, and real `UNUserNotificationCenter` delivery/tap behavior; no fabricated iOS output (`No fabricated iOS output: Xcode/iOS build was not run on Linux.`).

Prior QA verdicts/scores (history): S11 QA PASS scores Product depth 9, Functionality 9, Visual design 8, Code quality 8 (after fix cycle 1, 922 tests); S12 QA PASS scores Product depth 9, Functionality 9, Visual design 8, Code quality 8 (929 tests). S13 threshold determination (8/10 per dimension per §18) is left to fresh-session Evaluator; Generator does not self-approve or self-score S13. Ambiguity resolutions: no open new product ambiguities; S12-M1 fixed (`29 modified Swift files`); S11-M1 already corrected (32 touched / 51 parse); S12-M2/M3 remain non-blocking Docs polish; no behavior changes. No S14 work included; roadmap complete (S1–S13).

### Provider endpoints

| Provider | Endpoint | Use |
| --- | --- | --- |
| GitHub | `GET /user` | check token and account |
| GitHub | `/repos/{owner}/{repo}/issues`, `/issues/{number}`, `/issues/{number}/comments` | issue list/view/create/comment/close/reopen |
| GitHub | `/repos/{owner}/{repo}/pulls`, `/pulls/{number}`, `/pulls/{number}/reviews`, `/pulls/{number}/merge`, `/pulls/{number}/comments` | PR list/view/create/comment/review/merge/close/reopen |
| GitLab | `GET /user` | check token and account |
| GitLab | `/issues`, `/projects/:id/issues`, `/projects/:id/issues/:iid`, `/projects/:id/issues/:iid/notes` | issue list/view/create/comment/close/reopen |
| GitLab | `/projects/:id/merge_requests`, `/projects/:id/merge_requests/:iid`, `/merge_requests/:iid/approve`, `/merge_requests/:iid/notes` | MR list/view/create/comment/approve/merge/close/reopen |

Auth headers: GitHub `Authorization: Bearer <token>`, GitLab `PRIVATE-TOKEN:
<token>`; tokens live in the Keychain and never in URLs. GitLab has no
documented request-changes API (`--request-changes` returns unsupported) and
`--method rebase` is GitHub-only; no OAuth, clone, branch, commit or push.

### Notification rule and signal table

| Source | Completion signal | Never notifies |
| --- | --- | --- |
| OpenCode | settled thread result (`.finished` with result, no subagents/wake, permissions or compaction) | subagent, intermediate/stream update, question, permission, compaction, failed/cancelled/stopped, duplicate, cold |
| Claude Code | top-level success `result` + clean `exit 0` | subagent (`parent_tool_use_id`/sidechain), `AskUserQuestion`, control/permission, error result, non-zero/Stop, fallback failure |
| Codex | app-server `turn/completed` status completed, or exec `turn.completed` + `exit 0` + final agent message | collab/subagent, item/delta, requestUserInput/approval, `turn.failed`/error/interrupt, duplicate, cold |
| Antigravity | ACP `session/prompt` `end_turn`, or headless `result` `SUCCESS` + `exit 0`, or plain text fallback `exit 0` non-empty | `elicitation/create` question, `session/request_permission`, `subagent_update`, cancelled/refusal/error/Stop, headless `ask_question` |

One local notification at most once per turn, only on main-agent full
completion; foreground visible chat suppressed by `harness-<conversationID>`
(or OpenCode session id); new turn/tab switch/close clears; tap opens/focuses.
No push/APNs, no new entitlements/background modes; local chat unchanged; relays
still schedule on OpenCode `.finished` independently.

### Unverified on Linux

iOS compile/runtime, Xcode/SwiftUI/AppModel/NIOSSH typecheck, live SSH runner
(including interactive stdin writes), live Claude Code control channel
(`control_request`/`control_response`), live Codex app-server, live `agy acp`
form `elicitation/create`, live GitHub/GitLab APIs, VoiceOver, Keychain runtime,
tap targets, `SelfCheck.run()` runtime, and real `UNUserNotificationCenter`
delivery/tap behavior remain unverified on Linux. No fabricated iOS output:
Xcode/iOS build was not run on Linux.

### Close-out research matrix and per-sprint verification index

Research sources and dates: `code.claude.com/docs` (2026-12-22: hooks, settings,
claude-directory, mcp, sessions, agent-sdk user-input/streaming, headless,
cli-reference, sub-agents), `developers.openai.com/codex` and app-server schemas
(2026-12-22), `antigravity.google/docs` (2026-12-22: cli/headless, cli/acp,
hooks, skills, settings), Agent Client Protocol v1 (`agentclientprotocol`),
`docs.github.com/en/rest`, `docs.gitlab.com/ee/api` (2026-12-22). Verified docs
vs assumed/community evidence: Claude interactive `control_request` /
`control_response` envelope is unofficial (#24594) and fixture-tested only;
Codex app-server `item/tool/requestUserInput`, approvals and `serverRequest/resolved`
are schema-checked but not live-tested; Antigravity ACP form `elicitation/create`
and permission auto-reject are fixture-tested; no live CLI/API endpoint is
available in this environment. Per-sprint evidence remains in the sections
above and the Sprint history:

| Sprint | Tests | Parse | Scope (tracked/untracked) |
| --- | --- | --- | --- |
| S1 (F1) | 599 | `Parsed 13 files, 0 failures` | 10/25 |
| S2 (F2) | 648 | `Parsed 15 files, 0 failures` | 10/25 |
| S3 (F3) | 656 | `Parsed 17 files, 0 failures` | 10/25 |
| S4 (F4) | 682 | `Parsed 22 files, 0 failures` | 12/37 |
| S5 (F5) | 724 | `Parsed 28 files, 0 failures` | 14/49 |
| S6 (F6) | 757 | `Parsed 18 files, 0 failures` | 14/55 |
| S7 (F7) | 786 | `Parsed 19 files, 0 failures` | 14/60 |
| S8 (F8) | 825 | `Parsed 27 files, 0 failures` | 14/69 |
| S9 (F9) | 857 | `Parsed 32 files, 0 failures` | 14/74 |
| S10 (F10) | 884 | `Parsed 39 files, 0 failures` | 14/78 |
| S11 (F11) | 922 | `Parsed 51 files, 0 failures` | 19/81 |
| S12 (F12) | 929 | `Parsed 56 files, 0 failures` | 22/81 |
| S13 (F13) | 929 | `Parsed 56 files, 0 failures` | 22/81 |

Roadmap complete (S1–S13); S13 is the final validation sprint. Historical markers preserved: `599`, `656`, `682`, `724`, `786`, `829`, `857`,
`884`, `919`, `922`, `Parsed 22/28/39/50 files, 0 failures`, `14 modified tracked`,
`78 untracked`, `no S11 work included`, `no S12 work included` (S11 historical),
`push notifications (APNs)`, and `S13 (F13)`. S13 final validation completed
(F13); S12 historical marker: lowercase `no S13 work included`; no S14 work
included; roadmap complete (S1–S13).

### Sprint history

- Sprint 1 (2026-12-22): F1 Git hosts, URL/provider rules, token Keychain,
  `/user` check and Settings add/check sheet. 599 tests pass on Linux (32 new);
  `Parsed 13 files, 0 failures`; commit blocked: identity missing (frozen
  changes left uncommitted). No S2/S3 work included.
- Sprint 2 (2026-12-22): F2 Git CLI engine and provider operations (tokenizer,
  parser, help, repo/URL rules, request planner, executor with pagination and
  redaction, response parser, formatter, demo fixtures/transport). 648 tests
  pass on Linux (49 new); `Parsed 15 files, 0 failures`; changes left
  uncommitted at owner request (owner commits/pushes later). No S3 work
  included.
- Sprint 3 (2026-12-22): F3 Git CLI console UI, history, demo host, +/Settings
  entry points, Help topic 14, README Git section, SelfCheck. 656 tests pass on
  Linux (8 new); `Parsed 17 files, 0 failures`; changes left uncommitted at
  owner request (owner commits/pushes later). No S4 work included.
- Sprint 4 (2026-12-22): F4 CLI harness connections for Claude Code, Codex and
  Antigravity (validation/store, shell quoting, 8-line check script, sentinel
  framer, parser, SwiftNIO-SSH runner, demo fixtures, AppModel+Harness,
  Settings/sheet/`+` menu, SelfCheck, README). 682 tests pass on Linux (26 new:
  ShellQuote 3, HarnessCommandBuilder 4, CommandOutputFramer 6,
  HarnessConnectionStore 3, HarnessConnectionValidation 4, HarnessSource 6);
  `Parsed 22 files, 0 failures`; 12 modified tracked / 37 untracked; changes
  left uncommitted at owner request (owner commits/pushes later). No S5 work
  included.
- Sprint 5 (2026-12-22): F5 Claude Code adapter and harness chat (config
  inventory, native sessions/transcripts, `--` end-of-options command builder,
  incremental stream-json decoder, conversation store/engine, `.harness` tab and
  chat pane, connection detail sheet, deterministic demo, SelfCheck/Help/README).
  724 tests pass on Linux (42 new: ClaudeHarnessConfigTests 6,
  ClaudeTranscriptTests 4, ClaudeStreamDecoderTests 7,
  ClaudeHarnessCommandTests 5, HarnessChatModelTests 6, HarnessDemoTests 4,
  HarnessChatSourceTests 7, CommandOutputFramerTests +2, TabTests +1);
  `Parsed 28 files, 0 failures`; 14 modified tracked / 49 untracked; changes
  left uncommitted at owner request (owner commits/pushes later); no S6 work included.
- Sprint 6 (2026-12-22): F6 Codex adapter and harness chat parity (config
  inventory with TOML subset, native rollout sessions/transcripts, safe
  `exec --json` new/resume builder with leading-dash prompt rejection and
  omitted option-shaped resume IDs, chunk-safe stream decoder, shared S5
  chat/tab/detail branches, deterministic demo, SelfCheck/Help topic 16/README).
  757 tests pass on Linux (33 new: CodexHarnessConfigTests 6,
  CodexRolloutTests 4, CodexStreamDecoderTests 7, CodexHarnessCommandTests 5,
  CodexSourceTests 7, HarnessDemoTests +4); `Parsed 18 files, 0 failures`;
  14 modified tracked / 55 untracked; changes left uncommitted at owner request
  (owner commits/pushes later); no S7 work included.
- Sprint 7 (2026-12-22): F7 Antigravity adapter (capability matrix + limitation
  copy, hooks/MCP/skills/AGENTS presence inventory, check/run/config builders
  with leading-dash rejection and no sessions/resume, headless stream-json
  decoder with plain-text fallback and ask_question notice, shared S5/S6
  chat/pane/detail branches, deterministic demo incl text fallback,
  SelfCheck/Help topic 17/README). 786 tests pass on Linux (29 new:
  AntigravityHarnessConfigTests 6, AntigravityHarnessCommandTests 5,
  AntigravityStreamDecoderTests 7, AntigravitySourceTests 7,
  HarnessDemoTests +4); `Parsed 19 files, 0 failures`; 14 modified tracked /
  60 untracked; changes left uncommitted at owner request (owner commits/pushes
  later); no S8 work included.
- Sprint 8 (2026-12-22): F8 Interactive question foundation + Claude Code
  questions (models/queue/persistence, bidirectional process protocol, Claude
  interactive command/codec/decoder/fallback, SSH interactive runner, question
  card/session/pane wiring, deterministic demo, SelfCheck/Help topic 18/README).
  825 tests pass on Linux (39 new: HarnessQuestionModelsTests 6,
  HarnessQuestionQueueTests 6, ClaudeQuestionCodecTests 7,
  HarnessInteractiveTransportTests 5, HarnessQuestionSourceTests 7,
  ClaudeStreamDecoderTests +3, HarnessChatSourceTests +2, HarnessDemoTests +3);
  `Parsed 27 files, 0 failures`; 14 modified tracked / 69 untracked; changes left
  uncommitted at owner request (owner commits/pushes later); no S9 work included.
- Sprint 8 QA fix cycle 1 (2026-12-23): S8-E1..S8-E5 fixes (pure turn
  coordinator + start lifecycle helper, deferred settlement ordering, deduped
  atomic fallback, SSH close-aborts-startup wiring, sync/stop cleanup, direct
  cancel/cold-load regression assertions). 829 tests pass on Linux (4 new
  regression methods: HarnessDemoTests +1, HarnessInteractiveTransportTests +2,
  HarnessQuestionSourceTests +1); `Parsed 27 files, 0 failures`; 14 modified
  tracked / 69 untracked; uncommitted at owner request; no S9 work included.
- Sprint 9 (2026-12-23): F9 Codex app-server questions (JSON-RPC codec/framer,
  driver, question codec, approvals auto-decline, `sawTurnStarted` exec fallback,
  session Codex branch with shared question queue/card and kind-aware deferred
  replay, demo answer/skip/approval/fallback fixtures, SelfCheck/Help topic
  16/README/Docs). 857 tests pass on Linux (28 new: CodexAppServerTests 6,
  CodexQuestionCodecTests 5, CodexAppServerDriverTests 7,
  CodexQuestionSourceTests 5, HarnessDemoTests +4, HarnessQuestionSourceTests +1;
  SelfCheckTests +1 Apple-only); `Parsed 32 files, 0 failures`; 14 modified
  tracked / 74 untracked; uncommitted at owner request; no S10 work included.
- Sprint 10 (2026-12-23): F10 Antigravity ACP questions (ACP JSON-RPC
  codec/framer and driver, form elicitation mapping/encoding with numeric
  validation and secret masking, permission auto-reject, `sawPromptSent` S7
  headless fallback with protocol/auth no-fallback, ACP session branch with
  shared S8 coordinator/card and kind-aware deferred replay, deterministic ACP
  demo flows, SelfCheck/Help topic 17/README/Docs). 884 tests pass on Linux (27
  new: `ACPClientTests` 7, `ACPQuestionCodecTests` 6,
  `AntigravityACPDriverTests` 7, `HarnessDemoTests` +4,
  `AntigravitySourceTests` +2, `HarnessQuestionSourceTests` +1; `SelfCheckTests`
  +1 Apple-only); `Parsed 39 files, 0 failures`; 14 modified tracked / 78
  untracked; `swift build` exit 0 with 0 warnings; uncommitted at owner request;
  no S11 work included.
- Sprint 11 (2026-12-23): F11 completion notifications: main-agent full completion
  only across OpenCode/Claude/Codex/Antigravity. Pure `CompletionNotificationGate`
  and `OpenCodeCompletionClassifier`, completion side-channels in the
  Claude/Codex/Antigravity/ACP decoders and drivers, session/AppModel/TurnNotifier
  wiring, visible/tap/clear keys, SelfCheck/Help topic 7+18/Settings/README/Docs,
  Source tests and demo tests. 919 tests pass on Linux (35 new + `SelfCheckTests`
  +1 Apple-only); `Parsed 51 files, 0 failures` (historical record said
  `Parsed 50 files, 0 failures`); 19 modified tracked / 81 untracked;
  `swift build` exit 0 with 0 warnings; `git diff --stat 2dbb170` =
  `19 files changed, 1660 insertions(+), 51 deletions(-)`; uncommitted at owner
  request; S11 historical `no S12 work included`.
- Sprint 11 QA fix cycle 1 (2026-12-23): fixed S11-E1 (Claude/Codex nil-exit
  fallback emits `.mainFailed`, no notify, legacy stream events preserved),
  S11-E2 (Codex exec collab started id tracked), S11-E3 (Stop `.mainCancelled`
  before increment; key/decision cleared after Stop steps), S11-E4 (scoped
  CodexAppServer parentWoke assertions and real Help topic content checks).
  Added 3 regression Linux methods; 922 tests pass, `Parsed 51 files, 0
  failures`, 19 modified tracked / 81 untracked, build exit 0 with 0 warnings;
  red→green mutation run produced 6 failed tests / 16 assertion failures before
  restore; uncommitted at owner request; S11 historical `no S12 work included`.
- Sprint 12 (2026-12-23): F12 harness board integration and docs close-out.
  `HarnessTarget.harness(conversationID:connectionID:)`, `HarnessBoardInput`,
  builder `items(openCode:local:harness:)`, AppModel `harnessBoardInputs`
  dedupe/live/stored-failure formulas, `openHarness(.harness)` focus/open with
  live connectionID, HarnessChatPane deferred pending-question scroll, SelfCheck
  board check, Help topic 11 harness sentence, README close-out and Docs
  research/provider/notification/unverified/index sections. 929 tests pass on
  Linux (7 new: HarnessBoardBuilderTests 3, HarnessBoardSourceTests 2,
  HarnessSourceTests 1, HarnessChatSourceTests 1); `Parsed 56 files, 0
  failures`; 22 modified tracked / 81 untracked; `swift build` exit 0 with 0
  warnings; actual diff stat recorded in the S12 section; uncommitted at owner
  request; no S13 work included.
- Sprint 13 (2026-12-23): F13 final validation and polish, no new features.
  `swift test (run 1)` and `swift test (run 2): exit 0, 929 tests, 0 failures`;
  `swift build: exit 0` with 0 core/library warnings and pre-existing test-target
  warnings (`PermissionAlertsTests`, `GitDemoFixturesTests`); library
  `-Xswiftc -warnings-as-errors` exit 0; cumulative parse 56 files (`Parsed 56
  files, 0 failures`); actual `git diff --stat 2dbb170` recorded in S13
  (`22 files changed, 2339 insertions(+), 62 deletions(-)`); scope 22 modified
  tracked / 81 untracked; `git rev-parse HEAD: 2dbb170` (`no new commits`);
  uncommitted at owner request; no commits/push; S12-M1 fixed (`29 modified
  Swift files`); review/question/notification checklists recorded with
  pre-existing/accepted-by-design exceptions; S13 threshold left to fresh
  Evaluator; no S14 work included; roadmap complete (S1–S13).

### Sprint 14 — OpenCode harness and CLI server modes (F14)

Scope: keep the existing SSH harness modality for Claude Code, Codex and
Antigravity and add OpenCode as a fourth CLI harness kind next to them; treat
every CLI service through the persistent server protocol it exposes (Claude
Code interactive stream-json, Codex `codex app-server`, Antigravity `agy acp`,
OpenCode `opencode acp`) while OpenCode keeps its HTTP server modality
(`opencode serve`) in **Servidores de OpenCode**; add tests that exercise each
service check and server-mode command/protocol; leave zero build warnings or
errors.

Frozen decisions implemented:

- `HarnessKind.cliKinds` is `[.claudeCode, .codex, .antigravity, .openCode]`;
  `.openCode` is a CLI kind with default command `opencode`, capabilities
  (`supportsNativeSessions: false`, structured stream/headless prompt,
  questions and multi-select, postures `readOnly`/`workspaceWrite`,
  configSources `AGENTS.md`, `opencode.json`,
  `.config/opencode/opencode.json`, `.agents/skills`) and remains the OpenCode
  server board kind unchanged.
- `HarnessServerMode` (`streamJSON`, `appServer`, `acp`, `http`) declares each
  server mode and its subcommand; `HarnessKind.serverModes` maps Claude Code to
  `[.streamJSON]`, Codex to `[.appServer]`, Antigravity to `[.acp]`, OpenCode
  to `[.acp, .http]` and Local model to `[]`; `serverMode` is the first one and
  `HarnessConnection.serverMode` exposes it to the detail sheet and check copy.
- New pure `QuackCode/Models/OpenCodeHarness.swift` (registered in
  `coreSources`): `OpenCodeHarnessCommandBuilder` (`acp`, `run --format json`
  with optional `--model` and quoted prompt, config discovery script),
  `OpenCodeConfigParser` (`AGENTS.md` presence, `opencode.json`/`jsonc`
  `model` and `mcp` names/transports only — never headers, environment,
  tokens or commands — and skills frontmatter, 64 KB/file, 256 KB total,
  50 skills/root), prompt validation rejecting leading `-`, and
  `OpenCodeStreamDecoder` for JSON events (`step_start`, `text`, `tool_use`,
  `step_finish`, `result`, `error`) with plain-text fallback, malformed/empty/
  exit/cancel handling and completion events.
- `HarnessStreamDecoderBox` gained `.openCode(OpenCodeStreamDecoder)`.
- `HarnessChatSessionModel` routes `.openCode` to the ACP server-mode path
  (`opencode acp`) with `CompletionTurnKey.openCodeHarnessACP` and falls back
  once to `opencode run --format json` with
  `CompletionTurnKey.openCodeHarnessHeadless`; ACP questions reuse the shared
  question card, permissions are rejected automatically, and deferred events
  dispatch ACP for `.antigravity` and `.openCode`.
- `AppModel+Harness` accepts `.openCode` in new conversations and config
  discovery (`OpenCodeHarnessCommandBuilder.config` /
  `OpenCodeConfigParser.inventory`); native session listing stays
  Claude/Codex-only. The detail sheet supports OpenCode, shows its limitation
  note and `Modo servidor / Server mode`, and `HarnessConnectionsSheet` reports
  the server mode after a successful check. `SettingsView` copy and Help topic
  19 describe the fourth kind.
- `TurnNotifier` routes OpenCode harness completions through the harness
  userInfo (`turnConversationID`/`turnConnectionID`) while OpenCode server
  sessions keep `turnSessionID`; README, SelfCheck and `SelfCheckTests` mirror
  the new OpenCode check.

Files created: `QuackCode/Models/OpenCodeHarness.swift`,
`Tests/QuackCodeCoreTests/HarnessServerModeTests.swift`.

Files modified: `Package.swift`, `QuackCode/Models/HarnessConnection.swift`,
`QuackCode/Models/CodexHarness.swift`,
`QuackCode/Models/CompletionNotificationGate.swift`,
`QuackCode/Support/HarnessDemoFixtures.swift`, `QuackCode/Support/SelfCheck.swift`,
`QuackCode/Support/TurnNotifier.swift`, `QuackCode/Chat/HarnessChatSessionModel.swift`,
`QuackCode/Chat/HarnessChatPane.swift`, `QuackCode/Store/AppModel+Harness.swift`,
`QuackCode/Views/HarnessConnectionDetailSheet.swift`,
`QuackCode/Views/HarnessConnectionsSheet.swift`, `QuackCode/Views/SettingsView.swift`,
`QuackCode/Views/HelpSheet.swift`, `README.md`,
`Tests/QuackCodeCoreTests/HarnessServerModeTests.swift` (new),
`Tests/QuackCodeCoreTests/SelfCheckTests.swift`,
`Tests/QuackCodeCoreTests/HarnessConnectionValidationTests.swift`,
`Tests/QuackCodeCoreTests/HarnessConnectionStoreTests.swift`,
`Tests/QuackCodeCoreTests/HarnessChatModelTests.swift`,
`Tests/QuackCodeCoreTests/HarnessQuestionSourceTests.swift`,
`Tests/QuackCodeCoreTests/HarnessSourceTests.swift`,
`Tests/QuackCodeCoreTests/HarnessBoardSourceTests.swift`,
`Tests/QuackCodeCoreTests/CodexQuestionSourceTests.swift`, and this document.

Verification evidence (macOS, Xcode toolchain):

- `swift test`: exit 0, `Executed 1023 tests, with 0 failures` (10 new:
  `HarnessServerModeTests` 9, `SelfCheckTests.testOpenCodeHarnessCheckIsPresentAndPasses`
  1). The new suite verifies the check script/parser and validation for all four
  CLI services, each server-mode command builder (`claude` stream-json,
  `codex app-server`, `agy acp`, `opencode acp` and OpenCode's `.http` mode),
  the OpenCode ACP handshake/question/completion demo flow and headless
  fallback, OpenCode config parsing without secrets, run-script quoting and
  injection rejection, decoder structured/plain/malformed/error/cancel paths,
  and the OpenCode harness completion gate keys.
- `xcodebuild -project QuackCode.xcodeproj -scheme QuackCode -configuration Debug
  -destination 'generic/platform=iOS Simulator' -derivedDataPath
  build/DerivedData CODE_SIGNING_ALLOWED=NO build`: `BUILD SUCCEEDED`, 0
  warnings and 0 errors (clean build verified before final run).
- Local service checks on the build machine: the check script produced
  `DIR_OK`, `CMD` and `VERSION` for the installed `claude` (2.1.336) and
  `opencode` (1.17.7) binaries, and `opencode acp` answered `initialize` with
  `protocolVersion: 1` and `agentInfo.name: "OpenCode"`; `codex` and `agy` are
  not installed on this machine, so their live binaries stay unverified and
  their servers are covered by the command builders/drivers and fixtures.

### Sprint 15 — Harness live test environment (F15)

Scope: create a repeatable environment that installs every harness QuackCode
drives and tests the real binaries whenever the harness integration changes,
and keep the build warning-free.

Implemented:

- `Docs/scripts/harness-test-env.sh`: installs Claude Code (official installer),
  Codex (native platform binary from the npm registry tarball), Antigravity CLI
  (official installer) and OpenCode (official installer) into an isolated
  directory (`$QUACKCODE_HARNESS_ENV`, default `~/.cache/quackcode-harness-env`),
  verifies each `--version`, and runs `swift test` with `PATH` prefixed by the
  isolated bin directory and `QUACKCODE_LIVE_HARNESSES=1`; supports `install`,
  `test`, `all`, `clean`, `--force` and Swift test arguments after `--`.
- `Tests/QuackCodeCoreTests/HarnessLiveTests.swift`: live checks skipped in the
  normal offline `swift test` run. With `QUACKCODE_LIVE_HARNESSES=1` it verifies
  for all four CLI kinds that the binary reports its version, the generated
  check script succeeds and parses (`command -v`, `--version`), each server-mode
  handshake answers (Claude Code interactive stream-json emits `system/init`;
  `codex app-server` answers `initialize`; `agy acp` and `opencode acp` answer
  ACP `initialize` with protocol version 1, keeping stdin open for async server
  startup), and each configuration-discovery script prints its sentinel and
  reports `AGENTS.md`. Child processes run with isolated temporary
  `HOME`/`CODEX_HOME`/`CLAUDE_CONFIG_DIR`/XDG directories, so no user config or
  API credentials are used.
- `.github/workflows/harness-live.yml`: triggered on pushes and pull requests
  that touch harness models, chat/session/store/support/views, harness tests,
  the script, `Package.swift` or the workflow itself, plus manual dispatch;
  caches the isolated harness directory and runs
  `Docs/scripts/harness-test-env.sh all`.
- README documents the script, the skipped-by-default contract and the workflow.

Verification evidence (macOS, Xcode toolchain):

- `QUACKCODE_HARNESS_ENV=build/harness-env Docs/scripts/harness-test-env.sh
  install`: installed Claude Code 2.1.352, Codex 0.180.0, Antigravity CLI 1.6.4
  and OpenCode 2.6.7 in the isolated environment and verified every `--version`.
- Live suite: `HarnessLiveTests` 4 tests, 0 failures against those four real
  binaries (versions, check scripts, config scripts and all four server-mode
  handshakes, including the OpenCode v2 ACP server).
- `Docs/scripts/harness-test-env.sh test`: exit 0, `Executed 1027 tests, with 0
  failures` with the four live tests running against the installed binaries
  (`testEveryHarnessIsInstalledAndReportsItsVersion`,
  `testCheckScriptSucceedsForEveryInstalledHarness`,
  `testEveryHarnessAnswersItsServerModeHandshake`,
  `testConfigDiscoveryScriptsRunForEveryInstalledHarness`).
- Normal offline `swift test`: exit 0, `Executed 1027 tests, with 4 tests
  skipped and 0 failures` (the live tests skip unless
  `QUACKCODE_LIVE_HARNESSES=1`).
- Clean builds: `swift package clean && swift build --build-tests` → Build
  complete with 0 warnings and 0 errors; `xcodebuild ... clean build` →
  `BUILD SUCCEEDED`, 0 warnings and 0 errors.

### Sprint 16 — Review fixes and stronger live checks (F16)

Follow-up review after the live environment was in place:

- Added `ACPModePolicy`: OpenCode ACP uses `plan` for read-only and `build`
  for workspace edits (OpenCode rejects `accept-edits` with `-32602`, which
  caused a spurious mode notice on every workspace-write turn); Antigravity
  keeps `plan` / `accept-edits`. `ACPClientDriver`, the demo ACP fixture and
  the new tests use the policy.
- OpenCode configuration discovery now reads `XDG_CONFIG_HOME/opencode` (with
  `~/.config/opencode` as fallback) and the JSONC parser strips `//` and
  `/* */` comments outside strings plus trailing commas before `}` or `]`, so
  a real `opencode.jsonc` parses instead of showing as unreadable.
- `HarnessLiveTests` now also sends `session/new` after ACP `initialize`
  (requiring a real `sessionId` from OpenCode and accepting Antigravity's
  auth-required answer without credentials), checks that the OpenCode config
  script reads `XDG_CONFIG_HOME`, and the unit suite covers the actual
  OpenCode v2 `run --format json` event shape with its token usage fields.

Verification evidence (macOS, Xcode toolchain):

- `Docs/scripts/harness-test-env.sh test`: `Executed 1030 tests, with 0
  failures` (4 live harness tests against Claude Code 2.1.352, Codex 0.180.0,
  Antigravity CLI 1.6.4 and OpenCode 2.6.7).
- `swift test` offline: `Executed 1030 tests, with 4 tests skipped and 0
  failures`.
- Clean `swift package clean && swift build --build-tests`: Build complete,
  0 warnings and 0 errors. Clean `xcodebuild ... clean build`: BUILD
  SUCCEEDED, 0 warnings and 0 errors.

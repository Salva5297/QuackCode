# QuackCode for iOS

iOS client for an **OpenCode v2** server on the local network or over a VPN. It
organises the work in tabs: each tab is a chat with the agent, a real terminal on
the server or a web browser. The interface follows OpenCode's web visual system:
near-black canvas (`#0A0A0A`), a single monospaced typeface, 1 px rules instead
of shadows, 2–6 px corners and one blue accent used sparingly. The icon is
QuackCode's mascot. Settings → Estilo de color offers seven palettes —OpenCode,
QuackCode, Terminal, Nord, Drácula, Gruvbox and Paper, the only light one— and
redraws every screen at once. Settings → Idioma switches the whole app between
Spanish and English immediately, including the errors already on screen.

## Screens

| Chat | Terminal | Browser |
| --- | --- | --- |
| ![Chat tab](Docs/screenshots/chat.svg) | ![Terminal tab](Docs/screenshots/terminal.svg) | ![Browser tab](Docs/screenshots/browser.svg) |

> These images are the interface views included in the repository and reproduce
> the implemented design. The app is built and runs in the simulator from this
> chat or on your iPhone with the install link.
>
> The pairing and sessions screens are representations of the design, not device
> screenshots. The real captures in
> [`Docs/screenshots/png/`](Docs/screenshots/png/README.md) show the same
> sample chat and file viewer that the built-in demo opens: tap **Try the
> demo** on the first screen and they are there with no server.

| Pair with QR | Server sessions |
| --- | --- |
| ![Pairing scanner](Docs/screenshots/pairing.svg) | ![Server sessions](Docs/screenshots/sessions.svg) |

| Server files | Code viewer |
| --- | --- |
| ![File tree](Docs/screenshots/files.svg) | ![Viewer with syntax highlighting](Docs/screenshots/viewer.svg) |

| Settings and self-checks | Logic tests |
| --- | --- |
| ![Settings](Docs/screenshots/settings.svg) | ![swift test output](Docs/screenshots/tests.svg) |

> The files, viewer, settings and tests screens are representations of the
> design. The `swift test` output is the repository's own suite.

Every screen also has its **closed** (outer) and **open** (inner) snapshot on
the iPhone Duo, with the microphone among them:
[Snapshots of the iPhone Duo](Docs/snapshots/README.md).

While the agent works, the **turn bar** stays fixed between the header and the
conversation: it says the phase, the action of the moment and how long it has
been running, and the header's **stop** button lets you stop it. These are its
states:

![Turn bar states](Docs/screenshots/activity.svg)

## Requirements

- Xcode 27.1 or later.
- iOS 18.0 or later. The app adapts to foldables: the outer screen is
  compact and shows a single tab, the inner display in portrait also shows a
  single tab, and only the wide inner display can pin a second tab beside it.
- An OpenCode v2 server reachable from the iPhone, for a real server:

  ```sh
  opencode serve --hostname 0.0.0.0 --port 4096
  ```

  It is optional: the built-in demo runs a sample server inside the app, so
  every feature can be tried with no computer (see [Built-in demo](#built-in-demo)).

- To try the browser, a service listening on a reachable interface (for example
  `0.0.0.0:3000`). `localhost` on the iPhone is the iPhone itself; the demo
  serves its own page for the browser.

## Installation and first launch

With FreeMilk's install link: open it on the iPhone, confirm the installation
and, if iOS asks, trust the developer in
*Settings → General → VPN & Device Management*.

From Xcode: open `QuackCode.xcodeproj`, choose the **QuackCode** scheme and an
iPhone or iPad simulator, and press Run. For a real iPhone select your team in
*Signing & Capabilities* (the bundle id is `com.salva.QuackCode`).

When you open the app for the first time:

1. On the computer, start the server with `opencode serve` (see above) and show
   the pairing QR with `sh Docs/scripts/pair-qr.sh`. It needs `qrencode`
   (`brew install qrencode`); without it, the script prints the link.
2. On the iPhone, tap **Scan server QR** and point the camera at the QR. The app
   shows the server it found: confirm with **Add and connect**.
3. If you cannot scan, paste the `opencode://pair…` link with **Paste link**,
   upload a photo of the QR with **From photo** or type the details with
   **Manual**.
4. Open your first session with **New session** or pick an existing one in
   **Server sessions**.

Any server can also be added by hand from *Settings*.

### Connecting over Tailscale

If the computer and the iPhone are on the same Tailscale network, no user or
password is needed: the VPN already encrypts and authenticates the connection.

1. Turn on Tailscale on the computer and on the iPhone.
2. Publish the server over HTTPS, which is the most reliable way:

   ```sh
   opencode serve --hostname 127.0.0.1 --port 4096
   tailscale serve --bg 4096
   ```

   `tailscale serve status` shows the resulting address, of the form
   `https://my-machine.my-tailnet.ts.net`, and with it any device on the tailnet
   can reach the server even if port 4096 is not open.
3. Connect the iPhone. There are two ways:

   - **Connect link** (recommended): generate one with `make v2-pair`, which
     prints an address of the form
     `https://my-machine.my-tailnet.ts.net/auth/connect/<code>`. Copy it
     **whole, with the code**: without the last segment the server answers 404.
     The code expires in **5 minutes** and works only once, so paste it into the
     app without opening it in Safari first (if you open it in the browser, it
     uses up the code and you have to generate another one).
   - **Repository QR**: `sh Docs/scripts/pair-qr.sh` uses, in this order, the IP
     you pass it, the HTTPS address from `tailscale serve`, the Tailscale
     `100.x` address and the local network IP. It also accepts the connect link
     as its first argument
     (`sh Docs/scripts/pair-qr.sh "https://…/auth/connect/<code>"`) or in
     `OPENCODE_CONNECT_URL`, and then the QR is that link.

4. On the iPhone, use **Scan QR** or **Paste link** with the connect link. The
   app redeems it for the server's session cookie and saves the server; from then
   on it asks for neither user nor password. The start screen and
   *Settings → Connection* show the Tailscale status; **Check Tailscale** looks
   at it again.

If the code has expired, the app says so and all you need is to generate another
one with `make v2-pair`. A link without the code is rejected when pasted,
instead of trying the base address (which answers 404).

With Tailscale on, the app needs no user or password even when you are away from
home. Since the server runs without a password, use it only with Tailscale on and
without exposing the port outside your network. If you would rather not use
`tailscale serve`, make it listen only on the Tailscale address:

```sh
opencode serve --hostname "$(tailscale ip -4)" --port 4096
```

In the **Server** section (or in *Settings*), **Open OpenCode's settings** opens
the server's web UI in a browser tab, which is where its settings live. If the
address is a MagicDNS name (`…ts.net`), it is opened over HTTPS. When that tab
is already open, even after navigating inside the same server, the button goes
back to it instead of opening a second one.

If the app answers **401 Authentication required**, the server requires its own
password: Tailscale encrypts and limits who gets there, but it does not replace
OpenCode's authentication. Start the server without
`OPENCODE_SERVER_PASSWORD`, type it in *Settings* or include it in the QR with
`OPENCODE_SERVER_PASSWORD=… sh Docs/scripts/pair-qr.sh`. When the server stops
asking for it, the app retries without it and forgets the one it had saved.

The password is stored in the iPhone's Keychain, never in plain text, with
`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`: it does not travel in a
device backup or to another iPhone. Entries saved by earlier versions keep the
old accessibility attribute until they are written again.

App Transport Security keeps the local network exception (LAN `IP` addresses,
unqualified names and `.local`) and the web content exception for the browser;
there is no global `NSAllowsArbitraryLoads`. Two scoped exceptions in
`NSExceptionDomains` cover the user's Tailscale VPN, whose WireGuard tunnel
encrypts the connection: the Tailscale address ranges (`100.64.0.0/10` and
`fd7a:115c:a1e0::/48`) and its MagicDNS names (`ts.net` with its subdomains,
so `spark-d645.tail1c8043.ts.net` loads over `http://`). Plain HTTP to any
other public host name therefore needs HTTPS (or its own scoped exception).
Because Basic Auth over `http://` sends the password without encryption,
Settings, Server, the pairing sheet, the local models form and the Git host
form show a warning when a password, key or token is set on an `http://`
address outside Tailscale.

## Usage guide

### Built-in demo

The first screen offers **Try the demo** next to the pairing options: it starts
a small sample OpenCode server inside the app, on the loopback interface, and
opens the sample chat **Prepare the 1.0 release**. No computer, account or
network is needed, and nothing leaves the iPhone.

- **Chat**: the sample chat shows a finished turn with an **EDIT** step and a
  Markdown answer with a Swift code block and **Copy**. Send any message and
  the demo asks permission to run `swift test` (**Once**, **Always**,
  **Reject**), shows the running step and answers with Markdown; background
  the app to see the end-of-turn notification and the Dynamic Island (always
  after the main agent's final round, not when a subagent ends).
- **Terminal**: **+ → New terminal** opens the demo terminal in `/Demo`; it
  answers `help`, `ls`, `cat README.md`, `pwd`, `whoami`, `echo`, `swift test`,
  `date`, `clear` and `exit` (Ctrl+C interrupts the line, Ctrl+D closes it).
- **Files**: the **Files** section shows the sample project in `/Demo`, with
  `QuackCode/Files/FilePane.swift` in the code viewer (line numbers, syntax
  highlighting, **Copy**) and `README.md` in the Markdown preview. **Go to**
  also switches to the server root, where `/Demo` is listed.
- **Browser**: **+ → New browser** opens a sheet whose address field starts
  empty with a placeholder; in the demo tap **Use the demo page** to fill the
  demo page and then **Open**. The page explains what can be tried and has a
  button that answers. **Open the server's web UI** (Settings or Server) opens
  the same page.
- **Sessions** (list icon in the top bar): three sample sessions are there,
  with copying the identifier, selecting several and deleting.
- **Server** and **Settings** show **Local demo** and **Exit the demo**; the
  demo banner in the Session section also has **Exit**. Exiting switches to
  another saved server or returns to the first screen, without touching real
  servers or their passwords.
- The chat, model, agent, command, permission, files, terminal, Dynamic
  Island and notification paths are the same as a real server's: the demo
  speaks the same OpenCode v2 endpoints on `http://127.0.0.1:<free port>`, and
  the saved server is marked as the demo so the app starts it again and moves
  saved demo browser tabs to its new port after a relaunch.
- `opencode://demo` opens the demo as well, for a link from Notes or a
  Shortcut.
- The demo's texts follow the app's language; its project, chats and terminal
  output are sample data.

### Sections

The system tab bar has four sections:

- **Session**: the chat, terminal, browser and file tabs, with their tab strip
  and the actions in the navigation bar.
- **Files**: the tree of everything the server can read, from the system's `/` root
  or from the folder you set in *Settings → File tree root*, which is not just a
  starting point: the tree does not go above it. It is a real tree: each folder
  expands with its chevron and its children are requested only when it opens (and
  cached while the section stays open), so a huge folder does not hold up the
  rest. Tapping a file opens it in a code tab of the **Session** section, with
  line numbers and syntax highlighting. Markdown files open in the **preview**
  (with their code blocks highlighted) and from there you switch to the source.
  Long-press a folder to open a terminal in it. Opening a file loads it by
  itself: a transient failure (network, timeout or 5xx) is retried once, an
  in-flight load is shared by the view and the tab, and a cancellation is not
  shown as an error. **Retry** only appears when the server really cannot read
  the file (for example a 404 or 403).
- **Server**: connection, saved servers, Tailscale status and the button to open
  OpenCode's settings.
- **Settings**: servers, URL, password, default folder and internal self-checks.

On the iPhone Duo that bar, and the navigation bar buttons of each section,
appear in the vertical rail on the right.

### Tabs

The top strip (or the bottom one on the outer screen) shows every open tab with
a status dot and, where it applies, the number of unread messages.

- **+** opens the menu: new chat session, the **Harness board** (*Tablero de arneses* — active OpenCode chats, local model conversations and harness conversations with pending questions, needs-you first), local model chat, new terminal, new terminal over SSH, new browser, **GitLab / GitHub CLI** (*GitLab / GitHub CLI*), **Arneses CLI** (*CLI harnesses*), the **Servidores** list (OpenCode servers and SSH servers in two separate lists) or reopen the terminals that are still alive on the server.
- Tap a tab to activate it; tabs and their order are kept across launches.
- Long-press a tab to see its menu: close, close and terminate (terminals only),
  move left or right, or open beside. When the screen turns tall or compact
  (the outer display or the inner display in portrait) only the active tab is
  shown —a second pane is never stacked below it— and the split comes back when
  the window is wide again.
- Closing a tab closes neither the session nor kills the terminal. **Close and
  terminate** does call `DELETE /api/pty/{id}`.
- A saved Claude Code, Codex, Antigravity or OpenCode connection's **Nueva conversación / New conversation** opens a
  harness tab (`Arnés` / `Harness`); closing it keeps the conversation saved.

### Servers

- You can save several computers of both kinds, **OpenCode servers** and
  **SSH servers**, on the device. A new server of either kind is saved with
  its password in the Keychain (this device only): an OpenCode server when it
  is added with its QR or link, or with **Save and reconnect** in Settings;
  an SSH server when **Save SSH server** is on in **Terminal over SSH**.
- The top bar server menu shows **two server lists**: **Servidores de
  OpenCode** and **Servidores SSH** (tap an OpenCode server to switch, or an
  SSH server to open its terminal), next to **Terminal SSH…**, **Añadir
  servidor con QR**, **Gestionar servidores** and **Ajustes del servidor**.
  The **+** menu's **Servidores** entry opens the same lists in a dedicated
  sheet, where both kinds can be opened, switched, added and forgotten.
- The sample addresses in the fields are neutral (`0.0.0.0` and `usuario`), so
  no real IP or account is shown by default.
- The active OpenCode server's name appears in the top bar: tap it to switch
  server or add another one. Each OpenCode server keeps its own tabs and its
  password in the Keychain. Switching server saves the previous one's tabs and
  restores the new one's.
- **Share QR** (in *Settings → OpenCode servers*) shows the active server's QR
  so you can add it on another iPhone. You can leave the password out of the
  code.
- Long-press an **OpenCode server** in *Settings* to forget it: its Keychain
  entry, its workspace and its session cookies in `HTTPCookieStorage.shared`
  are removed.
- Saved **SSH servers** appear in *Settings → SSH servers* and in the saved
  list of **Terminal over SSH**. Tap one to open its terminal directly (or to
  fill the SSH sheet); long-press or use its trash button to forget it. Its
  password is removed from the Keychain only when no open tab is using the
  profile; an open SSH tab keeps working after the saved entry is forgotten.
  The SSH sheet stays on the same saved server while its checkmark is selected,
  so editing its host, port or user updates that entry; **New** clears the
  fields to save another one.

Accepted QR formats: the connect link `https://…/auth/connect/<code>`, an
`opencode://pair?url=…&password=…` link, the address alone
(`0.0.0.0:4096`), a JSON with `url`, `user` and `password`, or the text
`opencode serve` prints. The connect link is redeemed when it is added and leaves
the session cookie; the rest use the address and, if there is one, the server's
password. If you scan a link with the iPhone camera, iOS offers to open OpenCode
and the server is registered.

### Sessions

- **Server sessions** (list icon in the top bar) reopens the sessions that
  already exist on the computer. If one already has a tab, it is focused.
- Each session in that list shows its identifier under the title. Long-press a
  session and choose **Copy identifier** to paste it into another session's chat
  and cite it.
- **Select** (in that same list) marks several sessions with a tap — **All** does
  too — and **Delete (n)** removes them from the server at once, with their
  child sessions, after confirming.
- Long-press a session to delete it: a menu appears with **Delete session** and,
  once confirmed, it is removed from the server (with its child sessions) and its
  tab is closed if it was open.
- Pull down in a chat to reload it from the server.
- Long-press a message to copy it.
- Every code block in the agent's answer —and in the Markdown preview— has a
  **Copy** button that copies the whole block to paste it into the composer,
  the terminal or anywhere else; it changes to **Copied** for a moment.
- Long-press a tab to **Rename…**: the name is stored in the tab and, for a
  chat, it is also sent to the server (`PATCH /api/session/{id}`) so the session
  list shows it. An empty name brings back the server's title.

### Chat

Each chat tab is an OpenCode session.

- Type in the bottom composer: the arrow sends the message and Return adds a new line.
- Above the composer, three menus choose what the server uses: **agent**
  (every agent the server publishes: `build`, `plan` and the ones you install,
  with the subagents in a section of their own and **Reload agents** at the
  end), **model** (the ones the server publishes, grouped by provider) and
  **power level** (`default`, `low`, `high`, `max`…), which appears only if
  the model has variants. The change is sent to the server and applies to the
  following turns. A new chat is created already on the agent, model and power
  level used last: they travel in `POST /api/session` and, if the server
  ignored them, are applied afterwards with their own routes.
- The catalogue (models, agents and commands) is read when the app opens, when
  it comes back to the foreground, when a chat is opened (at most every 8 s) and
  when the server announces a change (`agent.updated`, `model.updated`,
  `provider.updated`, `config.updated`, `location.shutdown`): an agent installed
  with the app open appears without restarting it. The agents are read for the
  app's folder and for the server's own, and both lists are merged, because a
  server loads a location's agents only for that location and the first answer
  can carry the built-ins alone.
- The event stream asks only for event names the server knows: `GET /api/event`
  accepts its list of types and answers **400** with anything else (the old
  `location.reload` did, leaving the app with no events at all and «No se pudo
  abrir el flujo de eventos» in **Server → Acciones**). If a server still
  refuses the list, the stream is opened again with no filter and the app sorts
  what arrives.
- Type `/` in the composer (or tap the slash button) and the list of the
  server's slash commands appears with their description, next to the app's own:
  **/compact** (compacts the conversation) and **/new** (opens a session).
  Choosing one completes the text and, when sent, it runs on the server instead
  of being sent as a message to the agent: `/compact` with
  `POST /api/session/{id}/compact` and body `{"delivery": "steer"}` —the schema
  only allows `id` and `delivery`, and any other key answers 400—, and the rest
  with `POST /api/session/{id}/command`. The summary is shown in the thread
  while it happens, with its loading symbol, and it says the error if it fails.
- Tapping anywhere else in the chat (messages, header) dismisses the keyboard;
  dragging the conversation does too.
- The header says the turn's phase, not just `running`: **Preparing**,
  **Thinking**, **Writing answer**, **Preparing `bash`**, **`bash` running**,
  **Waiting for permission**, **Waiting for a form**, **Compacting context**,
  **Retry 2**, **Finishing**, **Error** or **Interrupted**; and `ready` when
  nothing is running. The **stop** button in the header appears only while
  there is something to interrupt. The phase is also corrected by what the
  thread itself says: as soon as the agent's message arrives closed and with no
  step in progress, the session goes to `ready` even if the server's end notice
  never arrives.
- The thread is read in the order it happened: first your prompt and then the
  agent's work. The server does not always return messages in order, so the app
  sorts them by creation time and, when two share a time, the user's prompt goes
  before the answer.
- While the agent works, a fixed bar between the header and the conversation
  shows the phase, the action of the moment —the command, the path, the pattern
  or the error, truncated in the middle—, the elapsed time, the files touched and
  the step's tokens. It is tinted by the moment: amber when it waits for a
  permission, a form or a retry, green when the turn closes. Tapping the bar
  jumps to the current step; long-pressing it copies its detail.
- Steps arrive through the server's event stream and are drawn instantly, with
  their loading symbol: what the agent thinks, the tool it is preparing —with its
  half-written input, exactly as it is typed— and the text it is composing. The
  thread that `/message` returns is still the truth: it is what is read, copied
  and survives a reconnection, so it is polled every 1.5 s while the turn runs
  **and until its answer is in the thread**, even if the end notice is missed,
  and the stream only fills in what has not arrived yet. The thread is asked
  newest first (`order=desc&limit=200`), so a long conversation still gets its
  new messages.
- Each turn carries its number: the end notice of a finished turn never closes
  the next one, which used to leave every other turn «en espera» with no
  result until another prompt was sent. The stream and the notice are left
  behind when a turn starts.
- The last reading of each chat is kept in the app's caches folder (not in a
  backup): when the app comes back, the thread shows at once from that reading
  while the server is read again. A single empty reading does not wipe a chat
  that already has messages, so returning to the app no longer makes the chat
  disappear and appear again. Deleting the session removes its cache.
- Subagents run in the background in child sessions: the parent can end its
  round while they work, and each child sends its reply to the parent as a
  synthetic `<background-result kind="subagent">` message and wakes it when it
  goes idle. The chat stays in progress while a subagent works —the bar says
  **Esperando a los subagentes**— and does not finish when the subagent ends,
  not even if the main agent is still executing a round: the report has to
  wake it for one last round, and the turn ends only when that final round
  ends (or when its answer is already in the thread after the report). The
  end-of-turn notification follows the same rule: a subagent ending never
  sends it. `TurnGate` holds that decision and `ChatRunState` reads the
  report and final answer from the thread. The parent relation comes from
  `session.created` (`parentID`) and from `GET /api/session?parentID=…`;
  `GET /api/session/active` rebuilds which subagents are working on reconnect
  or when a chat opens, and `session.synthetic` / `session.inbox.delivered`
  bring the report into the thread. Forks are child sessions too, but they
  are not subagents.
- If the server sends nothing for more than 20 s, the bar says so —"no news 25 s"
  — instead of pretending the agent is still working.
- When it ends, the steps fold on their own to leave the conversation clean.
- The end notice may arrive **before the final message**: the thread is read a
  few more times, a little apart (up to 20 s, saying **Finishing**), and the
  turn is not released until it carries the answer. A message that arrives with
  nothing written yet closes nothing. What already came through the stream stays
  on screen until the thread has it, so a turn is never shown finished with
  nothing in it; if the server never sends it, the chat says so instead of
  staying silent. A turn that failed or was stopped does not wait.
- A running tool does not fold: it shows its command and the output as it
  arrives —the last 12 lines, so it does not drag the view with 10,000—, with
  **View all** in a sheet. If it fails, it expands on its own and turns red.
- The agent's steps (reasoning, tools and shell commands) are foldable blocks:
  they expand on their own while they work and, once finished, **a tap anywhere
  in the block** opens or closes them, not only the arrow. Folded, they show the
  step's first line, so you recognise what it did without taking up the screen.
- Next to the commands button there is a **context** button: it shows what the
  context occupies and what fits (`24.3k/200k`, from which the remainder is
  deduced) and turns amber from 70 % and red from 90 %. Tapping it unfolds what
  is used, what is left and the percentage, and **Compact the conversation**,
  which does the same as `/compact`. What is used comes from the tokens of the
  agent's last turn (input plus cache read plus output), counted since the last
  compaction; the limit, from `limit.context` of the chosen model, and if the
  server does not publish it only the used tokens are shown. The same usage is
  the 2 pt rule under the chat's title (see [Design](#design)).
- Your prompt and the agent's answer are always separate blocks and never fold:
  the answer stays in view, apart from the process that produced it, in its own
  panel framed in the accent colour with its **Answer** label on top and no
  vertical rule on the left; the foldable reasoning, tool and shell steps keep
  their own compact format. The answer is **always** interpreted as Markdown —headings,
  lists and task lists, quotes, tables with the delimiter's alignment, and
  highlighted code blocks—, like the preview of a file: while
  the agent writes it is split a moment after the last change, and at once when
  the turn closes. A text block carried by a tool or system row follows the same
  rule: it is drawn as an expanded answer block outside the foldable steps;
  only reasoning, tools and shell output fold. Every code block keeps the
  command exactly as written and offers **Copy**.
- When the agent asks for permission an amber card appears with **Once**,
  **Always** and **Reject**. If it is waiting for the answer to a server form,
  the chat shows the pending question in a notice above the composer.
- Inactive tabs accumulate an unread message counter.
- The conversation scrolls on its own only while you are at the end of the
  thread: touching it stops following right away, and if you have scrolled up
  to read, a **New steps** button appears with the phase in progress while the
  view stays where it was. Letting go at the end follows again; a prompt sent,
  the activity bar or **New steps** jump to the end.
- If the event stream drops, the app retries with growing backoff and, on
  reconnecting, resynchronises **every** open chat tab.
- Prompts sent while a turn runs appear at once as pending user rows, with
  **Enviando…** / **Sending…** and **En cola** / **Queued** chips
  (`chat.pendingPrompt`). They reconcile with the server thread without
  duplicates, ignore known older user messages and synthetic reports, and
  disappear once the server echoes them. The thread signature still follows the
  assistant's last non-pending row, so **New steps** keeps working while a
  prompt waits.
- Working, completed and failed subagents appear in the **Subagentes** /
  **Subagents** bar (`chat.subagents`) under the activity bar, each as a chip
  (`chat.subagent.<id>`) with a glyph, name, short id and status. Tapping a chip
  focuses or opens its child `.chat` tab without switching server or replacing
  the parent. A subagent tab shows **Volver al agente principal** / **Back to main agent** (`chat.backToParent`),
  with hint **Vuelve a la pestaña del agente principal** / **Returns to the main agent tab**, to
  focus or open the top-most main-agent tab.
- **API assumptions** and **Known limitations**: the prompt payload is payload text-only
  (`{"text": ...}`) with no delivery/steer/queue field; pending rows are pending memory-only
  with no retry; a fork-descendant no button is shown; `openSubagent` returns silent when the
  client is missing, the session fetch fails and the title is nil/empty; `backToMainAgent` /
  `openSession` return silent when the parent tab is not open and there is no client or the
  fetch fails; parent links are memory-only and `backToMainAgent` adds no parent lookup fetch
  of its own.

### Voice

The prompt can be asked out loud instead of typed: the composer's microphone
dictates it, and what is heard is written in the field, so it can be read and
changed before it is sent.

- **mic** starts dictating and **done** (or the mic again) ends it. What was
  already written stays: the transcript is added to it, with one space between
  the words, and never in place of it.
- While it listens, the notice above the field carries the level and the
  transcript as it arrives, so a silent room is not taken for a closed
  microphone.
- The audio stays on the iPhone when the recognizer can work on the device
  (`supportsOnDeviceRecognition`), which is asked for first; what is said is
  transcribed in the app's language.
- A prompt that is not sent is not left listening: it stops on its own after a
  minute. The first time iOS asks for the microphone and for speech
  recognition, and if they are denied the notice says where to allow them.
- What is said is text: the app still sends it to the server as a message, so
  the agent is asked the same way as with the keyboard.

### Turn notifications

When a turn ends with the app in the background —or closed, until iOS suspends
scheduling—, a notification says so with the chat's name: that the agent has
finished, and tapping it opens that conversation. The chat on screen is not
announced, because its end is already seen there. It covers OpenCode chats,
the CLI harnesses (Claude Code, Codex, Antigravity and OpenCode) and local-model chats;
a local turn only notifies when it completes, never when it fails or is
stopped.

A turn with subagents is announced only when the main agent has finished its
final round after their report: a subagent ending does not send the
notification, even if the main agent is still executing a round (see
[subagents](#chat)). The steps and deltas of a main round that is still going
never count as that wake, and a subagent's own session tab does not notify as a
main chat either. The thread must carry the report and its final answer,
and a reading of the old answer arriving late does not count as the wake.

When a harness is waiting for an answer to a question and its chat is not on
screen, a notice arrives with the chat's name and the question; tapping it
opens that chat's question card. It clears when the question is answered,
skipped, expired or the turn ends.

Harness and local turns run inside the app, so while one is in flight and the
user leaves the app a background task keeps it running as long as iOS allows,
so it can finish and post its notification. A turn the app was not running
when the app was closed has nothing to announce.

- **Settings → Agent permissions** turns these notifications on or off (on by
  default, with its own switch next to the permissions'); turning them on asks
  iOS for permission to show them.

### Permission notifications

When the agent asks for permission, a notification with **Once**, **Always** and
**Reject** lets it be answered with the app in the background or closed, without
opening it: the action sends the decision to the server with a background
request. Opening the notification does not answer anything; it opens the app and
the permission stays in the chat card, next to the ones answered from the app.

- While the app runs (also in the background, until iOS suspends it) the
  notification arrives at once, except for the chat on screen, which shows its
  card instead.
- With the app closed, iOS decides when it wakes it to look at the server
  (`BGAppRefreshTask`, declared in Info.plist with the `fetch` background mode):
  the notification may take a few minutes, not seconds. iOS never delivers
  anything new by itself, and an instant arrival would need a silent push from a
  server of your own (APNs, with its key and a paid Apple Developer account),
  which the app does not have.
- **Settings → Agent permissions** turns these notifications on or off (on by
  default). Turning them on asks iOS for permission to show them; if the user
  has denied it, the section says so and offers the way to the iOS settings,
  instead of a switch that is on with nothing ever arriving.
- The background refresh completes its task exactly once (success or expiry),
  cancels the permission poll between sessions and stops syncing a partial list
  when iOS expires it; switching server also updates the server name shown in
  the notification.

### The turn in the Dynamic Island

While the agent works, the turn also lives outside the app: the Dynamic Island
and the Lock Screen say what it is doing, the action of the moment, how long it
has been and how many files it has touched. Tapping it opens the chat that turn
belongs to.

- It is a **Live Activity**, started by the app when the agent begins working
  while the app is open, because iOS does not let a suspended app start one.
  It is kept in step from then on: a new state at most every 1.5 s, and at once
  when the phase changes. The island counts the time on its own.
- There is **one activity at a time**: ActivityKit mutations run one after
  another, every other card is ended before a new one is requested and leftovers
  from an earlier launch are consolidated, so the island never shows two
  processes for one turn.
- When the turn ends away from its chat, the card says how it went (finished,
  stopped, error) and **stays** in the island and on the Lock Screen until the
  user taps it or opens the app. If the chat is on screen when the turn ends —or
  when the user opens that chat or the app— the finished card is ended at once,
  so an already reviewed process does not appear again.
- With two chats working at once the island follows the turn that started last,
  and it does not jump from one to the other on every step.
- The widget extension (`QuackCodeWidgets`) draws it and the type the app and the
  extension share lives in the `TurnActivityKit` package: `ActivityAttributes`
  has to be one definition both compile against, and a copy in each target
  fails silently in the widget.
- **Settings → Dynamic Island and Lock Screen** says whether iOS has Live
  Activities turned off for the app, and offers the way to the iOS settings.

### Terminal

The terminal is a real PTY on the server, in the folder you choose.

- OpenCode 2.2 broke the classic PTY: `POST /api/pty` answers 500. The app then
  uses the persistent terminal
  (`POST /api/experimental/session/{id}/terminal`, announced in
  `capabilities.persistentPty`), which lives inside a server session called
  **Terminal**; the app creates it the first time and reuses it, and it does not
  appear in **Server sessions**. With earlier servers, which do not have that
  route, the classic PTY is still used.
- The shell is **the account's own**, not the server's `$SHELL`, and the
  account is the one running the server: the effective user (`id -un`; `$USER`
  only when `id` is missing), because a launch agent, a service or a container
  can inherit another `USER`. The PTY is therefore started with a small POSIX
  `sh` (`PtyLaunch`) that reads that account's shell and home from the password
  database (`getent passwd`, then `id -P`, then macOS `dscl`). If the account's
  home differs from the inherited `HOME` and exists, the bootstrap exports
  `HOME` so the shell reads the account's own profiles. It then `exec`s the
  real shell as the machine's terminal does:
  - **zsh and other shells** (fish, ksh, POSIX sh…): `-l -i` in a single
    launch, so `.zshenv` is read once and `.zprofile`, `.zshrc` and `.zlogin`
    keep their order.
  - **bash**: `-l -c 'exec bash -i'` first runs the login shell
    (`.bash_profile` / `.profile`) and then an interactive one (`~/.bashrc`),
    since bash's login shell never reads `~/.bashrc`; both profiles contribute
    to the `PATH`, aliases and functions of the terminal.
  Paths are quoted for folders with spaces, nothing is hardcoded to `/bin/zsh`
  or `/usr/bin/bash` (which does not exist on macOS), the server's trailing
  `-l` is never read as `$0`, and the environment is inherited from the
  server: `env` stays empty and `TERM` is left to the server
  (`xterm-256color`). If an old server rejects `command`/`args`, the app falls
  back to the classic PTY and shows the error in the tab instead of leaving it
  hanging.
- **The server's machine is the terminal's machine.** The PTY lives where
  `opencode serve` runs: if the server runs in Docker (`opencode-container`),
  the terminal is the container's account (`opencode`, `/home/opencode`), not
  the host's. A binary installed on the host, such as `strata`, does not exist
  inside the container, and no app change crosses that boundary. Either run
  `opencode serve` on the endpoint's own account and machine, outside Docker,
  and point the app at it, or install/mount `strata` and its dependencies
  inside the container and add their directory to the `PATH` of the account
  that runs the server there; do not expect the container to read the host
  account's `~/.zshrc`.
- **Terminal por SSH** (in the **+** menu and in the no-tabs screen) opens a
  **direct** SSH terminal from the phone, not through the server's terminal:
  the sheet asks for the device's IP or host name, the port, the user and the
  password. The connection is made in the app with `swift-nio-ssh`: password
  authentication, a PTY shell (`PtyLaunch`/`xterm-256color`) with window-size
  changes as the phone rotates, and the host key accepted when presented
  (`known_hosts` and OpenSSH's strict checking are not used: an unknown
  `ED25519` host key no longer stops the connection). The password is kept in
  the Keychain under `ssh-<profile.id>` and the tab is saved with its profile
  (`usuario@equipo[:puerto]`), so the tab reconnects after the app is opened
  again. If the server cannot be reached when the app opens (Tailscale off, a
  name that does not resolve, a closed port), the app still opens: the tab says
  why it could not connect and offers **Reconnect**, and the connection
  attempt is answered on every path so a pending handshake never stops the app
  at launch. With **Save SSH server** on, the server is also kept in
  `SSHProfileStore` (`opencode.ssh.servers.v1`) next to the OpenCode servers
  and shown in Settings and in the sheet's saved list. Input, output and resize
  are independent of the OpenCode server; when the shell exits or the
  connection drops the tab says why and offers **Reconnect**. No shell command
  or `ssh` binary on the server is involved.
- A terminal created before the shell launch was fixed keeps its old shell
  until it is replaced. The tab's context menu and the bar shown when it ends
  offer **Restart shell**: it terminates the old PTY once the new one exists,
  creates the new one with the current launch, and keeps the tab's folder,
  title and position in the same tab; if the new one cannot be created, the
  tab is left as it was. **Close and terminate** followed by **New terminal**
  does the same by hand.
- If a command still works in the computer's terminal but not here, Settings →
  **Copy terminal diagnostics** copies this command; run it in both terminals
  and compare the output:
  `hostname; whoami; echo "SHELL=$SHELL"; echo "HOME=$HOME"; echo "PATH=$PATH"`
  and `type strata; command -v strata; echo "TERM=$TERM"`.
  An **alias** or **function** is not inherited by a child shell: link or copy
  `strata` to a directory in `PATH` (`~/.local/bin`). If `command -v` prints a
  path, add its directory to the profile of the account's shell: `export
  PATH="$HOME/.local/bin:$PATH"` in `~/.zshenv` or `~/.zshrc` for zsh, or in
  `~/.profile` or `~/.bashrc` for bash. `$TERM` is set by the server to
  `xterm-256color` and is not the cause of `command not found`: the cause is
  the shell, its profiles/`PATH`, or the container boundary.
- The view connects over WebSocket and reuses the scrollback when switching tabs.
- If the connection drops, it retries with growing backoff and the output
  `cursor`, without losing what the process wrote meanwhile.
- When the app is opened again, the terminals still alive on the server are
  rebuilt and the ones that ended show their exit code.
- The keyboard belongs to the app (see [Own keyboard](#own-keyboard)): under the
  terminal there is the key bar with `esc`, `tab`, arrows, Home/End, Page Up/Page
  Down, F1–F12, **paste** and the `⌃`, `⌥`, `⇧` and `⌘` modifiers, in the same
  black style as the chat keys; **⌨ own** opens the app's full QWERTY keyboard
  and, while it is open, the bar steps aside so as not to repeat the keys. The
  **keyboard button in the top bar** (in the Duo's rail) shows or hides the
  **system keyboard**: it appears with the key bar over it, and the same tap
  hides it and leaves just the bar; the app's full keyboard never opens from
  that button. A tap outside the terminal (in the bar, in the header or anywhere
  else) dismisses the system keyboard, and a **double tap inside the terminal**
  dismisses both the system keyboard and the app's own.
- If the connection drops, the tab says so and offers **Reconnect**; it stops
  retrying on its own after several attempts so as not to hide the reason. A
  classic PTY that answers 404 or 410 when its process is gone shows **Exited**
  instead of retrying; the persistent PTY keeps treating 404/400 as exited.
- If the default folder does not exist on the server (for example, saved on
  another computer), the terminal opens in the server's own folder instead of
  failing with a 500 error.
- When the process ends, the tab shows its exit code and offers **Restart
  shell** (same tab, folder and title) and **New terminal** (same folder).

### Browser

A native WKWebView to open any service on the LAN or the VPN.

- Type the address in the top bar; `http://` is added if it is missing.
- Back, forward, reload and the page title live in the tab.
- Only http/https are allowed. HTTP is not limited to the server: web pages can
  load and call HTTP services on any reachable port (App Transport Security
  keeps its web content exception). There is no proxy and no server credentials
  are injected: the address must be reachable from the iPhone.
- When opening **New browser**, the clipboard button pastes the link, and if the
  server is reachable over Tailscale its address appears with **Copy**,
  **Paste** and **Use**.
- The page is kept when switching tab or layout.

### Foldables and screens

- **Outer / closed**: the active tab fills the screen and the compact tab strip
  stays at the bottom; only one tab is shown in either orientation.
- **Inner, portrait**: only the active tab is shown, with the tab strip on top:
  rotating from the wide layout never puts a second tab below it.
- **Open, wide**: tab bar on top and content full screen; with the pane menu you
  can pin a second tab beside it. On the iPhone Duo the right strip is 84 pt wide
  and it shares the time, Wi-Fi, signal, battery and Dynamic Island vertically.
  The app uses **native** bars so the system places them in that strip: a `TabView`
  with **Session**, **Files**, **Server** and **Settings** (with
  `defaultTabBarPlacement(.sidebar)` on iOS 27) and the navigation bar buttons
  (server, server sessions and reconnect) in the same rail, **below** the time,
  Wi-Fi, signal and battery. A custom bar does not move into the rail: the system
  only places native container bars there.

WebSockets and views are kept when folding or unfolding.

### Own keyboard

Terminal tabs have their own keyboard, with the keys iOS does not offer. It is
built in SwiftUI and always in view: it does not rely on `inputView` tricks that
iOS may ignore.

- Under the terminal, a scrollable bar with `⌃`, `⌥`, `⇧` and `⌘`, `esc`,
  `tab`, the arrows, `⌫`, `⏎`, **paste** and `F1`…`F12`. A modifier is tapped
  to arm it (it stays marked) and applies to the next key; then it is released
  on its own. The bar is what stays when the system keyboard is hidden: hiding
  it leaves just the bar, never the full keyboard. Its keys do not dismiss the
  system keyboard above it.
- The **keyboard button in the top bar** shows the system keyboard with the
  bar over it and, tapped again, hides it; it never opens the full keyboard.
- **⌨ own** opens the full keyboard: the function strip, the modifier row, `esc`,
  `tab`, Home, End, Page Up, Page Down, the arrows and the QWERTY with symbols,
  `⌫`, `space`, `⏎` and **paste**. Opening it dismisses the system keyboard so
  two are not stacked, and while it is open the terminal does not take the
  focus, so tapping it does not bring the system keyboard back; **⌨ system**
  closes it and brings up the system keyboard with the bar over it.
- The file viewer's line numbers and highlighting are computed once per load and
  off the main thread, and a huge file is trimmed to the first 4,000 lines so the
  tab does not freeze.

`⌥` and `⌘` are sent as meta (`ESC` + key), because a remote PTY does not
receive Cmd; `⌘K` clears the screen as on macOS. With a hardware keyboard the
shortcuts in the next table still apply.

With a Mac keyboard or an external keyboard:

| Action | Shortcut |
| --- | --- |
| New session | `⌘T` |
| New terminal | `⌘⇧T` |
| New browser | `⌘⇧B` |
| Close tab | `⌘W` |
| Next / previous tab | `⌃⇥` / `⌃⇧⇥` |
| Next / previous tab | `⌘⇧]` / `⌘⇧[` |
| Go to tab n | `⌘1` … `⌘9` |
| Terminal: interrupt | `⌃C` |
| Terminal: clear | `⌃L` or `⌘K` |

In terminal tabs the control shortcuts go to the PTY; in chat and browser
`⌘`+letter still goes to the system.

### Settings

- Saved servers: OpenCode servers (add with QR, share QR, forget) and SSH
  servers (tap to open, long-press to forget); both keep their passwords in the
  Keychain.
- **Servidores Git / Git servers**: saved GitHub/GitLab hosts (tap a row to open the **GitLab / GitHub CLI** console; **Comprobar / Check** checks `/user`; long-press forgets); **Añadir servidor Git** saves the token in the Keychain and **Probar con servidor de ejemplo / Try the demo server** adds a demo host.
- **Arneses CLI / CLI harnesses**: saved Claude Code, Codex, Antigravity and OpenCode connections (name, kind, user@host, directory, version/status and server mode); tap a saved row to open its detail sheet (version, discovered Claude Code, Codex, Antigravity or OpenCode configuration and native sessions — none for Antigravity or OpenCode, **Nueva conversación / New conversation**); **Añadir conexión / Add connection** opens the add/manage sheet with kind picker, password `SecureField` kept in the Keychain, directory/command/model, read-only or workspace-edit posture, **Comprobar / Check** and **Conexión de ejemplo / Demo connection**. **Help topics 14–19** cover GitLab/GitHub, Claude Code, Codex, Antigravity, harness questions and OpenCode as a harness; the harness board lists harness conversations and pending questions.
- URL, user and password of the active server.
- **OpenCode settings**: opens the server's web UI in a browser tab, over HTTPS
  if it is a Tailscale address; if that tab is already open for the same
  origin, it focuses it instead of opening another one.
- **Copy terminal diagnostics**: copies the command that compares the
  terminal's account, shell and `PATH` with the machine's own terminal (see
  [Terminal](#terminal)).
- Default folder for sessions and terminals.
- File tree root: the folder **Files** opens in and the limit up to which you can
  go up with `..`.
- Test connection and server version, next to how much the server publishes
  right now (agents, models and commands) and **Reload**: with an agent that the
  chat does not list, it says whether the server leaves it out or the app does
  not read it.
- **Color style**: OpenCode, QuackCode, Terminal, Nord, Drácula, Gruvbox and
  Paper. Paper is the only light palette and also switches the status bar and
  system controls to their light appearance; every palette redraws the screens
  at once and is remembered across launches.
- **Language**: switches every visible text and error between Spanish and
  English at once, including notices already on screen (the connection banner,
  a chat's failure, a terminal's disconnection, the connection test's result,
  file and browser errors). Network errors use the app's language instead of
  the iPhone's, and a stored failure is rewritten when the language changes;
  the server's own content (session names, agent text) is left as it is.
- Shortcut list.
- A tap outside a text field (or dragging the list) dismisses the keyboard; a tap
  in another field moves the focus.
- **Self-checks**: pure-logic tests (tab serialisation, routing by `sessionID`,
  key table, browser URL, message parser, turn activity reducer, Markdown blocks,
  the chat scroll policy, the SSH profile and its validation, the saved SSH
  servers (upsert by id or by address and user, and removal),
  QR codes, saved servers, the terminal's shell launch, persistent terminal and
  its WebSocket control frames). The SwiftPM suite also runs the real terminal
  bootstrap with `/bin/sh`, a temporary `HOME` and fake `getent`/`id` in `PATH`:
  the password shell wins over `$SHELL`, the account's `HOME` is exported, a
  single zsh launch reads its profiles once in order, bash reads
  `.bash_profile` and `.bashrc`, paths with spaces survive, and `id -P`, `dscl`
  and `$USER` cover a missing `getent`/`id`. It also covers permission status
  when the last request disappears, cookie removal when forgetting a server,
  the HTTP-password warning, the SSE reconnect backoff and the PTY 404/410
  classification, the file's transient-error retry classification, the one-card
Live Activity planner and same-origin matching for the server settings tab.

### Modelos locales / Local models

Settings → Local models stores local model servers: Ollama, LM Studio, llama.cpp
and any OpenAI-compatible server. Add an address such as `0.0.0.0:11434`, or the
OpenAI base URL that Strata and llama-server document (`http://host:8080/v1`: its
own routes, `/props` and `/api/…`, are looked for at the server's root),
optionally an API key and press **Check**: QuackCode detects the runtime (or uses
the chosen kind) and lists its models with context, quantization and size. The
API key lives in the Keychain under `local-<uuid>` and travels only as a Bearer
header; it never enters UserDefaults, URLs or logs, and the spaces and line ends
around a pasted key are dropped. A key the server refuses is told apart from a
server that asks for one. Saved endpoints show their status and catalogue; Ollama
models can be loaded or unloaded, and llama.cpp `/props` supplies its effective
context.

### Chat local / Local chat

`+` → **Chat con modelo local** / **Local model chat** opens a local chat tab
(also available below **Try the demo** on the first screen and from the built-in
demo, which seeds a sample local endpoint and conversation). The composer keeps
Return as a newline and only the arrow sends. Answers stream from
`POST /v1/chat/completions` with `stream: true` and
`stream_options.include_usage: true`; the readout strip shows tok/s, first-token
latency, prompt/output tokens, context usage and elapsed time, and the model
info sheet merges fresh Ollama `/api/show` details over the catalogue. Up to 30
conversations and 100 local run records stay on the device; Activity summarises
turns, tokens and average speed.

API assumptions and known limitations: OpenAI-compatible SSE uses
`choices[0].delta.content`, `reasoning`/`reasoning_content`, `finish_reason`,
`usage`, optional llama.cpp `timings` and `[DONE]`; token counts come only from
server usage/timings (never estimated from characters), and HTTP 404 from the
chat endpoint means the model is missing. Local chat does not support tool
calling, attachments, a system prompt editor, temperature/max-token controls,
model comparison, peak tok/s bar, GPU/memory sensors, cloud-cost estimates,
model download, encrypted storage or Live Activity, nor host scanning. Model
download, host scanning and LM Studio/llama.cpp load/unload are not included.
Completed local turns post the same end-of-turn notification as OpenCode chats
when their chat is not on screen, and a background task keeps an in-flight turn
running while iOS allows it after the user leaves the app.

### Tablero de arneses / Harness board

`+` → **Tablero de arneses** / **Harness board** opens one sheet listing the
active OpenCode server's open chats, every local-model conversation and saved
**harness conversations** (Claude Code, Codex, Antigravity, OpenCode), sorted with what
needs you first: *Needs you* (`Te necesita`), *Working*, *Done*, *Failed* and
*Idle*. Pending questions appear under **Needs you** with the question header;
tapping a row dismisses the sheet and opens or focuses its tab (including the
**harness tab**). Each row shows the harness label, title, subtitle or
pending permission/question, unread count or local rate. The board does not
query other saved OpenCode servers.
When there are no items the empty state offers **Nueva sesión** /
**New session** (only when a server is configured) and **Chat local** /
**Local chat**, which uses the same logic as the `+` menu local entry. The board
is reachable from the `+` menu and from the empty session screen.
Local-model and harness rows can be deleted from the board: the trash button
(or its confirmation) removes one conversation, and **Seleccionar** / **Select**
turns on selection with **Todas** / **All**, **Ninguna** / **None** and
**Borrar (n)** / **Delete (n)** for several at once. Deleting stops an in-flight
turn, closes its tab and removes its stored history from the device; OpenCode
rows stay because those sessions belong to the server.

### Enviar a… / Send to…

In an OpenCode chat or a local chat, long-press a user message or an assistant
answer and choose **Enviar a…** / **Send to…** (other message rows keep only
Copy). The sheet previews the rendered `[handoff]` envelope and includes the
question by default when there is one; choose a target from the active OpenCode
server (existing session or new), another saved OpenCode server (new session
only, without switching servers), or a local chat (existing or new with a
chat-capable model). Delivery is immediate and the sheet shows the result and
the recent handoffs (last five: labels, reason, status and size, never the message body
or API keys). Empty targets offer **Añadir servidor local…** /
**Add local server…**. Handoffs send text only: no attachments, no automatic
retry, no thread merge, no session fetch from other OpenCode servers and no
delivery receipt in the source conversation.

### Retransmitir al terminar / Relay when finished

Each OpenCode or local chat can store relay rules from the **Retransmitir la
respuesta** / **Relay the answer** button in its config row. When a completed
main turn finishes on OpenCode, or a local turn ends as completed, the final
answer is sent to the chosen targets once, with the optional question, through
the same handoff envelope and delivery path as **Enviar a…**. One hop only:
rules do not forward answers received through a handoff, and failed, stopped,
subagent, compaction or timed-out turns are not relayed. OpenCode relay requires
the last message to be an assistant answer with no compaction and no
`chat.lastError`; compaction completion is skipped by the
`last.compaction == nil` guard and the timeout or failed refresh is skipped by
the `chat.lastError == nil` guard. The sheet shows each rule’s last status and
lets you add or remove targets; failed deliveries are recorded on the rule and
no automatic retry is attempted.

API assumptions and Known limitations: relay rules are stored in
`opencode.relays.v1` (UserDefaults JSON), relay delivery reuses the handoff
delivery path and never switches servers, and only one hop is allowed. No
multi-hop chains, task graphs, decision gates, fan-in, scheduled runs, retry
with backoff, subagent-result relay or delivery receipt in the source chat are
implemented. Known limitation for external clients: `chat.turnToken` increments
only on app-initiated sends, compaction or `markTurnStarted`, so an OpenCode
turn driven entirely by another client can reuse a token and the duplicate
guard may suppress a legitimate relay.

### GitLab and GitHub CLI

Settings → **Servidores Git / Git servers** stores GitHub, GitLab and
self-hosted hosts. Each host keeps a normalized base URL (`github.com`,
`gitlab.com`, `https://example.com/gitlab`) and a personal access token in the
Keychain under `git-<uuid>`; hosts are stored in `opencode.git.hosts.v1`
without tokens. **Comprobar / Check** calls `GET /user` (GitHub `login`,
GitLab `username`) before **Añadir / Add** is enabled; plain `http://` shows
the unencrypted-token warning. **Probar con servidor de ejemplo /
Try the demo server** creates `Demo GitHub` or `Demo GitLab` (`isDemo`, no token); the
console uses the in-memory `GitDemoTransport` fixture transport and forgets its
state when the host is removed.

Tokens are personal access tokens sent only in request headers: GitHub needs `repo` (or `public_repo` for public-only repositories); GitLab needs `api` (or `read_api` for read-only access). There is no OAuth.

Open the console with **+ → GitLab / GitHub CLI** or by tapping a host row in
Settings. The sheet shows the selected host (switch hosts from the host menu),
a transcript with copy support, quick actions **Asignados / Assigned** and
**Ayuda / Help**, a single-line input where Return runs the command, an
**Ejecutar / Run** button, and the last five commands from
`opencode.git.history.v1` (at most 50 entries, consecutive duplicates
collapsed). `help` prints the localized help and `clear` empties the
transcript; everything else runs through `GitCLIExecutor` with the host token
only in the request headers and demo hosts using `GitDemoTransport`.

Example commands: `gh auth status`, `gh issue list`, `glab issue list --repo
group/sub/project`, `gh issue view 12 --repo owner/repo`, `gh issue create
--repo owner/repo --title "Bug" --body "Detalles" --label bug --assignee @me`,
`gh pr list --repo owner/repo`, `gh pr create --repo owner/repo --title "T"
--head feat --base main --draft`, `gh pr review 12 --repo owner/repo --approve
--body "LGTM"`, `gh pr merge 12 --repo owner/repo --method squash`,
`glab mr list --repo group/sub/project --state all`.

API assumptions and known limitations: GitLab has no documented
request-changes endpoint, so `--request-changes` returns an explicit
unsupported error and `--method rebase` is GitHub-only; there is no OAuth,
clone, checkout, branch, commit, push, file diff, inline review comment,
GraphQL/search, global PR/MR list, webhook or notification. The phone has no
git working tree, so repo-scoped commands need `--repo`; host-wide issue lists
show issues assigned to the authenticated account and PR/MR lists are
repo-scoped. Demo fixture data is in-memory and resets on relaunch.

### Arneses CLI / CLI harnesses

Settings → **Arneses CLI / CLI harnesses** stores SSH connections for **Claude Code**,
**Codex**, **Antigravity** and **OpenCode**. Their default commands are `claude`, `codex`,
`agy` and `opencode`;
each connection keeps the host, port, username, an absolute directory, command, optional
model and posture (`Solo lectura` / `Read only` or `Permitir cambios` /
`Allow workspace edits`). Connections live in `opencode.harness.connections.v1` with no
password; the SSH password lives only in the Keychain under `harness-<uuid>`.

Open the add/manage sheet from Settings or from **+ → Arneses CLI** (`CLI harnesses`).
Press **Comprobar / Check** before **Añadir / Add**: the app connects over SSH (password
authentication; the host key is accepted automatically) and runs `command -v` plus
`--version` in the directory, framing the output with a random sentinel. The result
shows the executable and version or an inline error; Add stays disabled until the fields
match a successful check. **Conexión de ejemplo / Demo connection** creates a `/demo`
connection without SSH or password; saved connections can be forgotten from the sheet
with confirmation.

SSH is password-only: no key files, no `known_hosts` verification and no SFTP. S4 added
saving and checks only: it had no harness chat, no interactive questions and no adapter
config/session/run features. S5 adds the Claude Code adapter and chat (below); S6 adds
the Codex adapter and chat (below); S7 adds the Antigravity adapter and chat
(below); S8 adds interactive questions (the shared question card and Claude Code questions, below); S9 adds Codex app-server questions (below); S10 adds Antigravity ACP questions (below); S11 adds main-agent completion notifications. There is
no permission-prompt UI or bypass-permission flag.

Server mode: every CLI is driven through the persistent server protocol it offers — Claude Code uses interactive stream-json, Codex uses `codex app-server`, Antigravity uses `agy acp` and OpenCode uses `opencode acp`; OpenCode also keeps its HTTP server (`opencode serve`) for **Servidores de OpenCode / OpenCode servers**, so both modalities coexist. The connection detail shows the server mode of each saved connection, and **Comprobar / Check** reports it after verifying the service.

Prompt exposure: interactive Claude, Codex app-server, Antigravity ACP and OpenCode ACP runs send the prompt over the SSH process `stdin`, not in the process list; one-shot fallback runs pass the quoted prompt as a process argument, visible in the remote `process list`. There are no bypass flags in any harness mode.

Harness live environment: **`sh Docs/scripts/harness-test-env.sh`** (also `install`, `test`, `clean` and `--force`, with optional Swift test arguments after `--`) installs Claude Code, Codex, Antigravity and OpenCode into an isolated directory (`~/.cache/quackcode-harness-env` by default), puts all four binaries on `PATH` for the run and launches `QUACKCODE_LIVE_HARNESSES=1 swift test`. `HarnessLiveTests` checks each installed binary's version, runs the generated check and configuration-discovery scripts and completes each harness's server-mode handshake (Claude Code interactive stream-json, Codex `codex app-server`, Antigravity `agy acp`, OpenCode `opencode acp`) in an isolated `HOME`/`CODEX_HOME` without requiring API credentials. The **Harness live tests** workflow (`.github/workflows/harness-live.yml`) runs that same environment whenever the harness code, tests, script or workflow change.

#### Claude Code (S5)

Toca una conexión guardada / Tap a saved connection in Settings or the harness sheet to
open its detail: check/version, the discovered configuration (instructions, settings,
hooks, MCP and agents; `CLAUDE.md`, `AGENTS.md`, `.claude/settings.json`,
`.claude/settings.local.json`, `.mcp.json`, `.claude/agents`, user `~/.claude/settings.json`
and user agent names; capped at 64 KB per file and 256 KB total; MCP shows names and types
only, never env/headers/secrets; hooks show events and counts, never hook commands or
URLs; it **never** reads the account config file `~/.claude.json`), and the **Sesiones nativas / Native sessions** list (`~/.claude/projects` JSONL files, newest 30 shown and
filtered by `cwd` when present; bounded previews and a 512 KB read).

**Nueva conversación / New conversation** opens a `.harness` tab; a native session seeds
the transcript and stays read-only until the first send, then resumes with `--resume`
(new conversations have no native session). Runs use `claude -p --output-format stream-json --verbose --include-partial-messages` with optional `--model`, `--resume` and
`--permission-mode plan` (read only) or `acceptEdits` (workspace edits), always followed by
`--` end-of-options before the quoted prompt; this `--` end-of-options behaviour is an
assumption because **no live binary** was available to verify it. There are no bypass
flags and `--continue` is never used. Live deltas and tool rows stream into the chat;
**parar / stop** stops the run and keeps the partial answer with a stopped/cancelled
status. The composer follows the chat rule: Return añade una línea nueva y la flecha envía
/ Return adds a new line and the send arrow sends the message. Conversations are saved in
`opencode.harness.conversations.v1`, newest first, max 30, and never contain passwords.
The demo connection serves deterministic fixtures for config, sessions, a canned stream and the scripted S8 question flow. Claude Code interactive questions are available from S8 (`AskUserQuestion` over the interactive session below); tool approvals are not shown: non-question permission requests are denied automatically. Completion notifications arrive only when the main agent fully finishes the turn (`S11`); no relays/handoff, no hooks/MCP writes, no cost display, and the connection list/detail is read-only.

**Questions (S8):** When Claude Code needs clarification, a question card (`harness.question.card`) appears above the composer with the question, its options and descriptions, multi-select, and `Type your own answer` when needed. Choose and press `Next`; on the last question press `Submit`. `Skip` declines the question and the run continues; `Stop` in the header stops the run. The card survives tab switches; if the app closes or relaunches, a pending question is shown as expired and cannot be answered. Secret answers are masked as `••••`; secret answers are never saved. Claude Code questions are available from S8; Codex app-server questions are available from S9 (single-select; Skip sends empty answer arrays; approvals are auto-declined with a notice; `codex exec --json` fallback) and Antigravity ACP form questions are available from S10 (`agy acp` `elicitation/create` forms mapped to the same card; Skip sends `decline`; approvals are auto-rejected with a notice; S7 headless fallback never shows a question card). Tool approvals are not shown (no approval UI): non-question `can_use_tool` requests are auto-denied (denied automatically) with a notice. S11 adds completion notifications only when the main agent fully completes its turn; before S11 there were no completion notifications. Interactive runs use `claude -p --input-format stream-json --output-format stream-json --verbose --include-partial-messages` (never `--permission-prompt-tool`, `--dangerously-skip-permissions`, bypass flags, `--allowedTools` or `--continue`), send the prompt as the initial NDJSON user message, read `control_request` events and answer with `control_response`; this wire envelope is an unofficial assumption (`#24594`) because no live binary was available. If the CLI fails before `system/init`, the run uses the S5 one-shot fallback once with a questions unavailable notice. The `/demo` connection serves a deterministic scripted question flow.

#### Codex (S6)

Toca una conexión guardada / Tap a saved connection in Settings or the harness sheet to
open its detail: check/version, the discovered configuration (`config.toml` and
`AGENTS.md` for the project and `${CODEX_HOME:-$HOME/.codex}`, and
`.agents/skills` / `~/.agents/skills` `SKILL.md` folders; `[mcp_servers.<name>]`
shows names and types only — `stdio` for `command`, `http` for `url` — never
env, headers, bearer tokens or args; capped at 64 KB per file, 256 KB total and
50 skills per scope; it **never** reads `auth.json`), and the **Sesiones nativas /
Native sessions** list (`rollout-*.jsonl` files under `$CODEX_HOME/sessions`,
newest first by `ls -t`, bounded previews and a 512 KB read plus one byte to
prove truncation).

**Nueva conversación / New conversation** opens a `.harness` tab; a native session seeds
the transcript and stays read-only until the first send, then resumes with `thread/resume`
(new conversations have no native session). Runs use the minimal `codex app-server`
JSON-RPC flow over the interactive SSH session: `initialize` with `experimentalApi: true`,
`initialized`, `thread/start` for a new conversation or `thread/resume` for an existing
one, then `turn/start` with the prompt input, `cwd`, optional model,
`approvalPolicy: "never"` and the read-only or workspace-write sandbox policy;
`turn/interrupt` stops an active turn. The `thread.id` becomes the native session id,
and `item/tool/requestUserInput` questions use the shared question card (single-select
only; `isOther` or empty options allow free text; `isSecret` is masked `••••` and never
saved); `serverRequest/resolved` clears a pending batch. Tool approvals and MCP
elicitations are auto-declined with a notice and never shown as questions; unknown
server requests get `-32601` (`-32602` for invalid question params). If app-server fails
before `turn/start` is emitted, the run falls back once to the S6
`codex exec --json --sandbox read-only` or `workspace-write` path with a questions
unavailable notice and no card; after `turn/start` a failure is a normal run failure.
In the one-shot path, optional `-m` comes before `resume` (flags always before `resume`;
the quoted session id is omitted when it starts with `-` or has control characters; a
standalone `--` end-of-options token is never emitted) and the quoted prompt is last.
Prompts whose trimmed text starts with `-` are rejected before anything runs
(option-injection rule); `--trust`, `--skip-git-repo-check`, `danger-full-access`,
`--full-auto`, `--approve-for-me` and `--continue` are never used. Live tool rows and
the answer stream into the chat; **parar / stop** sends `turn/interrupt` when a turn is
active and keeps the partial answer with a stopped/cancelled status.
The composer follows the chat rule: Return añade una línea nueva y la flecha envía /
Return adds a new line and the send arrow sends the message. Conversations are saved in
`opencode.harness.conversations.v1`, newest first, max 30, and never contain passwords.
The demo connection serves deterministic fixtures for config, sessions, a canned
stream, the scripted S9 app-server question flow and an approval auto-decline fallback.
Completion notifications arrive only when the main agent fully finishes the turn (`S11`); no approval UI, hooks/MCP writes or cost display.

`docs` and `local` are demo MCP names, not required servers. The Codex read
command asks for `524289` bytes (`head -c 524289`) so a session larger than
512 KB is marked as truncated instead of looking complete. The S5 Claude read
command still asks for `524288` bytes (`ClaudeHarnessCommandBuilder.readSession`)
and can report `truncated == false` over 512 KB; that S5 residual is recorded in
`Docs/harness-and-git-cli.md`.

#### Antigravity (S7)

Toca una conexión guardada / Tap a saved connection in Settings or the harness sheet to
open its detail: check/version, the discovered configuration (`.agents/hooks.json`,
`~/.gemini/config/hooks.json`, `mcp_config.json`, `~/.gemini/config/mcp_config.json`,
`.agents/skills`, `~/.gemini/config/skills` and `~/.agents/skills`; hooks show
names, events, enabled and handler type/count only, MCP shows names and transport with
**URL host only** and never headers, env, OAuth or command values; capped at 64 KB per
file, 256 KB total and 50 skills per root) and `AGENTS.md` presence as
**instructions file present** (not parsed). **Antigravity has no native sessions**:
no native sessions list, no native session list refresh and no resume.

**Nueva conversación / New conversation** opens a `.harness` tab; from S10 messages
use `agy acp` as the primary ACP path (`initialize`, `session/new` or `session/load`
when the agent advertises `loadSession`, `session/set_mode` and `session/prompt`;
stop sends `session/cancel`), where form `elicitation/create` questions use the shared
question card (single-select, multi-select arrays, free text, booleans, numeric
validation, password secret masked `••••` and never saved). Tool approvals
(`session/request_permission`) are rejected automatically (prefer `reject_once`, then
`reject_always`, else cancelled) with a bilingual notice and never shown as a question;
unknown `fs/*`/`terminal/*` requests get `-32601`; unsupported schemas are declined and
URL-mode elicitation is rejected with `-32602`, both with a notice. The ACP session id
becomes the native session id; one process runs per send and closes when the turn ends
or stop is pressed. If ACP fails before `session/prompt` is emitted, the run falls back
once to the S7 headless path using `agy -p --output-format stream-json`, with
`--mode plan` (read only) or `accept-edits` (workspace edits), optional `--model`,
and the single-quoted prompt right after `-p`. Prompts whose trimmed text starts with
`-` are rejected before anything runs; a standalone `--` token is never emitted and
`-c`, `--continue`, `--conversation`, `--sandbox`, `--project`, `--input-format`,
`--mode auto` and bypass flags are never used. Output is decoded as NDJSON (`init`,
`step_update` and `result` events); if no NDJSON arrives, non-empty plain text is
accepted as a **text fallback** for older CLI versions. In headless mode `agy` cannot
answer `ask_question` (it dismisses it on its own): headless runs never show a question
card. There is **no app-server**, no hooks/MCP/skills writes, no OAuth or Remote Control, and no native session/resume support. Completion notifications arrive only when the main agent fully finishes the turn (`S11`). The demo connection uses `/demo` with no SSH.

#### OpenCode (S14)

Toca una conexión guardada / Tap a saved connection in Settings or the harness sheet to
open its detail: check/version, the server mode (`opencode acp`), the discovered
configuration (`AGENTS.md`, `opencode.json` or `opencode.jsonc` and skills under
`.agents/skills`, `~/.config/opencode/skills` and `~/.agents/skills`; `model` and MCP names
and transports only — no headers, environment, tokens or command values; capped at 64 KB
per file, 256 KB total and 50 skills per root) and **no native sessions** (OpenCode server
sessions stay in **Servidores de OpenCode / OpenCode servers**).

**Nueva conversación / New conversation** opens a `.harness` tab; messages use `opencode acp`
as the ACP server mode (`initialize`, `session/new` or `session/load` when the agent
advertises `loadSession`, `session/set_mode` with `plan` for read-only or `build` for workspace edits, and
`session/prompt`; stop sends `session/cancel`), where form `elicitation/create` questions use the shared question card
and tool approvals (`session/request_permission`) are rejected automatically with a
notice. If ACP fails before `session/prompt` is emitted, the run falls back once to the
headless path using `opencode run --format json`, with optional `--model`; output is
decoded as JSON events (`step_start`, `text`, `tool_use`, `step_finish` and `error`) and
non-empty plain text is accepted as a text fallback for older CLI versions. Prompts whose
trimmed text starts with `-` are rejected before anything runs; a standalone `--` token,
`--continue`, `--dangerously-skip-permissions` and other bypass flags are never used.
Headless runs never show a question card. The demo connection uses `opencode` in `/demo`
without SSH and serves deterministic config, ACP question and headless fixtures.
Completion notifications arrive only when the main agent fully finishes the turn (`S11`);
the OpenCode harness uses its own `opencodeHarness:` turn keys so it never mixes with an
OpenCode server session.

#### Completion notifications (S11)

These completion notifications are local only and use the existing Settings switch
(`opencode.turn.notifications`), sound, authorization and `opencode.turn.end.` identifier
prefix; there is no push, no APNs, no new entitlements and no background modes (no new
notification permission). A single notification is posted **only on full completion by
the main agent**, at most once per turn (`CompletionNotificationGate`), and never for a subagent, an
intermediate task or step/tool completion, a question card, a permission request or
auto-denial, compaction, a failed/error/interrupted/cancelled/stopped turn, a duplicate
final signal or a cold/relaunched turn not observed active. OpenCode notifies on a settled
thread result (`.finished` with a result in the thread, no pending subagents/wake,
permissions or server-side compaction); Claude on a top-level success `result` plus clean
exit 0 (`parent_tool_use_id`/sidechain subagent output, error results and non-zero exits
never notify); Codex on app-server `turn/completed` with status completed or exec
`turn.completed` plus exit 0 and a final agent message (`turn.failed`/error/interrupt
never notify); Antigravity on ACP `session/prompt` `end_turn` or headless `result`
`SUCCESS` plus exit 0 (plain text fallback exit 0 with non-empty output; cancelled,
refusal, error and Stop never notify; headless `ask_question` never creates a blocker).
Question asked, question settled alone, permission resolution, compaction and
intermediate updates never notify. A visible foreground OpenCode, harness or
local chat is suppressed (`harness-<conversationID>` / `local-<conversationID>`
keys); switching tabs, closing a tab or starting a new turn clears the
notification; tapping opens/focuses the OpenCode chat, harness tab or local
chat tab. Local-model chats notify on the same rule: a completed turn notifies
once, and failed or stopped turns never notify. A harness waiting for an answer
gets its own question notice (`opencode.turn.question.` identifier, same
Settings switch, only header and question text) that opens the question card
and clears when the question is settled, expired or the turn ends. Relays still
schedule on OpenCode `.finished` independently of notification permission or visible
suppression. Notification content carries only the chat/conversation title (localized
fallback "Sesión terminada"/"Session finished"), completion or question body and
chat/conversation identifiers — no answer text and no secret text.

API assumptions and known limitations: the check script always prints the sentinel
(`__QC_DONE_<nonce> <exitCode>`) and frames output with a 4 MB payload cap; check/discovery
has a 15 s timeout; password auth uses the same SwiftNIO-SSH path as direct SSH terminals;
the demo transport returns the fixed `demo` version without network. Harness connections
do not use OAuth, push notifications or persistent background execution: an in-flight
harness or local turn only keeps running while iOS lets the app's background task stay
alive, and harness conversations have no relay/handoff rules.

## Architecture

```
QuackCode/
  Models/       Tab, SSH profile, settings, servers, messages and turn activity
  Networking/   HTTP/SSE client, PTY WebSocket, direct SSH connection, Keychain
                and the built-in demo server (DemoServer.swift)
  Store/        AppModel (servers, tabs, events) and workspaces
  Chat/         Model, activity bar, chat tab view and dictation
  Terminal/     Key table, own keyboard, PTY session and SwiftTerm view
  Browser/      WKWebView, address bar and URL validation
  Files/        Server tree, Markdown in blocks and highlighted viewer
  Views/        Adaptive root, tabs, settings, QR pairing and sessions
  Support/      Generic JSON, theme, localization, error text, haptics,
                keyboard, addresses, the chat scroll policy, the dictation's
                text and self-checks
Docs/
  screenshots/  Interface views used in this README
  scripts/      pair-qr.sh: pairing QR in the computer's terminal
Tests/          Unit tests of the pure logic (swift test, no simulator)
Package.swift   SwiftPM package that compiles that logic for the tests
```

API assumptions:

- OpenCode v2 endpoints: `/api/info`, `/api/health`, `/api/location`,
  `/api/session` (create and list), `/api/session/{id}/prompt`,
  `/api/session/{id}/message`, `/api/session/{id}/model`,
  `/api/session/{id}/agent`, `/api/session/{id}/command`, `/api/event`,
  `/api/fs/list`, `/api/fs/read/*`, `/api/pty`, `/api/pty/{id}/connect`,
  `/api/pty/{id}/connect-token`,
  `/api/experimental/session/{id}/terminal`,
  `/api/experimental/persistent-pty/{id}`,
  `/api/experimental/persistent-pty/{id}/connect`,
  `/api/experimental/persistent-pty/{id}/connect-token`, `/api/model`,
  `/api/agent`, `/api/command` and `/api/session/{id}/permission`.
- OpenCode 2.2 terminals are the persistent ones: they are created in a session
  (`POST /api/experimental/session/{id}/terminal`), and their WebSocket sends the
  bytes as binary frames and the notices (`attached`, `exited`) as JSON text. The
  classic PTY (`POST /api/pty`) answers 500 in 2.2 and stays as an alternative
  for earlier servers.
- Permissions are answered with `{"decision": "once" | "always" | "reject"}`. The
  model and the agent are changed with `POST` to their routes (`{"model": {"id",
  "providerID", "variant"}}` and `{"agent": …}`) and slash commands with
  `{"name", "text"}`.
- `GET /api/agent` answers `{"location": {"directory": …}, "data": […]}` with
  **every** agent it registered for that location: the built-ins (`build` and
  `plan`, the subagents `general` and `explore`, the hidden `title`, `summary`
  and `compaction`), the project's `.opencode/agent(s)` files, `opencode.json`,
  the global folder and the plugins. The agent a session with no selection uses
  comes first; `mode` is `primary`, `subagent` or `all`, and only `hidden` keeps
  an agent out of the menus. The server never filters: it lists the subagents,
  which the app shows in a section apart, and it only takes
  `location[directory]`, so the app merges the app's folder with the server's
  own.
- `POST /api/session` takes `agent`, `model` (with its `variant`) and
  `location`: a new session is created already on the last used selection.
  `GET /api/session/{id}` answers its `agent` and `model` when it has one, and
  `parentID` when it is a child session. `GET /api/session?parentID=…` lists a
  session's children and `GET /api/session/active` the sessions whose agent is
  running right now.
- The `/api/event` stream is filtered by `types` and feeds the turn bar:
  `session.execution.*`, `session.step.*`, `session.text.*`,
  `session.reasoning.*`, `session.tool.*`, `session.retry.scheduled`,
  `session.compaction.*`, `permission.*` and `form.*`. Each event is reduced to a
  phase, duplicates are discarded by `ordinal` as are the ones that arrive late,
  and the thread still rules: `/api/session/{id}/message` is what is read and
  what survives a reconnection. The stream is read byte by byte and dispatched
  on the empty line that closes each event: `bytes.lines` drops those empty
  lines, so read with it no event was ever delivered and the app was left with
  the thread polling alone. The name in the SSE `event:` field is used when the
  JSON payload does not carry its `type`. `agent.updated`, `model.updated`,
  `provider.updated`, `config.updated` and `location.reload` read the catalogue
  again, and `session.agent.selected` and `session.model.selected` put the chat's
  menus in line with a selection another client made.
- Servers that no longer publish `/api/info` answer with their web page: the app
  checks `/api/health` and `/api/location` for the version and the default
  folder.
- The location travels as `location[directory]=…`; PTY responses come wrapped in
  `{ location, data }` and session ones in `{ data }`. A location the server
  cannot open returns 500, so when creating a terminal it is retried without a
  location and the `cwd` the server returns is used.
- `/api/fs/list` and `/api/fs/read/*` receive paths relative to the location;
  with the root as the location, the tree shows the server's whole system.
- The PTY WebSocket sends UTF-8 text and a `0x00` + JSON control frame with the
  `cursor`.
- Both terminal endpoints take `command`, `args`, `cwd`, `title` and (the
  persistent one also) `env`. The app sends `/bin/sh -l -c '<PtyLaunch
  bootstrap>'`: the bootstrap finds the effective account (`id -un`), reads its
  shell and home (`getent passwd`, `id -P`, `dscl`), exports the account's home
  when needed, and `exec`s the shell by family (zsh and the rest `-l -i` once;
  bash `-l -c 'exec bash -i'` for both profiles). The returned `command` and
  `args` are the ones asked for and the process seen by the user is the shell
  itself. `env` is empty so the shell inherits the server's environment, and
  the `-l` the server appends after the arguments is never read as `$0`.
- Responses and events are read with a generic JSON so new server fields are
  tolerated.

## Design

The interface follows OpenCode's web visual system: near-black canvas
(`#0A0A0A`), one monospaced typeface, 1 px rules instead of shadows, 2–6 px
corners and one blue accent used sparingly.

- **Type**: the session title at 16 pt, the thread's text at 12–13 pt,
  uppercase labels at 10 pt with tracking and meta lines at 11 pt. Nothing that
  is read is drawn under 10 pt, and the numbers that tick are monospaced digits.
- **Tap targets**: the visible control stays small, as on the site, and its tap
  target grows to 44 pt (`OCTheme.tapTarget`). The tab strip is 44 pt tall, a
  tab's close mark keeps a 28 pt box inside it, and **+** keeps a 30 pt box with
  a 44 pt target.
- **Tab strip**: the active tab is the one with a raised surface and a 1 px
  bright rule on top; each tab shows its state dot, its name and its unread
  count, and the whole tab is one VoiceOver element.
- **Context rule**: a 2 pt rule under the chat's title shows how full the
  context is (`24.3k/200k`). It turns amber from 70 % and red from 90 %, so the
  limit is seen without opening the menu, and it only appears when the server
  publishes the model's limit.
- **Permission card**: a flat panel with a single amber rule on top (not a
  rounded card with a coloured left border) and a lock that beats while it
  waits for an answer, because answering it is the only thing that moves the
  turn.
- **First screen**: with no server saved, it shows what the app does, the
  **Try the demo** button (the built-in demo, with no computer), the pairing
  QR and the `opencode serve` command with a copy button, so the command is
  not typed by hand.

## Performance and stability

The turn arrives through the event stream and the thread is also read again
every 1.5 s: the app draws many times per second, which shows in long
conversations.

- Each message and each step is drawn again **only when it changed**: publishing
  the same value does not rebuild the whole conversation.
- The answer is read as Markdown **off the main thread**, once per change and
  a moment after the last one while the agent writes; the turn bar and the steps
  only show the beginning or the last 12 lines, never the whole block. Finished
  answers stay in a bounded in-memory cache, so going back to a chat tab shows
  them formatted at once instead of flashing the raw text.
- The chat scroll positions are tied to the message and line identities, so
  rotating the phone keeps the text being read in view instead of jumping to
  the end or an empty area. The tab strip only scrolls to the active tab when it
  is actually off screen; tapping a visible tab does not move the strip.
- The thread rules the stream: once the server has closed the turn's message,
  nothing from the stream reopens a step, changes its output or is added behind
  it. A step the stream missed the notice of used to stay «running» for ever,
  with the answer underneath and no way to see it until another prompt. Each
  turn also remembers the thread it started from: a reading that still returns
  the previous turn does not close the new one or throw away its live answer.
- While the agent writes, the thread is followed on **every published change**
  (at most every 50 ms) to the end **without animation**; the previous throttle
  of 0.12 s, the near-bottom threshold of 80 pt and the animated follow moved the
  view in jumps. Touching the thread pauses following right away; letting go at
  the end or **New steps** brings it back. The thread is a non-lazy stack so its
  height is exact, opens at its bottom, and follows every content or container
  size change (rotation, keyboard, the turn bar or a folding step) while
  following; an offset left past the end after the content shrinks is repaired
  instead of leaving an empty viewport. **New steps** appears for content that
  arrived while reading further up.
- The terminal gathers what arrives (a command like `yes` sends thousands of
  frames per second) and hands it over every 16 ms, with a limit: it used to
  leave the app inside the terminal and stop answering. A piece that is not
  UTF-8 is dropped in a bounded loop, not byte by byte.
- The active pane keeps its place and identity when the window moves between
  folded, semi-open and open or when the split companion comes and goes: the
  chat is not torn down and drawn again on returning to the app.
- Connecting does not happen twice at once (the start, the return to the
  foreground and **Reconnect**): one event stream and one poll per server.
  Coming back to the foreground opens a fresh event stream — iOS can suspend
  the task and leave the connection half open without reporting an error — and
  resumes the poll of the sessions that are still working.
- The poll also reads the pending permissions every few readings, so a
  permission card still appears if the event stream is down, and a chat opened
  with its message still open starts being read again.
- A tab opened with no connection no longer stays on **Preparing tab**: it keeps
  its view and loads when the server is back (a file tab is read again on
  reconnect too). A browser tab sends its title when it appears, even if a page
  finished loading from the cache before the view was drawn, so the tab is not
  left generic.
- The event stream resets its retry counter only after a connection has stayed
  open for 30 seconds: a server that closes a `200` stream at once keeps
  growing the wait (2, 4, 8, 10 s) instead of reopening every two seconds.
- Refreshing no longer reads the active chat twice, subagents are synced when a
  chat first loads, on reconnect and from the event stream rather than on every
  tab switch, and the title/selection read is reused for 30 seconds.
- When the last pending permission disappears from the server (answered from
  another client), the chat leaves **Waiting for permission** and the thread
  decides whether the turn is idle or still running; a failed reply keeps the
  notification instead of clearing it.
- Returning from the background is seamless: `ConnectionRecovery` treats
  expected suspension and network failures in the background or within the
  **8 s** window as quiet, retries automatically and reveals the
  **Reconectando…** / **Reconnecting…** status instead of a banner. A reconnect
  banner appears only after **3 attempts** and at least **20 s** of continuous
  failure, or immediately for 401/403 and non-retryable rejections. The
  foreground resumes with a fresh stream, resyncs open chats, permissions and
  catalogues, rebinds the demo **loopback** server and resumes disconnected
  **terminal** and **SSH** tabs. A background grace target of **25 s**
  (`opencode.connection.grace`) keeps the connection alive briefly, while the
  event stream uses `waitsForConnectivity` with shared
  `HTTPCookieStorage.shared` cookies and `BGAppRefresh` probes.

`Tests/QuackCodeCoreTests/StreamTextTests.swift` covers what the turn adds up
(deltas are appended in place with the same rule as the merger) and that what
the bar shows stays bounded.

## Privacy and App Store review

The app collects no data: there is no account, no ads, no in-app purchases, no
analytics and no tracking. The policy is in [`PRIVACY.md`](PRIVACY.md).

The App Review notes are in
[`Docs/appstore/notas-de-revision.md`](Docs/appstore/notas-de-revision.md):
they start with what changed for Guideline 5.6 (the built-in demo is visible
on the first screen and every demo-verifiable feature can be tried with no
computer), list the permissions and their reason, cover the current S1–S8
feature set, and explain that there are no feature flags, remote configuration,
debug menus or review detection. The metadata, limits and privacy policy URL
are listed in [`Docs/appstore/README.md`](Docs/appstore/README.md).

The App Store publication audit is in
[`Docs/appstore/review-audit.md`](Docs/appstore/review-audit.md). It records
the external skill `https://github.com/furkancingoz/app-store-review-skill`
at commit `c388ce818f4b3cac8fa9b1c7965db2e4b56ea571` (v1.1.0), the exact
`preflight.py` command and JSON result, and the triage of every finding
(including the `/api/experimental` OpenCode route false positive and test-only
matches). Linux tests and the scanner cover in-repo source/docs/plists only;
the Xcode build, bundle/entitlement checks, iPad and iPhone Duo screenshots,
App Store Connect fields, export compliance, OCR and manual
VoiceOver/UI audit are listed there as manual, unverified items.

## Checks

In **Settings → Self-checks** the pure-logic tests run: tab and workspace
serialisation, layout modes when rotating, event routing by `sessionID`, the SSE
parser and its blank-line event boundaries, subagent tracking, key table and own
keyboard, browser URL validation, message parser, QR code reading, saved
servers, local endpoint URL normalization, Ollama tags/show parsing, local
runtime detection and the persistent terminal payload.

The unit tests live in `Tests/QuackCodeCoreTests` and run on the Mac with
`swift test` from the repository root. `Package.swift` compiles only the pure
logic (models, parsers, HTTP and WebSocket client, key table, file tree,
Markdown, layout modes, addresses and pairing), so they need neither simulator
nor server. They cover tabs and workspace, the layout modes across outer,
portrait and wide screens, connect links and QR, saved servers, message parser,
the turn activity (from the event to the phase, with duplicates and out-of-order
events), the subagent gate (a subagent ending never finishes the turn, not
even while the main agent executes; the report and the final answer close it),
the mixing of the thread and the stream, the scroll policy (touch
pauses, letting go at the end or **New steps** returns, sending follows), the
SSH profile (IP, user, port and validation), the saved SSH server store
(save, upsert, removal), the built-in demo server (HTTP request parsing,
WebSocket framing and accept key, the sample project and chat, the catalogue,
and the app API over the loopback interface, including a turn with a
permission), the SSE stream parser
(blank-line boundaries, chunk sizes, CRLF/CR, comments, UTF-8 split, event
names and final flush), the subagent tree (child sessions, nested subagents,
forks, status changes and active-session sync), Markdown in blocks, models,
agents and slash commands, the key table and the PTY frames, the persistent
terminal payload, file chunking, browser URLs, Tailscale detection, the
permissions kept for their notifications, the dictation's text (what is heard is
cleaned and joined to the draft, never in place of it), the colour styles (all
seven palettes saved and restored, with Paper as the only light one), the app's
error text (network failures in the app's language and a kept failure
following a change of language) and the app's internal self-checks.

The app is built with Xcode (the **QuackCode** scheme). The tests do not replace
checking the interface: the foldable, the Mac keyboard and the screens are only
checked in a simulator or on a physical foldable iPhone.

`.github/workflows/ci.yml` runs both `swift test` and the generic iOS Simulator
build on the `xcode-27` runner (Xcode 27.1) with `CODE_SIGNING_ALLOWED=NO`.
`AGENTS.md` records the commands and the rule that pure logic stays in
`QuackCodeCore`.

## Known limitations

- The permission notifications can be answered without opening the app; their
  arrival with the app fully closed is up to iOS's background refresh, so it may
  take a few minutes, and an instant arrival would need a silent push from a
  server of your own (APNs).
- No port proxy: the browser URL is typed by hand.
- Direct SSH terminals use password authentication and accept the host key
  when it is presented: they do not verify a saved fingerprint or use a key
  file. Password-only servers (no keyboard-interactive) are supported; an
  OpenSSH server that only offers keyboard-interactive or a key file needs
  `PasswordAuthentication yes` or a terminal on the server.
- Each server keeps its own tabs on the device; the state of chats and terminals
  lives on the server.
- The split pane is saved as a preference, but the foldable's exact posture is
  approximated by the compact width and height; the second pane only appears in
  a wide landscape window.
- The pairing QR is generated by the computer (`Docs/scripts/pair-qr.sh`) or by
  another iPhone with the app; `opencode serve` does not print it by itself.
- The built-in demo is sample data on the device: it is not the OpenCode server
  and does not run the user's code. A real server is still needed for real work.
- The simulator camera does not read QR codes: in the simulator use **Manual**,
  **Paste link** or **From photo**.
- Relay rules are one-hop and fire only on completed main turns; failed,
  stopped, subagent, compaction and timed-out turns are skipped by the
  `last.compaction == nil` and `chat.lastError == nil` guards. Failed refresh
  and compaction/no-answer skips are intentional; no automatic retry,
  background queue or source-chat receipt exists. For external clients,
  `chat.turnToken` increments only on app-initiated turns, so duplicate
  suppression can skip a legitimate relay for a turn driven entirely by another
  client.
- Background resume is **not guaranteed** to be a continuous background
  connection: iOS suspends apps and may reclaim sockets, and `BGAppRefresh` is discretionary
  (earliest **5 min**, often hours or never), so no **APNs** or **silent push**
  server is used. While unreachable the status may show **Reconectando…** /
  **Reconnecting…**; an immediate banner uses **No autorizado. Revisa la contraseña en Ajustes.** /
  **Not authorised. Check the password in Settings.** or a terminal error. No
  **in-flight** local chat completion is auto-resumed or resent, pending queued
  prompts are not retried, and a non-retryable error waits for a manual retry.
- Git CLI: no clone/branch/commit/push, diffs, inline review comments,
  GraphQL/search, global PR/MR lists, OAuth or webhooks; GitLab has no
  request-changes/rebase; demo fixture data lives in memory and resets on
  relaunch; console history stores only command text in UserDefaults (no
  tokens) under `opencode.git.history.v1`.
- Harness connections: password-only SSH (no key files, no known_hosts verification, host key accepted automatically, no SFTP); the demo connection uses /demo; S5 adds Claude Code config inventory, native sessions and one-shot/resume chat; S6 adds Codex config inventory, native sessions and one-shot/resume chat; S7 adds Antigravity config inventory and one-shot headless stream-json chat on the S6/S7 adapter roadmap (no native sessions list or resume; headless ask_question auto-dismissed); S8 adds Claude Code interactive questions; S9 adds Codex app-server questions (single-select; exec fallback; approvals auto-declined); S10 adds Antigravity ACP questions (ACP form elicitation; approvals auto-rejected; headless ask_question limit; no native session list); tool approvals are not shown (no approval UI; non-question can_use_tool requests are denied automatically); pending questions expire on relaunch; secret answers are masked as •••• and never saved; S11 adds completion notifications only for main-agent full completion
(never subagents, intermediate tasks, questions, permissions, compaction, failures, cancels or stops; local chats notify on completed turns and harnesses add question notices; no push/APNs/new entitlements/background modes); S12 adds the harness board with harness conversations and pending questions under Needs you; S14 adds OpenCode as a fourth CLI harness kind (`opencode acp` server mode with `opencode run --format json` fallback, config discovery without secrets, no native sessions) while keeping the OpenCode HTTP server in Servidores de OpenCode; there are no handoff/relay targets for harnesses and no unread badges for harnesses; no hooks/MCP writes or account/auth reads.

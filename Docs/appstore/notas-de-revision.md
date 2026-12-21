# App Review notes · QuackCode 1.0 (1)

English text for **App Store Connect → App Review Information → Notes**. Spanish
translation below for the team's own reference.

## For Guideline 5.6 — what changed

Thank you for reviewing QuackCode. We changed the app so no feature is hidden
from the reviewer:

- **Built-in demo on the first screen.** With no server saved, the first screen
  shows **Try the demo** above the pairing options. It starts a small sample
  OpenCode server on the iPhone (loopback only) and opens the sample chat
  **Prepare the 1.0 release** at once. The chat, terminal, files, code viewer,
  Markdown preview, browser, sessions list, permissions card, Dynamic Island
  and notifications can all be tried with no computer and no account.
- **Every feature is reachable from the app itself.** The first screen lists
  what the app does (chat, terminals, files, browser). The demo is part of the
  same public build, not a review-only build: there are no feature flags, no
  remote configuration, no debug menus and no review detection. What this build
  shows is what every user gets.
- **The App Store screenshots show the same sample chat and file viewer.**
  The built-in demo opens the same sample chat (the message, the EDIT step and
  the answer with its Markdown code block) and the same file viewer, with the
  demo banner on top.
- **Optional real server.** QuackCode can also connect to the user's own
  OpenCode v2 server on their computer (QR, connect link or URL); that server
  is the user's, so the demo is what lets the app be tested out of the box.
  The demo is clearly marked **Local demo · sample data on your iPhone** and
  has an **Exit** button.

## About this app

QuackCode is an iPhone, iPad and iPhone Duo client for **OpenCode v2**, a
developer tool that developers run on their own computer. It lets them chat
with the OpenCode agent (live steps, permissions, Markdown answers), open
real terminals on that computer or over SSH, read the computer's files with a
code viewer and Markdown preview, browse the services on their network, and
follow a turn in the Dynamic Island, the Lock Screen and notifications.

- **Who it is for:** developers who run OpenCode on their own computer and
  want to follow and answer it from their iPhone or iPad.
- **The gap it fills:** OpenCode has no official iPhone client; QuackCode is
  a native SwiftUI client with a terminal, a file viewer and a browser in the
  same app.
- **Own product:** written by us in Swift/SwiftUI. No template, app builder
  or generation service was used. No other app on our account does the same
  job. It was tested in the simulator and on iPhone before submission.
- **No account or login:** there is no sign-up, no sign-in and no account to
  delete. Everything works right after install.
- **No ads, no in-app purchases, no subscriptions, no tracking.** No
  advertising or analytics SDK; no IDFA; no App Tracking Transparency prompt.
- **No public user-generated content:** the chat is the user's own thread with
  their own agent on their own server; there is no public feed, comments or
  other users, so no report/block tools are needed (Guideline 1.2).

### What makes it different

1. A native SwiftUI client for OpenCode v2 on iPhone, iPad and iPhone Duo:
   live agent steps (reasoning, commands, tools), permission cards that can
   be answered from a notification, Markdown answers with copyable code.
2. A real terminal in the same app (server PTYs with its own modifier
   keyboard, and direct SSH terminals), a server file tree with a
   syntax-highlighted code viewer and Markdown preview, an in-app browser,
   and the turn followed in the Dynamic Island and on the Lock Screen.
3. A built-in demo that runs a sample OpenCode server inside the app, so the
   whole client can be tried with no computer and no account.

### Network and App Transport Security

QuackCode talks to the user's own OpenCode v2 server, which is commonly
plain HTTP on the local network or over Tailscale/VPN; `NSAllowsLocalNetworking`
is on and `NSAllowsArbitraryLoadsInWebContent` lets the in-app WKWebView open
the user's local web services. `NSAllowsArbitraryLoads` is not set globally.
Connections use `URLSession` (IPv6 and Happy Eyeballs supported) and the
address is the one the user enters; the demo only listens on IPv4 loopback
inside the device.

## How to test (no server, no account)

1. Launch QuackCode. If iOS asks for notifications on first launch, choose
   **Allow** or **Don't Allow** — the app works either way. On the first
   screen tap **Try the demo**. The sample chat **Prepare the 1.0 release**
   opens with a finished turn: your message, an **EDIT** step and a Markdown
   answer with a Swift code block and its **Copy** button.
2. Type any message in the composer (for example `Hola`) and send it. The demo
   asks permission to run `swift test`: tap **Once**, **Always** or **Reject**.
   The turn bar shows **Waiting for permission**, then **bash $ swift test**
   running, and the final Markdown answer arrives. With the app in the
   background, the end-of-turn notification arrives only when the main agent
   has finished its final round (not when a subagent ends).
3. Tap **+ → New terminal** (or **New terminal** on the empty chat). A demo
   terminal opens in `/Demo`; type `help`, `ls`, `cat README.md` or
   `swift test` and press Return. `exit` closes it.
4. Tap the **Archivos / Files** tab: the demo project is `/Demo`. Open
   `QuackCode/Files/FilePane.swift` for the code viewer with line numbers,
   syntax highlighting and **Copy**; open `README.md` for the Markdown
   preview.
5. Tap **+ → New browser**. The address field is already filled with the
   demo page (`http://127.0.0.1:<port>/`); tap **Open** and then **Try the
   button** on the page. Settings → **Open the server's web UI** opens the
   same page.
6. Tap the list icon in the top bar (**Sessions**): the demo has three
   sessions (**Prepare the 1.0 release**, **Review the README**, **Review in
   parallel**). Open one or long-press to copy its identifier, select several
   or delete it.
7. Open **Server** or **Settings** to see **Local demo** and **Exit the
   demo**. **Exit** leaves the demo and returns to the first screen (or to
   another server, if one is saved).
8. Voice dictation: tap the microphone in the composer; iOS asks for
   microphone and speech recognition access the first time.
9. Optional real server: on a computer run
   `opencode serve --hostname 0.0.0.0 --port 4096`, then add it with
   **Scan server QR**, **Paste link** or **Manual** in Settings. Nothing is
   required for the demo.
10. Direct **SSH** is a separate mode (**+ → SSH terminal…** and **Settings →
    SSH servers**) that connects from the iPhone to any SSH server on the
    network; the demo does not include an SSH server, so the terminal that can
    be tried in the demo is the sample server's PTY (step 3).

The demo runs on the device: its project, chats and terminal are sample data
and no network connection is needed. `opencode://demo` opens it too.

## Permissions and why they are asked

- **Notifications** — local permission requests and end-of-turn notices, so a
  turn can be answered or read without opening the app. iOS asks on first
  launch; **Settings → Agent permissions** has a switch for each kind.
- **Camera** — to scan the pairing QR code of a server; asked when **Scan
  server QR** opens. The builder can also paste a link, pick a photo or type
  the details.
- **Local Network** — to connect to the OpenCode server on the user's local
  network; asked when connecting. Tailscale or a VPN works as well.
- **Microphone and Speech Recognition** — to dictate a message into the
  composer; asked when the microphone button is tapped, and the text is shown
  for review before sending.
- **Background fetch** — background refresh (`BGAppRefreshTask`) to look for
  pending permissions while the app is in the background.

No ATT, no IDFA, no location, no contacts, no photo-library access (the
system photo picker is used). The app keeps working if any permission is
declined. The usage descriptions are localized in Spanish and English
(`en.lproj/InfoPlist.strings` and `es.lproj/InfoPlist.strings`).

## SDKs

- **SwiftTerm** (open source): draws the terminal's screen.
- **SwiftNIO SSH** (open source): direct SSH connections for the SSH
  terminal.
- **No analytics, ads, attribution, crash-reporting or remote-config SDKs.**

## Privacy

The app collects no data: no account, no analytics, no tracking, no ads. The
privacy policy is at
`https://github.com/Salva5297/QuackCode/blob/main/PRIVACY.md`.

## Contact

Salvador González Gerpe — contact details in App Review Information.
Repository: `https://github.com/Salva5297/QuackCode`.

## Draft reply in the Resolution Center (if needed)

> Thank you for reviewing version 1.0 (1) under Guideline 5.6. We fixed the
> issue: the app now includes a built-in demo that is visible on the first
> screen (**Try the demo**) and runs a sample OpenCode server inside the
> iPhone. Every feature —chat with live steps and permissions, real
> terminals, the server files with the code viewer and Markdown preview, the
> browser, the sessions list, the Dynamic Island and notifications— can be
> tried with no computer and no account. There are no hidden features, no
> feature flags, no remote configuration and no review detection; the same
> build is available to every user, and the App Store screenshots show the
> demo data. Please re-review build 1.

---

# Notas en español

## Para la Guía 5.6 — qué ha cambiado

- **Demo integrada en la primera pantalla**: sin servidor guardado, la
  primera pantalla muestra **Probar la demo** por encima del emparejamiento.
  Arranca un servidor OpenCode de ejemplo dentro del iPhone (solo loopback)
  y abre el chat de ejemplo **Preparar la release 1.0**. El chat, la
  terminal, los archivos, el visor de código, la vista previa de Markdown,
  el navegador, la lista de sesiones, la tarjeta de permisos, la isla
  dinámica y las notificaciones se prueban sin ordenador ni cuenta.
- **Todas las funciones son accesibles desde la app**: la primera pantalla
  dice qué hace (chat, terminales, archivos, navegador). La demo está en la
  misma build pública, no es una build de revisión: no hay flags de
  funcionalidades, ni configuración remota, ni menús de depuración, ni
  detección de revisión.
- **Las capturas de App Store son la demo**: se capturaron con estos datos,
  y las mismas pantallas aparecen al pulsar **Probar la demo**.
- **Servidor real opcional**: la app también se conecta al servidor OpenCode
  v2 del ordenador del usuario (QR, enlace de conexión o URL). La demo es
  lo que permite probar la app sin montar nada, y lleva el aviso **Demo
  local · datos de ejemplo en tu iPhone** y el botón **Salir**.

## Cómo probar (sin servidor y sin cuenta)

1. Abre QuackCode y pulsa **Probar la demo** en la primera pantalla.
2. Escribe un mensaje (por ejemplo «Hola») y envíalo: la demo pide permiso
   para ejecutar `swift test`; elige **Una vez**, **Siempre** o **Rechazar**.
3. Pulsa **+ → Nueva terminal**: la terminal de demo responde a `help`,
   `ls`, `cat README.md` y `swift test`.
4. Abre la pestaña **Archivos**: `QuackCode/Files/FilePane.swift` se abre en
   el visor y `README.md` en la vista previa.
5. Pulsa **+ → Nuevo navegador**: el campo ya trae la página de la demo;
   pulsa **Abrir** y luego **Probar el botón**.
6. El icono de lista de la barra superior abre **Sesiones**: hay tres
   sesiones de ejemplo.
7. **Servidor** o **Ajustes** muestran **Demo local** y **Salir de la demo**.
8. El micrófono del compositor dicta un mensaje (pide micrófono y
   reconocimiento de voz la primera vez).
9. El **SSH** directo es un modo aparte (**+ → Terminal SSH…** y **Ajustes →
   Servidores SSH**) que conecta el iPhone con cualquier servidor SSH de la
   red; la demo no incluye un servidor SSH, así que la terminal que se prueba
   en la demo es el PTY del servidor de ejemplo (paso 3).

## Permisos

- **Notificaciones**: avisos de permisos del agente y de fin de turno. iOS
  lo pregunta al abrir la app; **Ajustes → Permisos del agente** tiene un
  interruptor para cada tipo.
- **Cámara**: para leer el QR de emparejamiento; se pide al abrir
  **Escanear QR del servidor**.
- **Red local**: para conectar con el servidor OpenCode de la red local; se
  pide al conectar. También vale Tailscale o una VPN.
- **Micrófono y reconocimiento de voz**: para dictar en el compositor; se
  pide al pulsar el micrófono y el texto se revisa antes de enviarlo.
- **Refresco en segundo plano**: para buscar permisos pendientes con la app
  en segundo plano.

No hay ATT, ni IDFA, ni ubicación, ni contactos, ni acceso a la fototeca (se
usa el selector del sistema). La app sigue funcionando si se rechaza
cualquier permiso.

## Privacy

La app no recopila datos. La política de privacidad está en
`https://github.com/Salva5297/QuackCode/blob/main/PRIVACY.md`.

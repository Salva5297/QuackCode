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
  Markdown preview, browser, sessions list, permissions card, Dynamic Island,
  notifications, local chat, harness board, Send to… and relay can all be tried
  with no computer and no account.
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
  has an **Exit the demo** button.

## About this app

QuackCode is an iPhone, iPad and iPhone Duo client for **OpenCode v2**, a
developer tool that developers run on their own computer. It lets them chat
with the OpenCode agent (live steps, permissions, queued prompts, subagent
tabs, Markdown answers), open real terminals on that computer or over SSH, read
the computer's files with a code viewer and Markdown preview, browse the
services on the network, and follow a turn in the Dynamic Island, the Lock
Screen and notifications. It also stores **local models** (Ollama, LM Studio,
llama.cpp or any OpenAI-compatible server) for **local chat** with tok/s,
tokens, context and activity; it includes a **Harness board**, **Send to…**
handoff, and one-hop **relay** rules. The composer keeps **Return** as a
**newline** and only the send arrow sends.

- **Who it is for:** developers who run OpenCode on their own computer or local
  models on their network and want to follow and answer them from their iPhone
  or iPad.
- **The gap it fills:** OpenCode has no official iPhone client; QuackCode is
  a native SwiftUI client with a terminal, a file viewer, a browser, a harness
  board and local chat in the same app (Guidelines 4.3 and 4.2.6).
- **Own product:** written by us in Swift/SwiftUI. No template, app builder or
  generation service was used. No other app on our account does the same job.
  Device and simulator verification before submission is tracked in the
  publication checklist, not claimed from this repository.
- **No account or login:** there is no sign-up, no sign-in and no account to
  delete. **No demo account is required.** Everything works right after
  install.
- **No ads. No login or account. No in-app purchases, no subscriptions, no
  tracking.** No advertising or analytics SDK; no IDFA; no App Tracking
  Transparency prompt.
- **No public user-generated content:** the chat is the user's own thread with
  their own agent on their own server; there is no public feed, comments or
  other users, so no report/block tools are needed (Guideline 1.2).

### What makes it different

1. A native SwiftUI client for OpenCode v2 on iPhone, iPad and iPhone Duo:
   live agent steps (reasoning, commands, tools), permission cards that can
   be answered from a notification, queued prompts while a turn runs, subagent
   tabs with a Back to main agent button, and Markdown answers with copyable
   code.
2. Local models and local chat with tok/s, context and local activity; a
   Harness board combining OpenCode chats and local conversations; Send to…
   handoff between conversations; one-hop relay rules on completed turns.
3. A real terminal in the same app (server PTYs with its own modifier
   keyboard, and direct SSH terminals), a server file tree with a
   syntax-highlighted code viewer and Markdown preview, an in-app browser,
   and the turn followed in the Dynamic Island and on the Lock Screen.
4. A built-in demo that runs a sample OpenCode server and sample local model
   inside the app, so the whole client can be tried with no computer and no
   account.

### Network and App Transport Security

QuackCode talks to the user's own OpenCode v2 server and local model servers,
which are commonly plain HTTP on the local network or over Tailscale/VPN;
`NSAllowsLocalNetworking` is on and `NSAllowsArbitraryLoadsInWebContent` lets
the in-app **WKWebView** open the user's local web services.
`NSAllowsArbitraryLoads` is not set globally. Two scoped exceptions in
`NSExceptionDomains` cover the Tailscale VPN, which encrypts the connection
with WireGuard and is how the user reaches a machine away from home: the
Tailscale address ranges (`100.64.0.0/10` and `fd7a:115c:a1e0::/48`) and its
MagicDNS names (`ts.net` and its subdomains, such as
`spark-d645.tail1c8043.ts.net`). Connections use `URLSession` (IPv6 and Happy
Eyeballs supported) and the address is the one the user enters; the demo only
listens on IPv4 loopback inside the device.

### Background and foreground

Returning to the app resumes the connection automatically without asking for a
password or pairing again: the event stream restarts, open chats and permissions
are resynchronised, the demo loopback server is rebound, and disconnected
terminal and SSH tabs retry once. This is **not guaranteed** to be a
continuous background connection: iOS may suspend the app or reclaim sockets,
`BGAppRefresh` is discretionary (earliest **5 min**, often hours or never), and
no **APNs** or silent push server is used. An in-flight local chat completion
is not resumed or resent, and queued prompts are not retried.

## SDKs

- **SwiftTerm** (open source): draws the terminal's screen.
- **swift-nio-ssh** / **swift-nio** (open source): direct SSH connections.
- **TurnActivityKit** (local package in this repository): Live Activity
  attributes and formatting.
- **No analytics**, ads, attribution, crash-reporting or remote-config SDKs.

## How to test (demo, no server, no account)

1. Launch QuackCode. If iOS asks for notifications on first launch, choose
   **Allow** or **Don't Allow** — the app works either way. On the first
   screen tap **Try the demo**. The sample chat **Prepare the 1.0 release**
   opens with a finished turn: your message, an **EDIT** step and a Markdown
   answer with a Swift code block and its **Copy** button.
2. Type any message in the composer (for example `Hola`) and send it. In the
   composer, **Return** adds a **newline**; the send arrow sends. The demo asks
   permission to run `swift test`: tap **Once**, **Always** or **Reject**. The
   turn bar shows **Waiting for permission**, then `bash $ swift test` running,
   and the final Markdown answer arrives. With the app in the background, the
   end-of-turn notification arrives only when the main agent has finished its
   final round (not when a subagent ends).
3. Tap **+ → New terminal** (or **New terminal** on the empty chat). A demo
   terminal opens in `/Demo`; type `help`, `ls`, `cat README.md` or `swift test`
   and press Return. `exit` closes it.
4. Tap the **Archivos / Files** tab: the demo project is `/Demo`. Open
   `QuackCode/Files/FilePane.swift` for the code viewer with line numbers,
   syntax highlighting and **Copy**; open `README.md` for the Markdown
   preview.
5. Tap **+ → New browser**. The address field starts empty with a placeholder;
   leave it empty and tap **Open** to use the saved server address
   (`settings.baseURL`), or in the demo tap **Use the demo page** to fill the
   demo page. Then tap **Try the button** on the page. Settings → **Open the
   server's web UI** opens the same page.
6. Tap the list icon in the top bar (**Sessions**): the demo has three
   sessions (**Prepare the 1.0 release**, **Review the README**, **Review in
   parallel**). Open one or long-press to copy its identifier, select several
   or delete it. The sample parallel session includes a subagent step; live
   subagent child sessions need a real OpenCode server.
7. Open **Chat with a local model** from the first screen or the demo's sample
   local model. Send a message: the demo streams an answer and shows **tok/s**,
   context, elapsed time and local **activity**. The saved sample local
   conversation and local endpoint are marked as demo data.
8. Open **Harness board** from the **+** menu: it combines the demo OpenCode
   sessions and the local sample conversation. Use **Send to…** from a message
   or answer to send text to a local chat (existing or new), and create a
   **relay** rule to a local target to see a completed turn relayed one hop.
9. Open **Server** or **Settings** to see **Local demo** and **Exit the
   demo**. **Exit the demo** leaves the demo and returns to the first screen
   (or to another server, if one is saved).
10. Voice dictation: tap the microphone in the composer; iOS asks for
    microphone and speech recognition access the first time.
11. Optional real OpenCode server: on a computer run
    `opencode serve --hostname 0.0.0.0 --port 4096`, then add it with
    **Scan server QR**, **Paste link** or **Manual** in Settings. A real
    OpenCode server is needed for live queued-prompt reconciliation, real
    subagent runs, real PTY/files/browser content, QR/local-network pairing,
    multiple saved OpenCode servers, and real Ollama/LM Studio/llama.cpp
    endpoints. Direct **SSH** is a separate mode (**+ → SSH terminal…** and
    **Settings → SSH servers**) that needs a real SSH server; the demo does not
    include one.

The demo runs on the device: its project, chats, local model and terminal are
sample data and no network connection is needed. `opencode://demo` opens it too.

## Permissions and why they are asked

- **Notifications** — local permission requests and end-of-turn notices, so a
  turn can be answered or read without opening the app. iOS asks on first
  launch; **Settings → Agent permissions** has a switch for each kind.
- **Camera** — to scan the pairing QR code of a server; asked when **Scan
  server QR** opens. The builder can also paste a link, pick a photo or type
  the details.
- **Local Network** — to connect to the OpenCode server on the user's local
  network and to local-model servers; asked when connecting. Tailscale or a VPN
  works as well.
- **Microphone and Speech Recognition** — to dictate a message into the
  composer; asked when the microphone button is tapped, and the text is shown
  for review before sending. Speech is recognised on the iPhone when the
  language allows it.
- **Background fetch** — background refresh (`BGAppRefreshTask`) to look for
  pending permissions while the app is in the background.

No ATT, no IDFA, no location, no contacts, no photo-library access (the system
photo picker is used). The app keeps working if any permission is declined.
The usage descriptions are localized in Spanish and English
(`en.lproj/InfoPlist.strings` and `es.lproj/InfoPlist.strings`).

## Privacy

The app collects no data: no account, no login, no demo account required, no
analytics, no tracking, no ads, no in-app purchases, no subscriptions, and no
public user-generated content. The privacy policy is at
`https://github.com/Salva5297/QuackCode/blob/main/PRIVACY.md`.

## Contact

Salvador González Gerpe — salgonger1997@gmail.com
Repository: `https://github.com/Salva5297/QuackCode`.

## Draft reply in the Resolution Center (if needed)

> Thank you for reviewing version 1.0 (1) under Guideline 5.6. We fixed the
> issue: the app now includes a built-in demo that is visible on the first
> screen (**Try the demo**) and runs a sample OpenCode server inside the
> iPhone. Every feature —chat with live steps and permissions, queued prompts
> and subagent tabs, local models and local chat, the harness board, Send to…
> and relay, real terminals, the server files with the code viewer and
> Markdown preview, the browser, the sessions list, the Dynamic Island and
> notifications— can be tried with no computer and no account (real OpenCode
> servers and local runtimes are optional extras). There are no hidden
> features, no feature flags, no remote configuration and no review detection;
> the same build is available to every user, and the App Store screenshots
> show the demo data. Please re-review build 1.

---

# Notas en español

## Para la Guía 5.6 — qué ha cambiado

- **Demo integrada en la primera pantalla**: sin servidor guardado, la
  primera pantalla muestra **Probar la demo** por encima del emparejamiento.
  Arranca un servidor OpenCode de ejemplo dentro del iPhone (solo loopback)
  y abre el chat de ejemplo **Preparar la release 1.0**. El chat, la terminal,
  los archivos, el visor de código, la vista previa de Markdown, el navegador,
  la lista de sesiones, la tarjeta de permisos, la isla dinámica, las
  notificaciones, el chat local, el tablero de arneses, Enviar a… y la
  retransmisión se prueban sin ordenador ni cuenta.
- **Todas las funciones son accesibles desde la app**: la primera pantalla
  dice qué hace (chat, terminales, archivos, navegador). La demo está en la
  misma build pública, no es una build de revisión: no hay flags de
  funcionalidades, ni configuración remota, ni menús de depuración, ni
  detección de revisión.
- **Las capturas de App Store son la demo**: se capturaron con estos datos,
  y las mismas pantallas aparecen al pulsar **Probar la demo**.
- **Servidor real opcional**: la app también se conecta al servidor OpenCode
  v2 del ordenador del usuario (QR, enlace de conexión o URL). La demo es lo
  que permite probar la app sin montar nada, y lleva el aviso **Demo local ·
  datos de ejemplo en tu iPhone** y el botón **Salir de la demo**.

## Sobre esta app

QuackCode es un cliente para iPhone, iPad y iPhone Duo de **OpenCode v2**, una
herramienta de desarrollo que el usuario ejecuta en su ordenador. Permite
charlar con el agente de OpenCode (pasos en directo, permisos, mensajes en
cola, pestañas de subagentes y respuestas en Markdown), abrir terminales
reales en ese ordenador o por SSH, leer los archivos con visor de código y
vista previa de Markdown, navegar por los servicios de su red y seguir un
turno en la isla dinámica, la pantalla de bloqueo y las notificaciones. También
guarda **modelos locales** (Ollama, LM Studio, llama.cpp o cualquier servidor
compatible con OpenAI) para el **chat local** con tok/s, tokens, contexto y
actividad; incluye **Tablero de arneses**, **Enviar a…** y reglas de
**retransmisión** de un solo salto. En el compositor, **Return** añade una
**línea nueva** y solo la flecha envía.

- **Para quién es:** desarrolladores que ejecutan OpenCode en su ordenador o
  modelos locales en su red y quieren seguirlos y responderlos desde el iPhone
  o el iPad.
- **Qué aporta:** OpenCode no tiene cliente oficial para iPhone; QuackCode es
  un cliente nativo SwiftUI con terminal, visor de archivos, navegador,
  tablero de arneses y chat local en la misma app (Guías 4.3 y 4.2.6).
- **Producto propio:** escrito por nosotros en Swift/SwiftUI. No se usó
  plantilla, generador de apps ni servicio de generación. Ninguna otra app de
  nuestra cuenta hace el mismo trabajo. La verificación en dispositivo y
  simulador antes de enviar está en la lista de publicación, no se afirma
  desde este repositorio.
- **Sin cuenta ni inicio de sesión:** no hay registro, ni inicio de sesión, ni
  cuenta que borrar. **No hace falta cuenta de demo.** Todo funciona al
  instalar.
- **Sin anuncios. Sin inicio de sesión ni cuenta. Sin compras dentro de la
  app, sin suscripciones, sin rastreo.** Sin SDK de publicidad ni analíticas;
  sin IDFA; sin aviso de App Tracking Transparency.
- **Sin contenido público generado por usuarios:** el chat es el hilo propio
  del usuario con su propio agente en su propio servidor; no hay feed público,
  comentarios ni otros usuarios, así que no hacen falta herramientas de
  denuncia/bloqueo (Guía 1.2).

### Qué la diferencia

1. Cliente nativo SwiftUI para OpenCode v2 en iPhone, iPad e iPhone Duo: pasos
   del agente en directo (razonamiento, comandos, herramientas), tarjetas de
   permiso que se responden desde una notificación, mensajes en cola mientras
   el turno sigue, pestañas de subagentes con botón para volver al agente
   principal y respuestas Markdown con código copiable.
2. Modelos locales y chat local con tok/s, contexto y actividad local;
   Tablero de arneses que reúne chats de OpenCode y conversaciones locales;
   Enviar a… entre conversaciones; reglas para retransmitir la respuesta final
   en un solo salto al terminar un turno.
3. Terminal real en la misma app (PTY del servidor con teclado propio de
   modificadores y terminales SSH directas), árbol de archivos del servidor con
   visor de código con resaltado y vista previa de Markdown, navegador
   integrado y turno seguido en la isla dinámica y la pantalla de bloqueo.
4. Demo integrada que ejecuta un servidor OpenCode de ejemplo y un modelo local
   de ejemplo dentro de la app, para probar todo el cliente sin ordenador ni
   cuenta.

### Red y App Transport Security

QuackCode habla con el servidor OpenCode v2 del usuario y con sus servidores de
modelos locales, que suelen ser HTTP sin cifrar en la red local o por
Tailscale/VPN; `NSAllowsLocalNetworking` está activado y
`NSAllowsArbitraryLoadsInWebContent` permite que el **WKWebView** integrado
abra los servicios web locales del usuario. `NSAllowsArbitraryLoads` no está
activado globalmente. Dos excepciones acotadas en `NSExceptionDomains` cubren
la VPN Tailscale, que cifra la conexión con WireGuard y es como el usuario
llega a una máquina fuera de casa: los rangos de direcciones de Tailscale
(`100.64.0.0/10` y `fd7a:115c:a1e0::/48`) y sus nombres MagicDNS (`ts.net` y
sus subdominios, como `spark-d645.tail1c8043.ts.net`). Las conexiones usan
`URLSession` (compatible con IPv6 y Happy Eyeballs) y la dirección es la que
escribe el usuario; la demo solo escucha en loopback IPv4 dentro del
dispositivo.

### Segundo plano y primer plano

Al volver a la app se reanuda la conexión automáticamente sin pedir contraseña
ni emparejar de nuevo: el flujo de eventos se reinicia, los chats y permisos
abiertos se resincronizan, el servidor demo de loopback se vuelve a enlazar y
las terminales y SSH desconectados reintentan una vez. Esto **no garantiza**
una **conexión continua** en segundo plano: iOS puede suspender la app o
recuperar los sockets, `BGAppRefresh` es discrecional (como mínimo **5 min**,
a menudo horas o nunca) y no se usa **APNs** ni servidor de push silencioso. Un
turno de chat local en curso no se reanuda ni se reenvía, y los mensajes en
cola no se reintentan.

## SDKs

- **SwiftTerm** (código abierto): dibuja la pantalla de la terminal.
- **swift-nio-ssh** / **swift-nio** (código abierto): conexiones SSH directas.
- **TurnActivityKit** (paquete local de este repositorio): atributos y formato
  de Live Activity.
- **Sin analíticas**, publicidad, atribución, informes de fallos ni
  configuración remota.

## Cómo probar (demo, sin servidor y sin cuenta)

1. Abre QuackCode y pulsa **Probar la demo** en la primera pantalla. El chat
   de ejemplo **Preparar la release 1.0** se abre con un turno terminado.
2. Escribe un mensaje (por ejemplo «Hola») y envíalo. En el compositor,
   **Return** añade una **línea nueva**; la flecha de enviar envía. La demo pide
   permiso para ejecutar `swift test`; elige **Una vez**, **Siempre** o
   **Rechazar**.
3. Pulsa **+ → Nueva terminal**: la terminal de demo responde a `help`, `ls`,
   `cat README.md` y `swift test`.
4. Abre la pestaña **Archivos**: `QuackCode/Files/FilePane.swift` se abre en
   el visor y `README.md` en la vista previa.
5. Pulsa **+ → Nuevo navegador**: el campo empieza vacío con un marcador de
   posición; déjalo vacío y pulsa **Abrir** para usar la dirección del servidor
   guardada (`settings.baseURL`), o en la demo pulsa **Usar la página de la
   demo** para rellenar la página de la demo. Luego pulsa **Probar el botón**
   en la página. Ajustes → **Abrir la web del servidor** abre la misma página.
6. El icono de lista de la barra superior abre **Sesiones**: hay tres
   sesiones de ejemplo. La sesión **Review in parallel** incluye un paso de
   subagente; las sesiones hijas de subagente en vivo necesitan un servidor
   OpenCode real.
7. Abre **Chat con un modelo local** desde la primera pantalla o el modelo
   local de ejemplo de la demo. Envía un mensaje: la demo transmite la
   respuesta y muestra **tok/s**, contexto, tiempo y **actividad** local.
8. Abre **Tablero de arneses** desde el menú **+**: reúne las sesiones demo de
   OpenCode y la conversación local de ejemplo. Usa **Enviar a…** desde un
   mensaje o una respuesta para enviar texto a un chat local, y crea una regla
   de **retransmisión** para ver un turno completado retransmitido en un solo
   salto.
9. **Servidor** o **Ajustes** muestran **Demo local** y **Salir de la demo**.
   **Salir de la demo** deja la demo y vuelve a la primera pantalla (o a otro
   servidor guardado).
10. El micrófono del compositor dicta un mensaje (pide micrófono y
    reconocimiento de voz la primera vez); el texto se revisa antes de enviar.
11. Un servidor OpenCode real es necesario para la reconciliación de mensajes
    en cola, turnos reales de subagentes, terminal PTY, archivos, navegador,
    emparejamiento por QR o red local, varios servidores OpenCode guardados y
    endpoints reales Ollama/LM Studio/llama.cpp. El **SSH** directo es un modo
    aparte (**+ → Terminal SSH…** y **Ajustes → Servidores SSH**) que necesita
    un servidor SSH real; la demo no incluye uno.

La demo se ejecuta en el dispositivo: su proyecto, chats, modelo local y
terminal son datos de ejemplo y no necesita conexión de red.
`opencode://demo` también la abre.

## Permisos y por qué se piden

- **Notificaciones**: avisos de permisos del agente y de fin de turno. iOS lo
  pregunta al abrir la app; **Ajustes → Permisos del agente** tiene un
  interruptor para cada tipo.
- **Cámara**: para leer el QR de emparejamiento; se pide al abrir **Escanear
  QR del servidor**.
- **Red local**: para conectar con el servidor OpenCode y los servidores de
  modelos locales de la red local; se pide al conectar. También vale Tailscale
  o una VPN.
- **Micrófono y reconocimiento de voz**: para dictar en el compositor; se pide
  al pulsar el micrófono y el texto se revisa antes de enviarlo. El
  reconocimiento de voz se realiza en el iPhone cuando el idioma lo permite.
- **Refresco en segundo plano**: para buscar permisos pendientes con la app en
  segundo plano (`BGAppRefreshTask`).

No hay ATT, ni IDFA, ni ubicación, ni contactos, ni acceso a la fototeca (se
usa el selector del sistema). La app sigue funcionando si se rechaza cualquier
permiso. Las descripciones de uso están localizadas en español e inglés
(`en.lproj/InfoPlist.strings` y `es.lproj/InfoPlist.strings`).

## Privacidad

La app no recopila datos: sin cuenta, sin inicio de sesión, no hace falta
cuenta de demo, sin analíticas, sin rastreo, sin anuncios, sin compras dentro
de la app, sin suscripciones y sin contenido público generado por usuarios. La
política de privacidad está en
`https://github.com/Salva5297/QuackCode/blob/main/PRIVACY.md`.

## Contacto

Salvador González Gerpe — salgonger1997@gmail.com
Repositorio: `https://github.com/Salva5297/QuackCode`.

## Respuesta para el Centro de Resolución (si hace falta)

> Gracias por revisar la versión 1.0 (1) bajo la Guía 5.6. Hemos corregido el
> problema: la app incluye una demo integrada visible en la primera pantalla
> (**Probar la demo**) que ejecuta un servidor OpenCode de ejemplo dentro del
> iPhone. Todas las funciones —chat con pasos y permisos en directo, mensajes
> en cola y pestañas de subagentes, modelos locales y chat local, tablero de
> arneses, Enviar a… y retransmisión, terminales reales, archivos con visor de
> código y vista previa de Markdown, navegador, lista de sesiones, isla
> dinámica y notificaciones— se pueden probar sin ordenador ni cuenta (los
> servidores OpenCode reales y los modelos locales son extras opcionales). No
> hay funciones ocultas, ni flags de funcionalidades, ni configuración remota,
> ni detección de revisión; la misma build está disponible para todos los
> usuarios y las capturas de App Store muestran los datos de la demo. Por
> favor, revisad de nuevo la build 1.

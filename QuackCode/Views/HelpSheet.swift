import SwiftUI

/// What each part of the app is for, in the order someone meets it.
///
/// The app has several things that are not obvious the first time —agent,
/// model, power level, context, turn bar, permissions— and they were only
/// explained in scattered hints. They are all here, reachable from Settings and
/// from an empty chat.
struct HelpSheet: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                OCTheme.canvas.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text(app.t(
                            "Todo lo que hace la app, en el orden en que te lo vas encontrando.",
                            "Everything the app does, in the order you come across it."
                        ))
                        .font(OCTheme.mono(12))
                        .foregroundStyle(OCTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                        ForEach(HelpTopic.all) { topic in
                            topicCard(topic)
                        }

                        Button(app.t("Entendido", "Got it")) { dismiss() }
                            .buttonStyle(OCSecondaryButtonStyle())
                            .padding(.top, 4)
                    }
                    .padding(18)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle(app.t("Cómo funciona", "How it works"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .accessibilityLabel(app.t("Cerrar la ayuda", "Close the help"))
                }
            }
            .toolbarBackground(OCTheme.canvas, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(OCTheme.isDark ? .dark : .light, for: .navigationBar)
        }
        .presentationBackground(OCTheme.canvas)
    }

    private func topicCard(_ topic: HelpTopic) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Image(systemName: topic.symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(OCTheme.accent)
                    .frame(width: 16)

                Text(app.t(topic.titleES, topic.titleEN))
                    .font(OCTheme.mono(12, weight: .semibold))
                    .foregroundStyle(OCTheme.textBright)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text(app.t(topic.textES, topic.textEN))
                .font(OCTheme.mono(11))
                .foregroundStyle(OCTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 23)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: OCTheme.radiusPanel, style: .continuous)
                .fill(OCTheme.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: OCTheme.radiusPanel, style: .continuous)
                .stroke(OCTheme.border, lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
    }
}

/// One subject of the help. The copy lives in both languages and `AppModel.t`
/// picks one, so the sheet follows the app's language like everything else.
struct HelpTopic: Identifiable {
    let id: Int
    let symbol: String
    let titleES: String
    let titleEN: String
    let textES: String
    let textEN: String

    static let all: [HelpTopic] = [
        HelpTopic(
            id: 0,
            symbol: "server.rack",
            titleES: "El servidor",
            titleEN: "The server",
            textES: "OpenCode corre en tu ordenador y la app habla con él por la red local o por Tailscale. Los servidores de OpenCode y los servidores SSH se pueden guardar en el dispositivo, con sus contraseñas en el Llavero. El menú del servidor, arriba, y «Servidores» en el menú «+» muestran dos listas: una de servidores de OpenCode y otra de servidores SSH; «Gestionar servidores» las abre en una pantalla propia para cambiar, abrir, añadir u olvidar. Sin servidor de OpenCode no hay chats, pero las terminales SSH directas siguen funcionando. Un servidor de OpenCode se añade escaneando su QR o pegando el enlace de conexión; uno SSH, con «Guardar servidor SSH» en «Terminal por SSH».",
            textEN: "OpenCode runs on your computer and the app talks to it over the local network or Tailscale. OpenCode servers and SSH servers can be saved on the device, with their passwords in the Keychain. The server menu at the top and “Servers” in the “+” menu show two lists: one of OpenCode servers and one of SSH servers; “Manage servers” opens them in their own screen to switch, open, add or forget. Without an OpenCode server there are no chats, but direct SSH terminals keep working. An OpenCode server is added by scanning its QR or pasting the connect link; an SSH one with “Save SSH server” in “Terminal over SSH”."
        ),
        HelpTopic(
            id: 1,
            symbol: "rectangle.on.rectangle",
            titleES: "Las pestañas",
            titleEN: "The tabs",
            textES: "Cada pestaña es una conversación con el agente, una terminal en el servidor, una terminal SSH directa, una página web o un fichero. Mantienen su estado al cambiar de una a otra, y se cierran con ⌘W o con el aspa. Al girar la pantalla a vertical se muestra solo la pestaña activa; la de al lado vuelve al ensancharse.",
            textEN: "Each tab is a conversation with the agent, a terminal on the server, a direct SSH terminal, a web page or a file. They keep their state when you switch, and close with ⌘W or the cross. Rotating to portrait shows only the active tab; the one beside it comes back when the screen widens."
        ),
        HelpTopic(
            id: 2,
            symbol: "bubble.left.and.text.bubble.right",
            titleES: "La sesión",
            titleEN: "The session",
            textES: "Cada chat es una sesión del servidor: la conversación vive allí, así que es la misma que ves en el ordenador. «Sesiones» en la barra de arriba abre las que ya existen. La respuesta llega del servidor y se enseña con formato Markdown, en cuanto el servidor cierra el turno, aunque el flujo de eventos se adelante o pierda algún aviso. En el compositor, Return añade una línea nueva y la flecha de enviar manda el mensaje. Los mensajes enviados mientras el agente trabaja aparecen en cola hasta que el hilo los confirma. Subagentes: la barra de subagentes los muestra con su estado y, al tocar uno, se abre su sesión; en la pestaña de un subagente, «Volver al agente principal» vuelve a la sesión principal.",
            textEN: "Each chat is a server session: the conversation lives there, so it is the same one you see on the computer. “Sessions” in the bar above opens the ones that already exist. The answer comes from the server and is shown as Markdown, as soon as the server closes the turn, even if the event stream gets ahead or misses a notice. In the composer, Return adds a new line and the send arrow sends the message. Messages sent while the agent works appear as queued until the thread confirms them. Subagents: the subagent bar shows them with their status and tapping one opens its session; in a subagent tab, “Back to main agent” returns to the main session."
        ),
        HelpTopic(
            id: 3,
            symbol: "person.crop.circle",
            titleES: "Agente, modelo y nivel",
            titleEN: "Agent, model and level",
            textES: "La fila de encima del teclado elige quién responde (el agente), con qué modelo piensa y, si ese modelo lo permite, con cuánta potencia (default, low, high, max). El menú de agentes lista todos los que publica el servidor, con los subagentes aparte y «Actualizar agentes» al final. La elección vale para esta sesión, se hace en el servidor y la hereda la sesión nueva que abras.",
            textEN: "The row above the keyboard chooses who answers (the agent), which model it thinks with and, when that model allows it, how much power it uses (default, low, high, max). The agent menu lists every agent the server publishes, with the subagents apart and “Reload agents” at the end. The choice is for this session, is made on the server and the new session you open inherits it."
        ),
        HelpTopic(
            id: 4,
            symbol: "play.circle",
            titleES: "La barra del turno",
            titleEN: "The turn bar",
            textES: "Mientras el agente trabaja, la barra bajo el título dice la fase (razonando, escribiendo, ejecutando un comando), la acción del momento y cuánto lleva; el «parar» de la cabecera lo detiene. Si el servidor calla, lo dice en vez de fingir que sigue. Al acabar llega la respuesta del servidor; si el aviso de fin se adelanta, la barra dice «Terminando» y el chat espera a tenerla.",
            textEN: "While the agent works, the bar under the title says the phase (thinking, writing, running a command), the action of the moment and how long it has been; the header's “stop” stops it. If the server goes quiet it says so instead of pretending it is still going. At the end the server's answer arrives; if the end notice comes first, the bar says “Finishing” and the chat waits until it has it."
        ),
        HelpTopic(
            id: 5,
            symbol: "gauge.with.dots.needle.67percent",
            titleES: "El contexto",
            titleEN: "The context",
            textES: "La línea fina bajo el título es lo llena que está la conversación respecto al tope del modelo. Cuando se acerca al final, «Compactar la conversación» la resume para poder seguir sin perder el hilo.",
            textEN: "The thin line under the title is how full the conversation is against the model's limit. When it gets close to the end, “Compact the conversation” sums it up so you can carry on without losing the thread."
        ),
        HelpTopic(
            id: 6,
            symbol: "lock",
            titleES: "Los permisos",
            titleEN: "The permissions",
            textES: "Antes de ejecutar un comando o tocar ficheros, el agente puede pedir permiso. La tarjeta sobre el compositor lo concede una vez, siempre o lo rechaza. Con las notificaciones activas se responde sin abrir la app.",
            textEN: "Before running a command or touching files, the agent may ask for permission. The card over the composer grants it once, always, or rejects it. With notifications on you can answer without opening the app."
        ),
        HelpTopic(
            id: 7,
            symbol: "circle.dashed",
            titleES: "Fuera de la app",
            titleEN: "Outside the app",
            textES: "Mientras hay un turno en marcha, la isla dinámica y la pantalla de bloqueo dicen qué está haciendo y cuánto lleva: al tocarlas vuelves a su chat. Cuando el turno termina, la tarjeta dice cómo fue y se queda hasta que la pulses o abras la app, y —con la app fuera— llega una notificación que abre esa conversación. Si el agente necesita un permiso, llega una notificación con «Una vez», «Siempre» y «Rechazar».",
            textEN: "While a turn is running, the Dynamic Island and the Lock Screen say what it is doing and for how long: tap to come back to its chat. When the turn ends, the card says how it went and stays until you tap it or open the app, and —with the app away— a notification arrives that opens that conversation. If the agent needs a permission, a notification arrives with “Once”, “Always” and “Reject”."
        ),
        HelpTopic(
            id: 8,
            symbol: "folder",
            titleES: "Archivos y terminal",
            titleEN: "Files and terminal",
            textES: "«Archivos» recorre el árbol del servidor desde la raíz que fijes en Ajustes, y abre cada fichero con colores. «Terminal» es un shell de verdad en el servidor; la barra de teclas añade ⌘, ⌃, ⌥, ⇧, esc y tab. «Terminal por SSH», en el menú «+» y en la pantalla sin pestañas, abre una terminal SSH directa desde el iPhone: se le da la IP o el nombre del equipo, el puerto, el usuario y la contraseña, se conecta sin pasar por la terminal del servidor, acepta la clave del servidor automáticamente y guarda la contraseña en el Llavero. Con «Guardar servidor SSH» el servidor queda en la lista de Ajustes y del propio formulario para abrirlo con un toque; la papelera o una pulsación larga lo olvida. Si un comando solo funciona en el ordenador, «Reiniciar shell» en el menú de la pestaña abre una terminal nueva en la misma carpeta, y Ajustes copia un diagnóstico para comparar el shell, la cuenta y el PATH.",
            textEN: "“Files” walks the server's tree from the root you set in Settings, and opens each file with colours. “Terminal” is a real shell on the server; the key bar adds ⌘, ⌃, ⌥, ⇧, esc and tab. “Terminal over SSH”, in the “+” menu and in the no-tabs screen, opens a direct SSH terminal from the iPhone: it is given the device's IP or host name, the port, the user and the password, connects without going through the server's terminal, accepts the server's key automatically and keeps the password in the Keychain. With “Save SSH server” the server stays in the Settings list and in the sheet's own list to open it with one tap; the trash button or a long press forgets it. If a command only works on the computer, “Restart shell” in the tab's menu opens a new terminal in the same folder, and Settings copies a diagnostic to compare the shell, the account and the PATH."
        ),
        HelpTopic(
            id: 9,
            symbol: "paintpalette",
            titleES: "Idioma y estilo de color",
            titleEN: "Language and colour style",
            textES: "Ajustes cambia toda la app de español a inglés —y al revés— al momento: los textos, los errores que ya estaban en pantalla y los avisos de conexión, las terminales y las sesiones. «Estilo de color» ofrece siete paletas: OpenCode, QuackCode, Terminal, Nord, Drácula, Gruvbox y Papel; Papel es la única clara y también pone claros los controles del sistema. El cambio se ve al instante y se recuerda al volver a abrir la app.",
            textEN: "Settings switches the whole app between Spanish and English —and back— at once: the texts, the errors already on screen and the connection notices, the terminals and the sessions. “Color style” offers seven palettes: OpenCode, QuackCode, Terminal, Nord, Dracula, Gruvbox and Paper; Paper is the only light one and also makes the system controls light. The change is seen at once and is remembered when the app opens again."
        ),
        HelpTopic(
            id: 10,
            symbol: "cpu",
            titleES: "Modelos locales",
            titleEN: "Local models",
            textES: "En Ajustes → Modelos locales puedes guardar servidores locales como Ollama, LM Studio, llama.cpp o cualquier servidor compatible con OpenAI. La clave API vive en el Llavero y la dirección se comprueba antes de añadirla. El chat local transmite la respuesta, enseña tok/s, tokens y contexto, y guarda las conversaciones y la actividad local en el dispositivo. La demo integrada incluye un modelo local de ejemplo para probarlo todo sin ordenador.",
            textEN: "In Settings → Local models you can store local servers such as Ollama, LM Studio, llama.cpp or any OpenAI-compatible server. The API key lives in the Keychain and the address is checked before adding it. Local chat streams the answer, shows tok/s, tokens and context, and keeps conversations and local activity on the device. The built-in demo includes a sample local model so you can try everything with no computer."
        ),
        HelpTopic(
            id: 11,
            symbol: "square.grid.2x2",
            titleES: "Tablero de arneses",
            titleEN: "Harness board",
            textES: "El tablero reúne en una sola lista las conversaciones abiertas del servidor OpenCode activo y todas las conversaciones de modelos locales, con lo que necesita tu atención primero: permisos pendientes, trabajo en marcha, respuestas sin leer, errores y chats en espera. Toca una fila para abrir o enfocar su pestaña; desde el menú «+» o desde la pantalla sin pestañas puedes abrirlo. No consulta los demás servidores guardados.",
            textEN: "The board brings together in one list the active OpenCode server's open chats and every local-model conversation, with what needs your attention first: pending permissions, running work, unread answers, failures and idle chats. Tap a row to open or focus its tab; open it from the “+” menu or the no-tabs screen. It does not query the other saved servers."
        ),
        HelpTopic(
            id: 12,
            symbol: "arrowshape.turn.up.right",
            titleES: "Arneses: enviar y recibir",
            titleEN: "Harnesses: sending and receiving",
            textES: "En «Enviar a…», en el menú de un mensaje o una respuesta, puedes mandar ese texto a otra conversación de OpenCode (del servidor activo o de otro servidor guardado, sin cambiar de servidor) o a un chat local, existente o nuevo. La hoja enseña una vista previa del sobre y permite incluir la pregunta; elige el destino para enviarlo al momento y ver el resultado y los últimos envíos. No se envían adjuntos ni se reintenta solo.",
            textEN: "In “Send to…”, in a message or answer's menu, you can send that text to another OpenCode conversation (on the active server or another saved server, without switching servers) or to an existing or new local chat. The sheet previews the envelope and lets you include the question; choose a target to send it immediately and see the result and recent handoffs. No attachments are sent and no automatic retry is attempted."
        ),
        HelpTopic(
            id: 13,
            symbol: "arrow.triangle.2.circlepath",
            titleES: "Arneses: retransmitir",
            titleEN: "Harnesses: relaying",
            textES: "Con «Retransmitir la respuesta» en un chat de OpenCode o local puedes guardar reglas para que la respuesta final de un turno completado se envíe sola a otro destino, con la pregunta si quieres. Cada regla se activa o pausa y admite un solo salto: lo que llega por un envío no se retransmite solo; los turnos fallidos o detenidos no se envían.",
            textEN: "With “Relay the answer” in an OpenCode or local chat you can save rules so a completed turn’s final answer is sent to another target automatically, with the question if you want. Each rule can be enabled or paused and allows one hop: anything received through a handoff is not relayed again; failed or stopped turns are not sent."
        )
    ]
}

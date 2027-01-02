import SwiftUI

struct HarnessChatPane: View {
    @EnvironmentObject private var app: AppModel
    @ObservedObject var chat: HarnessChatSessionModel
    @FocusState private var composerFocused: Bool
    /// Restores where the conversation was left when the tab returns, else
    /// follows the end. Tied to the rows' identities so rotating keeps the
    /// message being read in view.
    @State private var scrollPosition: ScrollPosition

    init(chat: HarnessChatSessionModel) {
        _chat = ObservedObject(wrappedValue: chat)
        if let pointY = chat.scrollMemory.restorePointY {
            _scrollPosition = State(initialValue: ScrollPosition(idType: String.self, point: CGPoint(x: 0, y: pointY)))
        } else {
            _scrollPosition = State(initialValue: ScrollPosition(idType: String.self, edge: .bottom))
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            transcript
            if chat.hasPendingQuestion {
                ScrollView {
                    HarnessQuestionsPanel(chat: chat)
                        .padding(.horizontal, 12)
                        .padding(.top, 8)
                        .padding(.bottom, 4)
                }
                .frame(maxHeight: 280)
                .accessibilityIdentifier("harness.chat.questionPanel")
            }
            if let failure = chat.failure {
                Text(failure.errorDescription ?? "")
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.amber)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 6)
                    .accessibilityIdentifier("harness.chat.error")
            }
            composer
        }
        .background(OCTheme.canvas)
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text([kindLabel, connectionLabel].joined(separator: " · "))
                    .font(OCTheme.mono(10, weight: .semibold))
                    .textCase(.uppercase)
                    .tracking(0.8)
                    .foregroundStyle(OCTheme.accent)
                    .lineLimit(1)
                Spacer()
                if chat.isRunning {
                    Button {
                        chat.stop()
                    } label: {
                        Text(app.t("parar", "stop"))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(OCGhostButtonStyle())
                    .accessibilityIdentifier("harness.chat.stop")
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(chat.conversation.displayTitle)
                    .font(OCTheme.mono(16, weight: .medium))
                    .foregroundStyle(OCTheme.textBright)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                HStack(spacing: 5) {
                    OCStatusDot(color: statusColor, size: 5)
                        .accessibilityHidden(true)
                    Text(statusText)
                        .font(OCTheme.mono(10, weight: .semibold))
                        .textCase(.uppercase)
                        .tracking(1)
                        .foregroundStyle(OCTheme.textSecondary)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(
                    Capsule(style: .continuous)
                        .fill(statusColor.opacity(0.10))
                )
                .overlay(
                    Capsule(style: .continuous)
                        .stroke(statusColor.opacity(0.28), lineWidth: 1)
                )
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(OCTheme.canvas)
    }

    private var kindLabel: String {
        chat.connection?.kind.displayName ?? app.t("Arnés", "Harness")
    }

    private var connectionLabel: String {
        chat.connection?.displayName ?? app.t("Conexión no disponible", "Connection unavailable")
    }

    private var statusText: String {
        if chat.hasPendingQuestion { return app.t("pregunta pendiente", "question pending") }
        if chat.isRunning { return app.t("generando", "generating") }
        if chat.failure == .cancelled { return app.t("detenido", "stopped") }
        if chat.failure != nil { return app.t("error", "error") }
        return app.t("listo", "ready")
    }

    private var statusColor: Color {
        if chat.hasPendingQuestion { return OCTheme.amber }
        if chat.isRunning { return OCTheme.green }
        if chat.failure == .cancelled { return OCTheme.textMuted }
        if chat.failure != nil { return OCTheme.amber }
        return OCTheme.textMuted
    }

    // MARK: - Transcript

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if chat.conversation.messages.isEmpty && !chat.isRunning {
                        emptyState
                            .id("harness-empty")
                    } else {
                        ForEach(chat.conversation.messages) { message in
                            row(message)
                                .id("harness-\(message.id.uuidString)")
                        }
                    }
                    if chat.isRunning {
                        liveRow
                            .id("harness-live")
                    }
                }
                .scrollTargetLayout()
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
            }
            .accessibilityIdentifier("harness.chat.transcript")
            .scrollPosition($scrollPosition)
            .onScrollGeometryChange(for: ChatScrollMetrics.self) { geometry in
                ChatScrollMetrics(
                    contentHeight: geometry.contentSize.height,
                    containerHeight: geometry.containerSize.height,
                    contentOffsetY: geometry.contentOffset.y,
                    topInset: geometry.contentInsets.top,
                    bottomInset: geometry.contentInsets.bottom,
                    visibleMaxY: geometry.visibleRect.maxY,
                    containerWidth: geometry.containerSize.width
                )
            } action: { _, new in
                guard new.containerHeight > 0, new.contentHeight > 0 else { return }
                chat.scrollMemory.remember(
                    followsEnd: new.isAtBottom,
                    pointY: new.contentOffsetY + new.topInset
                )
            }
            .onChange(of: chat.currentQuestionID) { _, newID in
                guard let newID else { return }
                withAnimation(.easeOut(duration: 0.18)) {
                    proxy.scrollTo(newID, anchor: .bottom)
                }
            }
            .onAppear {
                guard let id = chat.currentQuestionID else { return }
                DispatchQueue.main.async {
                    proxy.scrollTo(id, anchor: .bottom)
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: OCTheme.spaceM) {
            HStack(alignment: .top, spacing: OCTheme.spaceM) {
                OCIconBadge(symbol: "hammer", size: 38)

                VStack(alignment: .leading, spacing: 4) {
                    OCEyebrow(text: app.t("Nueva conversación", "New conversation"))
                    Text(chat.connection?.kind == .codex
                        ? app.t("Escribe abajo lo que quieres hacer. Codex trabaja en tu ordenador y aquí ves la respuesta mientras llega.", "Write below what you want done. Codex works on your computer and here you see the answer as it arrives.")
                        : chat.connection?.kind == .antigravity
                            ? app.t("Escribe abajo lo que quieres hacer. Antigravity trabaja en tu ordenador y aquí ves la respuesta mientras llega.", "Write below what you want done. Antigravity works on your computer and here you see the answer as it arrives.")
                            : chat.connection?.kind == .openCode
                                ? app.t("Escribe abajo lo que quieres hacer. OpenCode trabaja en tu ordenador y aquí ves la respuesta mientras llega.", "Write below what you want done. OpenCode works on your computer and here you see the answer as it arrives.")
                                : app.t("Escribe abajo lo que quieres hacer. Claude Code trabaja en tu ordenador y aquí ves la respuesta mientras llega.", "Write below what you want done. Claude Code works on your computer and here you see the answer as it arrives."))
                        .font(OCTheme.mono(12))
                        .foregroundStyle(OCTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: OCTheme.spaceS) {
                Text(chat.connection?.kind == .codex
                    ? app.t("Ejemplos: revisa un repositorio, explica un fallo o propone un cambio pequeño.", "Examples: review a repository, explain a failure or propose a small change.")
                    : chat.connection?.kind == .antigravity
                        ? app.t("Ejemplos: revisa un proyecto, explica un fallo o propone un cambio pequeño.", "Examples: review a project, explain a failure or propose a small change.")
                        : chat.connection?.kind == .openCode
                            ? app.t("Ejemplos: revisa un proyecto, explica un fallo o propone un cambio pequeño.", "Examples: review a project, explain a failure or propose a small change.")
                            : app.t("Ejemplos: revisa un fichero, explica un fallo o propone un cambio pequeño.", "Examples: review a file, explain a failure or propose a small change."))
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.textMuted)
                    .fixedSize(horizontal: false, vertical: true)

                OCDivider()

                Text(app.t("Return añade una línea nueva; la flecha de enviar manda el mensaje.", "Return adds a new line; the send arrow sends the message."))
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(OCTheme.spaceM)
            .frame(maxWidth: .infinity, alignment: .leading)
            .ocPanel(fill: OCTheme.surface, border: OCTheme.borderSoft, radius: OCTheme.radiusPanel)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func row(_ message: HarnessMessage) -> some View {
        switch message.kind {
        case .questionAnswered(let header, let summary, let isSecret):
            questionAnsweredRow(header: header, summary: summary, isSecret: isSecret)
        case .questionSkipped:
            questionStatusRow(app.t("Omitida", "Skipped"))
        case .questionExpired:
            questionStatusRow(app.t("Caducada", "Expired"))
        default:
            if message.role == .user {
                userRow(message)
            } else {
                switch message.kind {
                case .tool:
                    toolRow(message)
                case .notice(let text):
                    noticeRow(text)
                case .text, .questionAnswered, .questionSkipped, .questionExpired:
                    assistantRow(message)
                }
            }
        }
    }

    private func questionAnsweredRow(header: String?, summary: String, isSecret: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Text(app.t("Respondida", "Answered"))
                    .font(OCTheme.mono(10, weight: .semibold))
                    .textCase(.uppercase)
                    .tracking(1.2)
                    .foregroundStyle(OCTheme.textMuted)
                if isSecret {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(OCTheme.textMuted)
                        .accessibilityHidden(true)
                }
            }
            if let header, !header.isEmpty {
                Text(header)
                    .font(OCTheme.mono(10, weight: .semibold))
                    .foregroundStyle(OCTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(summary)
                .font(OCTheme.mono(11))
                .foregroundStyle(OCTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func questionStatusRow(_ text: String) -> some View {
        Text(text)
            .font(OCTheme.mono(10))
            .foregroundStyle(OCTheme.textMuted)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func userRow(_ message: HarnessMessage) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(app.t("usuario", "user"))
                .font(OCTheme.mono(10, weight: .semibold))
                .textCase(.uppercase)
                .tracking(1.3)
                .foregroundStyle(OCTheme.accent)
            Text(message.text)
                .font(OCTheme.mono(12))
                .foregroundStyle(OCTheme.textPrimary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                .fill(OCTheme.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                .stroke(OCTheme.border, lineWidth: 1)
        )
    }

    private func assistantRow(_ message: HarnessMessage) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if !message.text.isEmpty {
                ChatAnswerBlock(text: message.text, isFinished: true)
            }
            if let usage = message.usage, let summary = usage.summary {
                Text(summary)
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.textMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func toolRow(_ message: HarnessMessage) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "hammer")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(OCTheme.amber)
                .accessibilityHidden(true)
                .frame(width: 16)
            Text(message.text)
                .font(OCTheme.mono(11))
                .foregroundStyle(OCTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                .fill(OCTheme.surfaceRaised)
        )
        .overlay(
            RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                .stroke(OCTheme.borderSoft, lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
    }

    private func noticeRow(_ text: String) -> some View {
        Text(text)
            .font(OCTheme.mono(10))
            .foregroundStyle(OCTheme.textMuted)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var liveRow: some View {
        if !chat.streamingText.isEmpty {
            ChatAnswerBlock(text: chat.streamingText, isFinished: false)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(spacing: 8) {
                ProgressView()
                    .tint(OCTheme.textSecondary)
                Text(app.t("Trabajando…", "Working…"))
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.textMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Composer

    private var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if chat.hasPendingQuestion {
                Text(app.t("Responde la pregunta para continuar", "Answer the question to continue"))
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("harness.chat.pendingHint")
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField(app.t("Escribe un mensaje…", "Type a message…"), text: $chat.draft, axis: .vertical)
                    .lineLimit(1...6)
                    .textFieldStyle(.plain)
                    .font(OCTheme.mono(13))
                    .foregroundStyle(OCTheme.textPrimary)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.return)
                    .disabled(chat.hasPendingQuestion)
                    .accessibilityLabel(app.t("Mensaje", "Message"))
                    .accessibilityIdentifier("harness.chat")
                    .focused($composerFocused)
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                            .fill(OCTheme.surfaceRaised)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                            .stroke(composerFocused ? OCTheme.accent.opacity(0.85) : OCTheme.borderSoft, lineWidth: 1)
                    )
                    .animation(.easeOut(duration: 0.15), value: composerFocused)

                Button {
                    chat.send()
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(canSend ? OCTheme.canvas : OCTheme.textMuted)
                        .frame(width: 36, height: 36)
                        .background(
                            RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                                .fill(canSend ? OCTheme.textBright : OCTheme.surfaceButton)
                        )
                        .frame(width: OCTheme.tapTarget, height: OCTheme.tapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(app.t("Enviar", "Send"))
                .accessibilityIdentifier("harness.chat.send")
                .disabled(!canSend)
            }
        }
        .padding(10)
        .background(OCTheme.canvas)
    }

    private var canSend: Bool {
        ComposerTextEditing.canSend(chat.draft) && !chat.isRunning && chat.connection != nil && !chat.hasPendingQuestion
    }
}

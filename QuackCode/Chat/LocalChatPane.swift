import SwiftUI
import UIKit

/// Local-model chat tab: header, readout, transcript, config row and composer.
struct LocalChatPane: View {
    @EnvironmentObject private var app: AppModel
    @ObservedObject var chat: LocalChatSessionModel

    @State private var armed: Set<TerminalKeyboardModifier> = []
    @StateObject private var voice = VoiceDictation()
    @State private var showModelInfo = false
    @State private var showActivity = false
    @State private var showRelay = false
    @FocusState private var composerFocused: Bool
    /// Restores where the conversation was left when the tab returns, else
    /// follows the end. Tied to the rows' identities so rotating keeps the
    /// message being read in view.
    @State private var scrollPosition: ScrollPosition

    init(chat: LocalChatSessionModel) {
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
            readoutStrip
            transcript
            configRow
            composer
        }
        .background(OCTheme.canvas)
        .sheet(isPresented: $showModelInfo) {
            if let model = chat.model {
                LocalModelInfoSheet(
                    endpoint: chat.endpoint,
                    model: model,
                    conversationID: chat.conversation.id
                )
            }
        }
        .sheet(isPresented: $showActivity) {
            LocalActivitySheet()
        }
        .sheet(item: $app.handoffRequest) { request in
            HandoffSheet(request: request)
        }
        .sheet(isPresented: $showRelay) {
            RelaySheet(source: relaySource)
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                OCEyebrow(text: app.t("LOCAL", "LOCAL"))
                if let endpoint = chat.endpoint {
                    Text(endpoint.kind.displayName)
                        .font(OCTheme.mono(10, weight: .semibold))
                        .textCase(.uppercase)
                        .tracking(0.8)
                        .foregroundStyle(OCTheme.accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: OCTheme.radiusChip, style: .continuous)
                                .fill(OCTheme.accent.opacity(0.12))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: OCTheme.radiusChip, style: .continuous)
                                .stroke(OCTheme.accent.opacity(0.3), lineWidth: 1)
                        )
                }
                Spacer()
                if chat.isGenerating {
                    Button {
                        chat.stop()
                    } label: {
                        Text(app.t("parar", "stop"))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(OCGhostButtonStyle())
                    .accessibilityIdentifier("local.stop")
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(chat.conversation.displayTitle)
                    .font(OCTheme.mono(16, weight: .medium))
                    .foregroundStyle(OCTheme.textBright)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                TimelineView(.periodic(from: .now, by: 0.5)) { context in
                    HStack(spacing: 5) {
                        OCStatusDot(color: statusColor, size: 5)
                            .accessibilityHidden(true)
                        Text(statusText(now: context.date))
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

            if let model = chat.model {
                HStack(spacing: 6) {
                    Text(model.displayName)
                        .font(OCTheme.mono(11))
                        .foregroundStyle(OCTheme.textSecondary)
                        .lineLimit(1)
                    if let summary = LocalFormat.modelSummary(model) {
                        Text(summary)
                            .font(OCTheme.mono(10))
                            .foregroundStyle(OCTheme.textMuted)
                            .lineLimit(1)
                    }
                }
            }

            contextRule
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(OCTheme.canvas)
        .onTapGesture { dismissKeyboard() }
    }

    private var contextUsage: ChatContextUsage? {
        guard let metrics = chat.currentMetrics else { return nil }
        let used: Int?
        if let prompt = metrics.promptTokens, let completion = metrics.completionTokens {
            used = prompt + completion
        } else {
            used = metrics.totalTokens
        }
        guard let used else { return nil }
        return ChatContextUsage(used: used, limit: chat.model?.contextLength)
    }

    @ViewBuilder
    private var contextRule: some View {
        if let usage = contextUsage, usage.limit != nil {
            ProgressView(value: min(1, max(0, usage.fraction ?? 0)))
                .progressViewStyle(.linear)
                .tint(contextTint)
                .frame(height: 2)
                .accessibilityLabel(app.t("Contexto de la conversación", "Conversation context"))
                .accessibilityValue(contextLabel(usage))
        }
    }

    private func contextLabel(_ usage: ChatContextUsage) -> String {
        guard let limit = usage.limit else { return ChatContextUsage.short(usage.used) }
        return "\(ChatContextUsage.short(usage.used))/\(ChatContextUsage.short(limit))"
    }

    private var contextTint: Color {
        guard let percent = contextUsage?.percent else { return OCTheme.textSecondary }
        if percent >= 90 { return OCTheme.red }
        if percent >= 70 { return OCTheme.amber }
        return OCTheme.textSecondary
    }

    private var statusColor: Color {
        if chat.isGenerating { return OCTheme.amber }
        if chat.failure != nil { return OCTheme.red }
        if chat.conversation.messages.last?.finishReason == "cancelled" { return OCTheme.amber }
        return OCTheme.green
    }

    private func statusText(now: Date) -> String {
        if chat.isGenerating {
            let elapsed = chat.currentMetrics.map { max(0, now.timeIntervalSince($0.startedAt)) } ?? 0
            return app.t(
                "generando · \(LocalFormat.seconds(elapsed))",
                "generating · \(LocalFormat.seconds(elapsed))"
            )
        }
        if chat.failure != nil {
            return app.t("error", "error")
        }
        if chat.conversation.messages.last?.finishReason == "cancelled" {
            return app.t("detenida", "stopped")
        }
        if let elapsed = chat.currentMetrics?.elapsedSeconds {
            return app.t(
                "listo · \(LocalFormat.seconds(elapsed))",
                "ready · \(LocalFormat.seconds(elapsed))"
            )
        }
        return app.t("listo", "ready")
    }

    // MARK: - Readout

    private var readoutStrip: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let readout = LocalReadout.make(
                metrics: chat.currentMetrics,
                contextLength: chat.model?.contextLength,
                now: context.date
            )
            HStack(spacing: 4) {
                readoutCell(
                    label: app.t("tok/s", "tok/s"),
                    value: readout.rate,
                    primary: true
                )
                readoutCell(
                    label: app.t("1.er token", "1st token"),
                    value: readout.firstToken
                )
                readoutCell(
                    label: app.t("entrada", "prompt"),
                    value: readout.prompt
                )
                readoutCell(
                    label: app.t("salida", "output"),
                    value: readout.output
                )
                readoutCell(
                    label: app.t("contexto", "context"),
                    value: readout.context
                )
            }
            .padding(.horizontal, 12)
            .frame(height: 46)
            .background(OCTheme.surface)
            .overlay(alignment: .top) { OCDivider() }
            .overlay(alignment: .bottom) { OCDivider() }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(app.t("Rendimiento del turno", "Turn performance"))
            .accessibilityValue(readoutAccessibilityValue(readout))
            .accessibilityIdentifier("local.readout")
        }
    }

    private func readoutCell(label: String, value: String?, primary: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value ?? "—")
                .font(OCTheme.mono(primary ? 14 : 12, weight: primary ? .semibold : .regular))
                .foregroundStyle(value == nil ? OCTheme.textFaint : (primary ? OCTheme.textBright : OCTheme.textPrimary))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(OCTheme.mono(10, weight: .semibold))
                .textCase(.uppercase)
                .tracking(0.8)
                .foregroundStyle(OCTheme.textMuted)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func readoutAccessibilityValue(_ readout: LocalReadout) -> String {
        let dash = "—"
        return [
            readout.rate ?? dash,
            "\(app.t("1.er token", "1st token")) \(readout.firstToken ?? dash)",
            "\(app.t("entrada", "prompt")) \(readout.prompt ?? dash)",
            "\(app.t("salida", "output")) \(readout.output ?? dash)",
            "\(app.t("contexto", "context")) \(readout.context ?? dash)"
        ].joined(separator: ", ")
    }

    // MARK: - Transcript

    private var transcript: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                if chat.conversation.messages.isEmpty, !chat.isGenerating {
                    emptyState
                        .id("local-empty")
                } else {
                    ForEach(chat.conversation.messages) { message in
                        LocalChatMessageRow(message: message, conversationID: chat.conversation.id)
                            .id("local-\(message.id.uuidString)")
                    }
                    if chat.isGenerating {
                        if !chat.streamingText.isEmpty || !chat.streamingReasoning.isEmpty {
                            LocalStreamingAnswerRow(
                                text: chat.streamingText,
                                reasoning: chat.streamingReasoning
                            )
                            .id("local-streaming")
                        } else {
                            ChatWorkingRow()
                                .id("local-working")
                        }
                    }
                }
            }
            .scrollTargetLayout()
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .defaultScrollAnchor(.bottom, for: .alignment)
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
        .dismissKeyboardOnTap()
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: OCTheme.spaceM) {
            HStack(alignment: .top, spacing: OCTheme.spaceM) {
                OCIconBadge(symbol: "cpu", size: 38)

                VStack(alignment: .leading, spacing: 4) {
                    OCEyebrow(text: app.t("CHAT LOCAL", "LOCAL CHAT"))
                    Text(app.t(
                        "Los modelos se ejecutan en tu servidor local; la conversación no sale de tu red.",
                        "Models run on your local server; the conversation stays on your network."
                    ))
                    .font(OCTheme.mono(12))
                    .foregroundStyle(OCTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: OCTheme.spaceS) {
                helpLine(
                    "cpu",
                    app.t(
                        "El menú del modelo agrupa los servidores locales y permite actualizar sus modelos.",
                        "The model menu groups local servers and reloads their models."
                    )
                )
                helpLine(
                    "gauge.with.dots.needle.67percent",
                    app.t(
                        "La tira superior muestra tok/s, primer token, tokens y contexto del último turno.",
                        "The strip above shows tok/s, first token, tokens and context for the last turn."
                    )
                )
            }
            .padding(OCTheme.spaceM)
            .frame(maxWidth: .infinity, alignment: .leading)
            .ocPanel(fill: OCTheme.surface, border: OCTheme.borderSoft, radius: OCTheme.radiusPanel)
        }
        .padding(.vertical, 12)
    }

    private func helpLine(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(OCTheme.accent)
                .frame(width: 14)
            Text(text)
                .font(OCTheme.mono(11))
                .foregroundStyle(OCTheme.textMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Config row

    /// Model menu and the local chat's actions. It scrolls sideways like the
    /// OpenCode chat's row, so on a narrow screen every menu stays whole.
    private var configRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                modelMenu

                Button {
                    showRelay = true
                } label: {
                    Image(systemName: "arrowshape.turn.up.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(relayRuleCount > 0 ? OCTheme.accent : OCTheme.textSecondary)
                        .contentShape(Rectangle())
                }
                .buttonStyle(OCGhostButtonStyle())
                .accessibilityLabel(app.t("Retransmitir la respuesta", "Relay the answer"))
                .accessibilityValue(relayRuleCount > 0 ? app.t("\(relayRuleCount) reglas activas", "\(relayRuleCount) active rules") : "")
                .accessibilityIdentifier("local.relay")

                Button {
                    showModelInfo = true
                } label: {
                    Image(systemName: "info.circle")
                        .font(.system(size: 12, weight: .semibold))
                        .contentShape(Rectangle())
                }
                .buttonStyle(OCGhostButtonStyle())
                .accessibilityLabel(app.t("Información del modelo", "Model info"))
                .accessibilityIdentifier("local.modelInfo")
                .disabled(chat.model == nil)

                Button {
                    showActivity = true
                } label: {
                    Image(systemName: "chart.bar")
                        .font(.system(size: 12, weight: .semibold))
                        .contentShape(Rectangle())
                }
                .buttonStyle(OCGhostButtonStyle())
                .accessibilityLabel(app.t("Actividad local", "Local activity"))
                .accessibilityIdentifier("local.activity")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(OCTheme.canvas)
        .overlay(alignment: .top) { OCDivider() }
    }

    private var relaySource: HandoffSource {
        HandoffSource(
            kind: .localModel,
            label: HarnessBoardBuilder.localLabel(
                endpointName: chat.endpoint?.displayName ?? app.t("Servidor no guardado", "Server not saved"),
                kind: chat.endpoint?.kind ?? .openAICompatible
            ),
            title: chat.conversation.displayTitle,
            serverID: nil,
            sessionID: nil,
            endpointID: chat.conversation.endpointID,
            conversationID: chat.conversation.id,
            hop: 0
        )
    }

    private var relayRuleCount: Int {
        RelayStore.rules(for: relaySource, in: app.relayRules).filter(\.isEnabled).count
    }

    private var modelMenu: some View {
        Menu {
            ForEach(app.localEndpoints) { endpoint in
                let models = app.localProbeOutcome(for: endpoint)?.models ?? []
                Section(endpoint.displayName) {
                    ForEach(models) { model in
                        Button {
                            app.selectLocalModel(
                                conversationID: chat.conversation.id,
                                endpointID: endpoint.id,
                                modelID: model.id
                            )
                        } label: {
                            let selected = chat.conversation.endpointID == endpoint.id
                                && chat.conversation.modelID == model.id
                            HStack(spacing: 6) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(model.displayName)
                                    if let summary = LocalFormat.modelSummary(model) {
                                        Text(summary)
                                            .font(OCTheme.mono(10))
                                            .foregroundStyle(OCTheme.textMuted)
                                    }
                                }
                                if selected {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }
            }
            Divider()
            Button(app.t("Actualizar modelos", "Reload models")) {
                Task {
                    for endpoint in app.localEndpoints {
                        await app.refreshLocalModels(endpointID: endpoint.id)
                    }
                }
            }
            Button(app.t("Información del modelo", "Model info")) {
                showModelInfo = true
            }
            .disabled(chat.model == nil)
        } label: {
            configChip(
                symbol: "cpu",
                text: chat.model?.displayName ?? app.t("Modelo", "Model")
            )
        }
        .disabled(app.localEndpoints.isEmpty)
    }

    private func configChip(symbol: String, text: String) -> some View {
        HStack(spacing: OCTheme.spaceXS) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
            Text(text)
                .font(OCTheme.mono(10, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(OCTheme.textSecondary)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: OCTheme.radiusChip, style: .continuous)
                .fill(OCTheme.surfaceRaised)
        )
        .overlay(
            RoundedRectangle(cornerRadius: OCTheme.radiusChip, style: .continuous)
                .stroke(OCTheme.border.opacity(0.75), lineWidth: 1)
        )
        .fixedSize(horizontal: true, vertical: false)
    }

    // MARK: - Composer

    private var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            voiceNotice
            if chat.needsRecovery {
                recoveryNotice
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
                    .accessibilityLabel(app.t("Mensaje", "Message"))
                    .accessibilityIdentifier("local.composer")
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

                Button(action: toggleVoice) {
                    Image(systemName: voice.isBusy ? "waveform" : "mic")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(voice.isBusy ? OCTheme.canvas : OCTheme.textSecondary)
                        .frame(width: 36, height: 36)
                        .background(
                            RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                                .fill(voice.isBusy ? OCTheme.accent : OCTheme.surfaceButton)
                        )
                        .frame(width: OCTheme.tapTarget, height: OCTheme.tapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    voice.isBusy
                        ? app.t("Terminar el dictado", "Stop dictation")
                        : app.t("Dictar el mensaje", "Dictate the message")
                )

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
                .accessibilityIdentifier("local.send")
                .disabled(!canSend)
            }

            localKeyBar

            if let failure = chat.failure {
                Text(failure.errorDescription ?? "")
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.amber)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("local.error")
            }
        }
        .padding(10)
        .background(OCTheme.canvas)
    }

    private var canSend: Bool {
        ComposerTextEditing.canSend(chat.draft) && !chat.isGenerating
    }

    private var recoveryNotice: some View {
        HStack(spacing: 8) {
            Text(app.t("La respuesta anterior no terminó.", "The previous answer did not finish."))
                .font(OCTheme.mono(10))
                .foregroundStyle(OCTheme.amber)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button {
                chat.retry()
            } label: {
                Text(app.t("Reintentar", "Retry"))
                    .contentShape(Rectangle())
            }
            .buttonStyle(OCSecondaryButtonStyle())
            .accessibilityIdentifier("local.retry")
        }
    }

    private var voiceNotice: some View {
        Group {
            if let failure = voice.failure {
                Text(failure)
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.amber)
                    .fixedSize(horizontal: false, vertical: true)
            } else if voice.isBusy, !voice.transcript.isEmpty {
                Text(voice.transcript)
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.textMuted)
                    .lineLimit(2)
            }
        }
    }

    private var localKeyBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(TerminalKeyboardModifier.allCases, id: \.self) { modifier in
                    Button {
                        if armed.contains(modifier) {
                            armed.remove(modifier)
                        } else {
                            armed.insert(modifier)
                        }
                    } label: {
                        Text(modifier.symbol)
                            .font(OCTheme.mono(13, weight: .medium))
                            .foregroundStyle(armed.contains(modifier) ? OCTheme.canvas : OCTheme.textPrimary)
                            .frame(minWidth: 30, minHeight: 30)
                            .background(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(armed.contains(modifier) ? OCTheme.accent : OCTheme.surfaceButton)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(modifier.label)
                }
                Button("esc") { dismissKeyboard() }
                    .buttonStyle(OCGhostButtonStyle())
                Button("tab") { chat.draft += "  " }
                    .buttonStyle(OCGhostButtonStyle())
                Button("⌫") {
                    if !chat.draft.isEmpty { chat.draft.removeLast() }
                }
                .buttonStyle(OCGhostButtonStyle())
                Button("⏎") {
                    chat.draft = ComposerTextEditing.insertingNewline(into: chat.draft)
                }
                .buttonStyle(OCGhostButtonStyle())
                Button(app.t("pegar", "paste")) {
                    if let text = UIPasteboard.general.string { chat.draft += text }
                }
                .buttonStyle(OCGhostButtonStyle())
            }
            .padding(.vertical, 2)
        }
    }

    private func toggleVoice() {
        if voice.isBusy {
            let spoken = voice.stop()
            if !spoken.isEmpty {
                chat.draft = VoiceText.insert(spoken, into: chat.draft)
                Haptics.success()
            }
        } else {
            voice.start()
        }
    }
}

private struct LocalChatMessageRow: View {
    @EnvironmentObject private var app: AppModel
    let message: LocalMessage
    let conversationID: UUID

    var body: some View {
        if message.role == .user {
            VStack(alignment: .leading, spacing: 4) {
                Text(app.t("usuario", "user"))
                    .font(OCTheme.mono(10, weight: .semibold))
                    .textCase(.uppercase)
                    .tracking(1.3)
                    .foregroundStyle(OCTheme.accent)
                Text(message.text)
                    .font(OCTheme.mono(12))
                    .foregroundStyle(OCTheme.textPrimary)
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
            .contextMenu { messageMenu }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                if let reasoning = message.reasoning, !reasoning.isEmpty {
                    LocalChatReasoningBlock(text: reasoning, initiallyExpanded: false)
                }
                if !message.text.isEmpty {
                    ChatAnswerBlock(text: message.text, isFinished: true)
                }
                if let metrics = message.metrics {
                    LocalChatMetaLine(metrics: metrics)
                }
                if message.finishReason == "length" {
                    Text(app.t(
                        "Respuesta cortada por el límite de tokens.",
                        "Answer cut off at the token limit."
                    ))
                        .font(OCTheme.mono(10))
                        .foregroundStyle(OCTheme.amber)
                }
                if let failure = message.failure {
                    Text(failure.errorDescription ?? "")
                        .font(OCTheme.mono(10))
                        .foregroundStyle(OCTheme.amber)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contextMenu { messageMenu }
        }
    }

    @ViewBuilder
    private var messageMenu: some View {
        Button(app.t("Copiar", "Copy")) {
            UIPasteboard.general.string = message.text
        }
        if message.role == .user || message.role == .assistant {
            Button {
                app.beginHandoff(
                    source: handoffSource,
                    body: message.text,
                    prompt: message.role == .assistant
                        ? HandoffComposer.prompt(before: message.id, in: conversation?.messages ?? [])
                        : nil
                )
            } label: {
                Label(app.t("Enviar a…", "Send to…"), systemImage: "arrowshape.turn.up.right")
            }
        }
    }

    private var conversation: LocalConversation? {
        app.localConversations.first { $0.id == conversationID } ?? app.localChats[conversationID]?.conversation
    }

    private var endpoint: LocalEndpoint? {
        conversation.flatMap { conversation in
            app.localEndpoints.first { $0.id == conversation.endpointID }
        }
    }

    private var handoffSource: HandoffSource {
        HandoffSource(
            kind: .localModel,
            label: HarnessBoardBuilder.localLabel(
                endpointName: endpoint?.displayName ?? app.t("Servidor no guardado", "Server not saved"),
                kind: endpoint?.kind ?? .openAICompatible
            ),
            title: conversation?.displayTitle ?? app.t("Chat local", "Local chat"),
            serverID: nil,
            sessionID: nil,
            endpointID: conversation?.endpointID,
            conversationID: conversationID,
            hop: 0
        )
    }
}

private struct LocalStreamingAnswerRow: View {
    @EnvironmentObject private var app: AppModel
    let text: String
    let reasoning: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !reasoning.isEmpty {
                LocalChatReasoningBlock(text: reasoning, initiallyExpanded: true)
            }
            if !text.isEmpty {
                ChatAnswerBlock(text: text, isFinished: false)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct LocalChatReasoningBlock: View {
    @EnvironmentObject private var app: AppModel
    let text: String
    @State private var expanded: Bool

    init(text: String, initiallyExpanded: Bool) {
        self.text = text
        self._expanded = State(initialValue: initiallyExpanded)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                expanded.toggle()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                    Text(app.t("Razonamiento", "Reasoning"))
                        .font(OCTheme.mono(10, weight: .semibold))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(OCTheme.textMuted)
                .frame(minHeight: OCTheme.tapTarget, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if expanded {
                Text(text)
                    .font(OCTheme.mono(11))
                    .foregroundStyle(OCTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
            }
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                .fill(OCTheme.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                .stroke(OCTheme.borderSoft, lineWidth: 1)
        )
    }
}

private struct LocalChatMetaLine: View {
    let metrics: LocalTurnMetrics

    var body: some View {
        let parts = metaParts
        if !parts.isEmpty {
            Text(parts.joined(separator: " · "))
                .font(OCTheme.mono(10))
                .foregroundStyle(OCTheme.textMuted)
        }
    }

    private var metaParts: [String] {
        var parts: [String] = []
        if let rate = metrics.generationTokensPerSecond, rate > 0 {
            parts.append(LocalFormat.rate(rate))
        }
        if let completion = metrics.completionTokens {
            parts.append(LocalFormat.tokens(completion) + " tok")
        }
        if let first = metrics.firstTokenSeconds {
            parts.append(LocalFormat.seconds(first, decimals: 2))
        }
        return parts
    }
}

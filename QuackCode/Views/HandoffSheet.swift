import SwiftUI

private struct HandoffSheetResult: Equatable {
    var optionID: String
    var targetLabel: String
    var delivered: Bool
    var failure: HandoffFailureCode?
}

private struct HandoffOptionEntry: Identifiable {
    var index: Int
    var option: HandoffTargetOption
    var id: Int { index }
}

private struct HandoffOptionGroup: Identifiable {
    var id: String
    var entries: [HandoffOptionEntry]
    var title: String { id }
}

/// "Send to…" sheet: preview, target directory, immediate result and recent log.
struct HandoffSheet: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    let request: HandoffRequest

    @State private var includePrompt = true
    @State private var options: [HandoffTargetOption] = []
    @State private var isLoading = true
    @State private var sendingOptionID: String?
    @State private var result: HandoffSheetResult?
    @State private var showLocalServers = false

    var body: some View {
        NavigationStack {
            ZStack {
                OCTheme.canvas.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        messageSection
                        targetSection
                        if let result {
                            resultView(result)
                        }
                        if !app.handoffs.isEmpty {
                            recentSection
                        }
                    }
                    .padding(18)
                }
            }
            .navigationTitle(app.t("Enviar a otro arnés", "Send to another harness"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    closeButton
                }
            }
            .toolbarBackground(OCTheme.canvas, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(OCTheme.isDark ? .dark : .light, for: .navigationBar)
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(OCTheme.canvas)
        .accessibilityIdentifier("handoff.sheet")
        .task(id: request.id) {
            await loadOptions()
        }
        .sheet(isPresented: $showLocalServers, onDismiss: {
            Task { await loadOptions() }
        }) {
            LocalServersSheet()
        }
    }

    private var closeButton: some View {
        Button {
            dismiss()
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .semibold))
                .frame(width: OCTheme.tapTarget, height: OCTheme.tapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(OCGhostButtonStyle())
        .accessibilityLabel(app.t("Cerrar", "Close"))
    }

    private var renderedPreview: String {
        let envelope = HandoffFormatter.makeEnvelope(source: request.source, body: request.body, prompt: request.prompt, includePrompt: includePrompt, reason: .manual, now: Date())
        return HandoffFormatter.render(envelope)
    }

    private var messageSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            OCEyebrow(text: app.t("Mensaje", "Message"))
                .accessibilityAddTraits(.isHeader)

            Text(renderedPreview)
                .font(OCTheme.mono(11))
                .foregroundStyle(OCTheme.textSecondary)
                .lineLimit(8)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: OCTheme.radiusPanel, style: .continuous)
                        .fill(OCTheme.surface)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: OCTheme.radiusPanel, style: .continuous)
                        .stroke(OCTheme.borderSoft, lineWidth: 1)
                )

            if request.prompt != nil {
                Toggle(app.t("Incluir la pregunta", "Include the question"), isOn: $includePrompt)
                    .font(OCTheme.mono(12))
                    .tint(OCTheme.accent)
            }
        }
    }

    private var targetSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            OCEyebrow(text: app.t("Destino", "Target"))
                .accessibilityAddTraits(.isHeader)

            if isLoading {
                ProgressView()
                    .tint(OCTheme.textSecondary)
            } else {
                ForEach(optionGroups) { group in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(group.title.uppercased())
                            .font(OCTheme.mono(10, weight: .semibold))
                            .tracking(0.8)
                            .foregroundStyle(OCTheme.textMuted)
                            .accessibilityAddTraits(.isHeader)

                        ForEach(group.entries) { entry in
                            optionRow(entry.option, index: entry.index)
                        }
                    }
                }
            }

            if !isLoading && !options.contains(where: { $0.isEnabled }) {
                emptyTargets
            }
        }
    }

    private var optionGroups: [HandoffOptionGroup] {
        var groups: [HandoffOptionGroup] = []
        for (index, option) in options.enumerated() {
            if let groupIndex = groups.firstIndex(where: { $0.id == option.groupTitle }) {
                groups[groupIndex].entries.append(HandoffOptionEntry(index: index, option: option))
            } else {
                groups.append(HandoffOptionGroup(
                    id: option.groupTitle,
                    entries: [HandoffOptionEntry(index: index, option: option)]
                ))
            }
        }
        return groups
    }

    private func optionRow(_ option: HandoffTargetOption, index: Int) -> some View {
        let isSending = sendingOptionID == option.id
        let delivered = result.map { $0.optionID == option.id && $0.delivered } ?? false
        let failure: HandoffFailureCode? = {
            guard let result, result.optionID == option.id, !result.delivered else { return nil }
            return result.failure
        }()

        return VStack(alignment: .leading, spacing: 4) {
            Button {
                guard option.isEnabled, sendingOptionID == nil else { return }
                Haptics.selection()
                send(option)
            } label: {
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: option.symbolName)
                        .font(.system(size: 12))
                        .foregroundStyle(OCTheme.textSecondary)
                        .frame(width: 16, height: 16)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(option.title)
                            .font(OCTheme.mono(12))
                            .foregroundStyle(OCTheme.textPrimary)
                            .lineLimit(1)
                        if let subtitle = option.subtitle {
                            Text(subtitle)
                                .font(OCTheme.mono(10))
                                .foregroundStyle(OCTheme.textMuted)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 8)

                    if let note = option.disabledNote {
                        Text(note)
                            .font(OCTheme.mono(10))
                            .foregroundStyle(OCTheme.textMuted)
                    }

                    if isSending {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(OCTheme.amber)
                    } else if delivered {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(OCTheme.green)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: max(48, OCTheme.tapTarget), alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!option.isEnabled)
            .opacity(option.isEnabled ? 1 : 0.4)
            .accessibilityIdentifier("handoff.target.\(index)")
            .accessibilityElement(children: .combine)

            if let failure {
                Text(failure.message)
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.amber)
            }
        }
    }

    private func send(_ option: HandoffTargetOption) {
        guard sendingOptionID == nil else { return }
        sendingOptionID = option.id
        let envelope = HandoffFormatter.makeEnvelope(source: request.source, body: request.body, prompt: request.prompt, includePrompt: includePrompt, reason: .manual, now: Date())
        let rendered = HandoffFormatter.render(envelope)
        let targetLabel = option.target.label
        Task { @MainActor in
            let record = await app.deliverHandoff(
                envelope: envelope,
                rendered: rendered,
                to: option.target,
                targetLabel: targetLabel
            )
            sendingOptionID = nil
            result = HandoffSheetResult(
                optionID: option.id,
                targetLabel: targetLabel,
                delivered: record.status == .delivered,
                failure: record.failure
            )
        }
    }

    @ViewBuilder
    private func resultView(_ result: HandoffSheetResult) -> some View {
        if result.delivered {
            Text(app.t("Entregado a \(result.targetLabel).", "Delivered to \(result.targetLabel)."))
                .font(OCTheme.mono(11))
                .foregroundStyle(OCTheme.green)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            let reason = result.failure?.message ?? ""
            Text(app.t("No se pudo entregar: \(reason)", "Could not deliver: \(reason)"))
                .font(OCTheme.mono(11))
                .foregroundStyle(OCTheme.amber)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            OCEyebrow(text: app.t("Últimos envíos", "Recent handoffs"))
                .accessibilityAddTraits(.isHeader)

            let recent = HandoffLog.recent(app.handoffs)
            VStack(spacing: 0) {
                ForEach(Array(recent.enumerated()), id: \.element.id) { index, record in
                    recentRow(record)
                    if index < recent.count - 1 {
                        OCDivider()
                    }
                }
            }
        }
    }

    private func recentRow(_ record: HandoffRecord) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(record.targetLabel)
                    .font(OCTheme.mono(11))
                    .foregroundStyle(OCTheme.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if record.status == .delivered {
                    Text(app.t("entregado", "delivered"))
                        .font(OCTheme.mono(10, weight: .semibold))
                        .foregroundStyle(OCTheme.green)
                } else {
                    Text(app.t("falló", "failed"))
                        .font(OCTheme.mono(10, weight: .semibold))
                        .foregroundStyle(OCTheme.red)
                }
            }
            if let failure = record.failure {
                Text(failure.message)
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.amber)
            }
            Text("\(record.sourceLabel) · \(record.createdAt.formatted(date: .omitted, time: .shortened))")
                .font(OCTheme.mono(10))
                .foregroundStyle(OCTheme.textMuted)
        }
        .padding(10)
    }

    private var emptyTargets: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(app.t("No hay otro arnés al que enviar.", "There is no other harness to send to."))
                .font(OCTheme.mono(11))
                .foregroundStyle(OCTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(app.t("Añadir servidor local…", "Add local server…")) {
                showLocalServers = true
            }
            .buttonStyle(OCSecondaryButtonStyle())
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: OCTheme.radiusPanel, style: .continuous)
                .fill(OCTheme.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: OCTheme.radiusPanel, style: .continuous)
                .stroke(OCTheme.borderSoft, lineWidth: 1)
        )
    }

    private func loadOptions() async {
        isLoading = true
        options = await app.handoffOptions(for: request.source)
        isLoading = false
    }
}

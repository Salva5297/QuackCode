import SwiftUI

private struct RelayOptionEntry: Identifiable {
    var index: Int
    var option: HandoffTargetOption
    var id: Int { index }
}

private struct RelayOptionGroup: Identifiable {
    var id: String
    var entries: [RelayOptionEntry]
}

/// Relay rules for one conversation plus the destination picker.
struct RelaySheet: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    let source: HandoffSource

    @State private var showPicker = false
    @State private var isLoadingOptions = false
    @State private var options: [HandoffTargetOption] = []
    @State private var showLocalServers = false

    var body: some View {
        NavigationStack {
            ZStack {
                OCTheme.canvas.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        explanation
                        rulesSection
                        addSection
                    }
                    .padding(18)
                }
            }
            .navigationTitle(app.t("Retransmitir al terminar", "Relay when finished"))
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
        .accessibilityIdentifier("relay.sheet")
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

    private var explanation: some View {
        Text(app.t(
            "Cuando el agente termine un turno en este chat, su respuesta final se enviará al destino elegido. Lo que llega por un envío no se retransmite solo.",
            "When the agent finishes a turn in this chat, its final answer is sent to the chosen target. Anything received through a handoff is not relayed again."
        ))
        .font(OCTheme.mono(11))
        .foregroundStyle(OCTheme.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var sourceRules: [RelayRule] {
        RelayStore.rules(for: source, in: app.relayRules)
    }

    private var rulesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if sourceRules.isEmpty {
                Text(app.t(
                    "Sin destinos. La respuesta final de este chat no se enviará a ningún otro arnés.",
                    "No targets. This chat’s final answer will not be sent to another harness."
                ))
                .font(OCTheme.mono(11))
                .foregroundStyle(OCTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(sourceRules) { rule in
                    rulePanel(rule)
                }
            }
        }
    }

    private func rulePanel(_ rule: RelayRule) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(rule.target.label)
                        .font(OCTheme.mono(12, weight: .medium))
                        .foregroundStyle(OCTheme.textBright)
                        .lineLimit(1)
                    Text(rule.target.label.components(separatedBy: " · ").first ?? rule.target.label)
                        .font(OCTheme.mono(10))
                        .foregroundStyle(OCTheme.textMuted)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Button {
                    removeRule(rule)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: OCTheme.tapTarget, height: OCTheme.tapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(OCGhostButtonStyle())
                .accessibilityLabel(app.t("Quitar", "Remove"))
                .accessibilityIdentifier("relay.remove")
            }

            Toggle(app.t("Incluir la pregunta", "Include the question"), isOn: Binding(
                get: { rule.includePrompt },
                set: { setIncludePrompt(rule.id, $0) }
            ))
            .font(OCTheme.mono(11))
            .tint(OCTheme.accent)

            Toggle(app.t("Activa", "Enabled"), isOn: Binding(
                get: { rule.isEnabled },
                set: { setEnabled(rule.id, $0) }
            ))
            .font(OCTheme.mono(11))
            .tint(OCTheme.accent)

            statusLine(rule)
        }
        .padding(10)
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

    @ViewBuilder
    private func statusLine(_ rule: RelayRule) -> some View {
        if let delivery = rule.lastDelivery {
            switch delivery {
            case .delivered(let at):
                HStack(spacing: 4) {
                    Text(app.t("Último envío: entregado", "Last relay: delivered"))
                    Text(at, style: .relative)
                }
                .font(OCTheme.mono(10))
                .foregroundStyle(OCTheme.green)
            case .failed(let at, let failure):
                HStack(spacing: 4) {
                    Text(app.t(
                        "Último envío falló: \(failure.message)",
                        "Last relay failed: \(failure.message)"
                    ))
                    Text(at, style: .relative)
                }
                .font(OCTheme.mono(10))
                .foregroundStyle(OCTheme.amber)
            }
        } else {
            Text(app.t("Sin envíos todavía", "No relays yet"))
                .font(OCTheme.mono(10))
                .foregroundStyle(OCTheme.textMuted)
        }
    }

    private var addSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                showPicker.toggle()
            } label: {
                Text(app.t("Añadir destino…", "Add target…"))
                    .frame(minHeight: OCTheme.tapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(OCSecondaryButtonStyle())
            .accessibilityIdentifier("relay.add")

            if showPicker {
                pickerView
            }
        }
        .task(id: showPicker) {
            guard showPicker else { return }
            await loadOptions()
        }
    }

    @ViewBuilder
    private var pickerView: some View {
        if isLoadingOptions {
            ProgressView()
                .tint(OCTheme.textSecondary)
        } else if !isLoadingOptions && !options.contains(where: { $0.isEnabled }) {
            emptyTargets
        } else {
            ForEach(optionGroups) { group in
                VStack(alignment: .leading, spacing: 4) {
                    Text(group.id.uppercased())
                        .font(OCTheme.mono(10, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(OCTheme.textMuted)
                    ForEach(group.entries) { entry in
                        optionRow(entry.option, index: entry.index)
                    }
                }
            }
        }
    }

    private var optionGroups: [RelayOptionGroup] {
        var groups: [RelayOptionGroup] = []
        for (index, option) in options.enumerated() {
            if let groupIndex = groups.firstIndex(where: { $0.id == option.groupTitle }) {
                groups[groupIndex].entries.append(RelayOptionEntry(index: index, option: option))
            } else {
                groups.append(RelayOptionGroup(
                    id: option.groupTitle,
                    entries: [RelayOptionEntry(index: index, option: option)]
                ))
            }
        }
        return groups
    }

    private func optionRow(_ option: HandoffTargetOption, index: Int) -> some View {
        Button {
            guard option.isEnabled else { return }
            addRule(option)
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
            }
            .frame(maxWidth: .infinity, minHeight: max(48, OCTheme.tapTarget), alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!option.isEnabled)
        .opacity(option.isEnabled ? 1 : 0.4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            [option.title, option.subtitle, option.disabledNote]
                .compactMap { $0 }
                .joined(separator: ", ")
        )
        .accessibilityIdentifier("relay.target.\(index)")
    }

    private var emptyTargets: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(app.t(
                "No hay otro arnés al que enviar.",
                "There is no other harness to send to."
            ))
            .font(OCTheme.mono(11))
            .foregroundStyle(OCTheme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)

            Button {
                showLocalServers = true
            } label: {
                Text(app.t("Añadir servidor local…", "Add local server…"))
                    .frame(minHeight: OCTheme.tapTarget)
                    .contentShape(Rectangle())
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

    private func addRule(_ option: HandoffTargetOption) {
        let rule = RelayRule(
            id: UUID(),
            source: source,
            target: option.target,
            includePrompt: true,
            isEnabled: true,
            createdAt: Date(),
            lastDeliveredTurnKey: nil,
            lastDelivery: nil
        )
        app.relayRules = RelayStore.upsert(rule, in: app.relayRules)
        RelayStore.save(app.relayRules)
        showPicker = false
    }

    private func removeRule(_ rule: RelayRule) {
        app.relayRules = RelayStore.remove(id: rule.id, from: app.relayRules)
        RelayStore.save(app.relayRules)
    }

    private func setIncludePrompt(_ id: UUID, _ value: Bool) {
        var updated = app.relayRules
        guard let index = updated.firstIndex(where: { $0.id == id }) else { return }
        updated[index].includePrompt = value
        app.relayRules = updated
        RelayStore.save(updated)
    }

    private func setEnabled(_ id: UUID, _ value: Bool) {
        var updated = app.relayRules
        guard let index = updated.firstIndex(where: { $0.id == id }) else { return }
        updated[index].isEnabled = value
        app.relayRules = updated
        RelayStore.save(updated)
    }

    private func loadOptions() async {
        isLoadingOptions = true
        options = await app.handoffOptions(for: source)
        isLoadingOptions = false
    }
}

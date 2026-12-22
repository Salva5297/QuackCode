import SwiftUI

/// Metadata for the selected model, with fresh Ollama `/api/show` details
/// merged over the catalogue values when available.
struct LocalModelInfoSheet: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss

    let endpoint: LocalEndpoint?
    let model: LocalModel
    let conversationID: UUID

    @State private var details: LocalModelDetails?
    @State private var detailsFailed = false

    private var shownModel: LocalModel {
        if let details {
            return LocalModelCatalog.applyOllamaShow(details, to: model)
        }
        return model
    }

    var body: some View {
        NavigationStack {
            ZStack {
                OCTheme.canvas.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        OCFormSection(title: app.t("MODELO", "MODEL")) {
                            HStack(alignment: .top, spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(shownModel.displayName)
                                        .font(OCTheme.mono(14, weight: .medium))
                                        .foregroundStyle(OCTheme.textBright)
                                        .fixedSize(horizontal: false, vertical: true)
                                    if let endpoint {
                                        Text("\(endpoint.displayName) · \(endpoint.kind.displayName)")
                                            .font(OCTheme.mono(10))
                                            .foregroundStyle(OCTheme.textMuted)
                                    }
                                }
                                Spacer()
                            }
                            .accessibilityElement(children: .combine)

                            infoRow(
                                label: app.t("Contexto", "Context"),
                                value: LocalFormat.contextDetail(shownModel.contextLength)
                            )
                            infoRow(
                                label: app.t("Cuantización", "Quantization"),
                                value: shownModel.quantization ?? "—"
                            )
                            infoRow(
                                label: app.t("Parámetros", "Parameters"),
                                value: parameterText
                            )
                            infoRow(
                                label: app.t("Tamaño", "Size"),
                                value: shownModel.sizeBytes.map(LocalFormat.bytes) ?? "—"
                            )
                            infoRow(
                                label: app.t("Familia", "Family"),
                                value: shownModel.family ?? "—"
                            )
                            infoRow(
                                label: app.t("Formato", "Format"),
                                value: shownModel.format ?? "—"
                            )
                            capabilitiesRow
                            infoRow(
                                label: app.t("Estado", "State"),
                                value: stateText
                            )
                            infoRow(
                                label: app.t("Servidor", "Server"),
                                value: serverText
                            )
                            infoRow(
                                label: app.t("Motor", "Runtime"),
                                value: endpoint?.kind.displayName ?? "—"
                            )
                        }

                        if detailsFailed {
                            Text(app.t(
                                "No se pudieron leer todos los datos.",
                                "Could not read all details."
                            ))
                                .font(OCTheme.mono(10))
                                .foregroundStyle(OCTheme.textMuted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(18)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle(app.t("Información del modelo", "Model info"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(width: OCTheme.tapTarget, height: OCTheme.tapTarget)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(app.t("Cerrar", "Close"))
                }
            }
            .toolbarBackground(OCTheme.canvas, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(OCTheme.isDark ? .dark : .light, for: .navigationBar)
        }
        .presentationBackground(OCTheme.canvas)
        .accessibilityIdentifier("local.modelInfo.sheet")
        .task {
            guard let endpoint, endpoint.kind == .ollama else { return }
            let result = await app.fetchLocalModelDetails(
                endpointID: endpoint.id,
                modelID: model.id
            )
            if let result {
                details = result
                detailsFailed = false
            } else {
                detailsFailed = true
            }
        }
    }

    private var parameterText: String {
        if let count = details?.parameterCount {
            return LocalFormat.parameterCount(count)
        }
        return shownModel.parameterSize ?? "—"
    }

    private var capabilitiesText: String {
        let values = shownModel.capabilities.map(\.rawValue)
        return values.isEmpty ? "—" : values.joined(separator: " · ")
    }

    private var stateText: String {
        guard let loaded = shownModel.isLoaded else { return "—" }
        let state = loaded
            ? app.t("Cargado", "Loaded")
            : app.t("No cargado", "Not loaded")
        guard loaded, let expires = shownModel.loadedExpiresAt else { return state }
        return "\(state) · \(expires.formatted(date: .abbreviated, time: .shortened))"
    }

    private var serverText: String {
        guard let endpoint else { return "—" }
        return "\(endpoint.displayName) · \(LocalEndpointURL.displayHost(endpoint.baseURL))"
    }

    private var capabilitiesRow: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(app.t("Capacidades", "Capabilities"))
                .font(OCTheme.mono(10, weight: .semibold))
                .textCase(.uppercase)
                .tracking(0.8)
                .foregroundStyle(OCTheme.textMuted)
            Spacer(minLength: 12)
            if shownModel.capabilities.isEmpty {
                Text("—")
                    .font(OCTheme.mono(12))
                    .foregroundStyle(OCTheme.textPrimary)
            } else {
                HStack(spacing: 4) {
                    ForEach(shownModel.capabilities, id: \.self) { capability in
                        Text(capability.rawValue)
                            .font(OCTheme.mono(10, weight: .medium))
                            .foregroundStyle(OCTheme.textSecondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(
                                RoundedRectangle(cornerRadius: OCTheme.radiusChip, style: .continuous)
                                    .fill(OCTheme.chip)
                            )
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(app.t("Capacidades", "Capabilities")), \(capabilitiesText)")
    }

    private func infoRow(label: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(label)
                .font(OCTheme.mono(10, weight: .semibold))
                .textCase(.uppercase)
                .tracking(0.8)
                .foregroundStyle(OCTheme.textMuted)
            Spacer(minLength: 12)
            Text(value)
                .font(OCTheme.mono(12))
                .foregroundStyle(OCTheme.textPrimary)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label), \(value)")
    }
}

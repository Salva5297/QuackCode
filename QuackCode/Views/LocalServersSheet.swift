import SwiftUI

/// Saved local model servers and the form to check and add a new one.
struct LocalServersSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var selectedKind: LocalRuntimeKind?
    @State private var address = ""
    @State private var apiKey = ""
    @State private var checking = false
    @State private var showLocalActivity = false
    @State private var refreshing: Set<UUID> = []
    @State private var lastOutcome: LocalProbeOutcome?
    @State private var lastError: LocalEndpointError?
    @State private var checkedAddress: String?
    @State private var checkedKind: LocalRuntimeKind?
    @State private var checkedKey: String?
    @State private var pendingForget: LocalEndpoint?

    private var normalizedAddress: String? {
        if case .success(let value) = LocalEndpointURL.validate(address) {
            return value
        }
        return nil
    }

    private var canAdd: Bool {
        guard lastOutcome != nil, let normalizedAddress else { return false }
        return checkedAddress == normalizedAddress
            && checkedKind == selectedKind
            && checkedKey == apiKey
    }

    var body: some View {
        NavigationStack {
            ZStack {
                OCTheme.canvas.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        savedSection
                        addForm
                        Spacer(minLength: 24)
                    }
                    .padding(18)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle(model.t("Servidores locales", "Local servers"))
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
                    .accessibilityLabel(model.t("Cerrar", "Close"))
                }
            }
            .toolbarBackground(OCTheme.canvas, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(OCTheme.isDark ? .dark : .light, for: .navigationBar)
            .alert(forgetTitle, isPresented: Binding(
                get: { pendingForget != nil },
                set: { if !$0 { pendingForget = nil } }
            )) {
                Button(model.t("Olvidar", "Forget"), role: .destructive) {
                    if let endpoint = pendingForget {
                        model.removeLocalEndpoint(id: endpoint.id)
                    }
                    pendingForget = nil
                }
                Button(model.t("Cancelar", "Cancel"), role: .cancel) {
                    pendingForget = nil
                }
            } message: {
                Text(model.t(
                    "Se borrará el servidor y su clave API del Llavero.",
                    "The server and its API key will be removed from the Keychain."
                ))
            }
        }
        .presentationBackground(OCTheme.canvas)
        .accessibilityIdentifier("localServers.sheet")
        .sheet(isPresented: $showLocalActivity) {
            LocalActivitySheet()
        }
    }

    private var savedSection: some View {
        OCFormSection(title: model.t("Servidores locales", "Local servers")) {
            if model.localEndpoints.isEmpty {
                Text(model.t(
                    "Conecta Ollama, LM Studio, llama.cpp o un servidor compatible con OpenAI.",
                    "Connect Ollama, LM Studio, llama.cpp or an OpenAI-compatible server."
                ))
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(model.localEndpoints) { endpoint in
                    savedEndpointPanel(endpoint)
                }
            }

            Button {
                showLocalActivity = true
            } label: {
                Text(model.t("Actividad local", "Local activity"))
                    .contentShape(Rectangle())
            }
            .buttonStyle(OCGhostButtonStyle())
        }
    }

    private func savedEndpointPanel(_ endpoint: LocalEndpoint) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                OCStatusDot(color: endpointTint(endpoint), size: 5)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(endpoint.displayName)
                        .font(OCTheme.mono(12, weight: .medium))
                        .foregroundStyle(OCTheme.textBright)
                        .lineLimit(1)

                    Text("\(endpoint.kind.displayName) · \(LocalEndpointURL.displayHost(endpoint.baseURL))")
                        .font(OCTheme.mono(10))
                        .foregroundStyle(OCTheme.textMuted)
                        .lineLimit(1)

                    if endpoint.isDemo {
                        Text(model.t("Demo local", "Local demo"))
                            .font(OCTheme.mono(10, weight: .semibold))
                            .foregroundStyle(OCTheme.textMuted)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(endpointAccessibilityLabel(endpoint))

                Spacer()

                Button {
                    refresh(endpoint.id)
                } label: {
                    Text(model.t("Comprobar", "Check"))
                        .contentShape(Rectangle())
                }
                .buttonStyle(OCGhostButtonStyle())
                .disabled(refreshing.contains(endpoint.id))

                Button {
                    pendingForget = endpoint
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(OCTheme.textMuted)
                        .frame(minWidth: OCTheme.tapTarget, minHeight: OCTheme.tapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.t("Olvidar servidor local", "Forget local server"))
            }
            .frame(minHeight: OCTheme.tapTarget)
            .contentShape(Rectangle())
            .contextMenu {
                Button(model.t("Olvidar servidor local", "Forget local server"), role: .destructive) {
                    pendingForget = endpoint
                }
            }

            if refreshing.contains(endpoint.id) {
                ProgressView()
            }

            if let outcome = model.localCatalogs[endpoint.id] {
                Text(modelCount(outcome.models.count))
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.textMuted)

                ForEach(outcome.models) { item in
                    modelRow(endpoint: endpoint, model: item)
                }
            }

            if let error = model.localEndpointErrors[endpoint.id] {
                Text(error.errorDescription ?? "")
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: OCTheme.radiusPanel, style: .continuous)
                .fill(OCTheme.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: OCTheme.radiusPanel, style: .continuous)
                .stroke(OCTheme.border, lineWidth: 1)
        )
    }

    private func modelRow(endpoint: LocalEndpoint, model item: LocalModel) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.displayName)
                        .font(OCTheme.mono(12))
                        .foregroundStyle(OCTheme.textBright)
                        .lineLimit(1)

                    if let summary = LocalFormat.modelSummary(item) {
                        Text(summary)
                            .font(OCTheme.mono(10))
                            .foregroundStyle(OCTheme.textMuted)
                            .lineLimit(2)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(model.t(
                    "\(item.displayName), \(LocalFormat.modelSummary(item) ?? ""), \(item.isLoaded == true ? model.t("Cargado", "Loaded") : model.t("Sin cargar", "Not loaded"))",
                    "\(item.displayName), \(LocalFormat.modelSummary(item) ?? ""), \(item.isLoaded == true ? model.t("Cargado", "Loaded") : model.t("Sin cargar", "Not loaded"))"
                ))

                Spacer()

                if item.isLoaded == true {
                    Text(model.t("Cargado", "Loaded"))
                        .font(OCTheme.mono(10, weight: .semibold))
                        .foregroundStyle(OCTheme.green)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: OCTheme.radiusChip, style: .continuous)
                                .fill(OCTheme.chip)
                        )
                        .accessibilityHidden(true)
                }
            }

            if let expiresAt = item.loadedExpiresAt, item.isLoaded == true {
                Text(expiresAt.formatted(date: .abbreviated, time: .shortened))
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.textMuted)
            }

            if endpoint.kind == .ollama {
                Button {
                    Task {
                        await model.setOllamaModelLoaded(
                            endpointID: endpoint.id,
                            modelID: item.id,
                            loaded: !(item.isLoaded ?? false)
                        )
                    }
                } label: {
                    Text(item.isLoaded == true
                        ? model.t("Descargar de memoria", "Unload")
                        : model.t("Cargar", "Load")
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(OCGhostButtonStyle())
            }
        }
        .padding(.vertical, 4)
    }

    private var addForm: some View {
        OCFormSection(title: model.t("Añadir servidor local", "Add local server")) {
            OCTextField(
                placeholder: model.t("Nombre (opcional)", "Name (optional)"),
                text: $name
            )

            Picker(
                model.t("Detectar automáticamente", "Detect automatically"),
                selection: $selectedKind
            ) {
                Text(model.t("Detectar automáticamente", "Detect automatically"))
                    .tag(LocalRuntimeKind?.none)
                ForEach(LocalRuntimeKind.allCases, id: \.self) { kind in
                    Text(kind.displayName)
                        .tag(Optional(kind))
                }
            }
            .pickerStyle(.menu)
            .tint(OCTheme.textPrimary)

            Text(model.t("Dirección", "Address"))
                .font(OCTheme.mono(10))
                .foregroundStyle(OCTheme.textMuted)

            OCTextField(
                placeholder: "0.0.0.0:11434",
                text: $address,
                keyboard: .URL
            )
            .accessibilityIdentifier("localServers.address")

            Text(model.t("Clave API (opcional)", "API key (optional)"))
                .font(OCTheme.mono(10))
                .foregroundStyle(OCTheme.textMuted)

            SecureField(model.t("Clave API (opcional)", "API key (optional)"), text: $apiKey)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(OCTheme.mono(13))
                .foregroundStyle(OCTheme.textPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                        .fill(OCTheme.surfaceRaised)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                        .stroke(OCTheme.borderSoft, lineWidth: 1)
                )
                .accessibilityIdentifier("localServers.apiKey")

            if LocalEndpointSecurity.sendsKeyUnencrypted(baseURL: address, hasKey: !apiKey.isEmpty) {
                Text(model.t(
                    "La clave API viajará sin cifrar por http://. Usa https:// o una red privada.",
                    "The API key will travel unencrypted over http://. Use https:// or a private network."
                ))
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                Button {
                    checkLocal()
                } label: {
                    Text(model.t("Comprobar", "Check"))
                        .contentShape(Rectangle())
                }
                .buttonStyle(OCSecondaryButtonStyle())
                .accessibilityIdentifier("localServers.check")
                .disabled(checking)

                if checking {
                    ProgressView()
                }
            }

            if let lastOutcome {
                Text(detectedText(lastOutcome))
                    .font(OCTheme.mono(11))
                    .foregroundStyle(OCTheme.green)
                    .fixedSize(horizontal: false, vertical: true)

                detectedPreview(lastOutcome)
            } else if let lastError {
                Text(errorText(lastError))
                    .font(OCTheme.mono(11))
                    .foregroundStyle(OCTheme.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button {
                addLocal()
            } label: {
                Text(model.t("Añadir", "Add"))
                    .contentShape(Rectangle())
            }
            .buttonStyle(OCPrimaryButtonStyle())
            .accessibilityIdentifier("localServers.add")
            .disabled(!canAdd)
        }
        .onChange(of: address) { _, _ in invalidateCheck() }
        .onChange(of: selectedKind) { _, _ in invalidateCheck() }
        .onChange(of: apiKey) { _, _ in invalidateCheck() }
    }

    private func detectedPreview(_ outcome: LocalProbeOutcome) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if outcome.models.isEmpty {
                Text(model.t("Sin modelos", "No models"))
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.textMuted)
            } else {
                ForEach(outcome.models) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.displayName)
                            .font(OCTheme.mono(11))
                            .foregroundStyle(OCTheme.textPrimary)
                            .lineLimit(1)

                        if let summary = LocalFormat.modelSummary(item) {
                            Text(summary)
                                .font(OCTheme.mono(10))
                                .foregroundStyle(OCTheme.textMuted)
                        }
                    }
                }
            }
        }
    }

    private func checkLocal() {
        let baseURL = address
        let kind = selectedKind
        let key = apiKey
        let normalized = normalizedAddress

        checking = true
        invalidateCheck()

        Task {
            let result = await model.checkLocalEndpoint(
                baseURL: baseURL,
                forcedKind: kind,
                apiKey: key
            )
            checking = false
            switch result {
            case .success(let outcome):
                lastOutcome = outcome
                checkedAddress = normalized
                checkedKind = kind
                checkedKey = key
            case .failure(let error):
                lastError = error
            }
        }
    }

    private func addLocal() {
        guard let outcome = lastOutcome, canAdd else { return }
        model.addLocalEndpoint(
            name: name,
            baseURL: address,
            apiKey: apiKey,
            outcome: outcome
        )
        name = ""
        address = ""
        apiKey = ""
        selectedKind = nil
        invalidateCheck()
    }

    private func invalidateCheck() {
        lastOutcome = nil
        lastError = nil
        checkedAddress = nil
        checkedKind = nil
        checkedKey = nil
    }

    private func refresh(_ id: UUID) {
        refreshing.insert(id)
        Task {
            await model.refreshLocalEndpoint(id: id)
            refreshing.remove(id)
        }
    }

    /// A key that was sent and refused is told apart from a server that asks
    /// for one: the key did travel, and the server did not take it.
    private func errorText(_ error: LocalEndpointError) -> String {
        if case .unauthorized = error,
           !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            return model.t(
                "El servidor rechazó la clave API.",
                "The server rejected the API key."
            )
        }
        return error.errorDescription ?? ""
    }

    private func detectedText(_ outcome: LocalProbeOutcome) -> String {
        let count = modelCount(outcome.models.count)
        return model.t(
            "Detectado: \(outcome.kind.displayName) · \(count)",
            "Detected: \(outcome.kind.displayName) · \(count)"
        )
    }

    private func modelCount(_ count: Int) -> String {
        count == 1
            ? model.t("1 modelo", "1 model")
            : model.t("\(count) modelos", "\(count) models")
    }

    private var forgetTitle: String {
        guard let pendingForget else { return "" }
        return model.t(
            "¿Olvidar «\(pendingForget.displayName)»?",
            "Forget “\(pendingForget.displayName)”?"
        )
    }

    private func endpointTint(_ endpoint: LocalEndpoint) -> Color {
        if model.localEndpointErrors[endpoint.id] != nil { return OCTheme.red }
        if model.localCatalogs[endpoint.id] != nil { return OCTheme.green }
        return OCTheme.textFaint
    }

    private func endpointStatusText(_ endpoint: LocalEndpoint) -> String {
        if let error = model.localEndpointErrors[endpoint.id] {
            return model.t(
                "error: \(error.errorDescription ?? "")",
                "error: \(error.errorDescription ?? "")"
            )
        }
        if let outcome = model.localCatalogs[endpoint.id] {
            let count = modelCount(outcome.models.count)
            return model.t("conectado, \(count)", "reachable, \(count)")
        }
        return model.t("sin comprobar", "not checked")
    }

    private func endpointAccessibilityLabel(_ endpoint: LocalEndpoint) -> String {
        var parts = [endpoint.displayName, endpoint.kind.displayName, endpointStatusText(endpoint)]
        if endpoint.isDemo {
            parts.append(model.t("Demo local", "Local demo"))
        }
        return parts.joined(separator: ", ")
    }
}

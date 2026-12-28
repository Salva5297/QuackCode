import SwiftUI

struct HarnessConnectionDetailSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    let connectionID: UUID
    var onOpenConversation: (() -> Void)? = nil

    @State private var loadingConfig = false
    @State private var loadingSessions = false
    @State private var openingSessionID: String?

    private var connection: HarnessConnection? {
        model.harnessConnections.first { $0.id == connectionID }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                OCTheme.canvas.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if let connection {
                            content(connection)
                        } else {
                            Text(model.t("La conexión ya no está guardada.", "The connection is no longer saved."))
                                .font(OCTheme.mono(12))
                            .foregroundStyle(OCTheme.amber)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(18)
                }
            }
            .navigationTitle(connection?.displayName ?? model.t("Conexión", "Connection"))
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
        }
        .presentationBackground(OCTheme.canvas)
        .accessibilityIdentifier("harness.connection.detail")
        .task(id: connectionID) {
            await loadIfNeeded()
        }
    }

    @ViewBuilder
    private func content(_ connection: HarnessConnection) -> some View {
        header(connection)

        Button {
            if model.newHarnessConversation(connectionID: connectionID) != nil {
                dismiss()
                onOpenConversation?()
            }
        } label: {
            Text(model.t("Nueva conversación", "New conversation"))
                .contentShape(Rectangle())
        }
        .buttonStyle(OCPrimaryButtonStyle())
        .accessibilityIdentifier("harness.connection.newChat")
        .disabled(!isSupported(connection))

        if !isSupported(connection) {
            Text(model.t("Las conversaciones con arneses están disponibles primero para Claude Code.", "Harness conversations are available for Claude Code first."))
                .font(OCTheme.mono(10))
            .foregroundStyle(OCTheme.textMuted)
            .fixedSize(horizontal: false, vertical: true)
            Text(model.t("Codex ya está disponible.", "Codex is available too."))
                .font(OCTheme.mono(10))
                .foregroundStyle(OCTheme.textMuted)
                .fixedSize(horizontal: false, vertical: true)
        }

        if connection.kind == .antigravity {
            Text(model.t(AntigravityHarness.limitationES, AntigravityHarness.limitationEN))
                .font(OCTheme.mono(10))
                .foregroundStyle(OCTheme.textMuted)
                .fixedSize(horizontal: false, vertical: true)
        }

        if connection.kind == .openCode {
            Text(model.t(OpenCodeHarness.limitationES, OpenCodeHarness.limitationEN))
                .font(OCTheme.mono(10))
                .foregroundStyle(OCTheme.textMuted)
                .fixedSize(horizontal: false, vertical: true)
        }

        if isSupported(connection) {
            configSection(connection)
            if hasNativeSessions(connection) {
                sessionsSection(connection)
            }
        }
    }

    private func isSupported(_ connection: HarnessConnection) -> Bool {
        connection.kind == .claudeCode || connection.kind == .codex || connection.kind == .antigravity || connection.kind == .openCode
    }

    private func hasNativeSessions(_ connection: HarnessConnection) -> Bool {
        connection.kind == .claudeCode || connection.kind == .codex
    }

    private func header(_ connection: HarnessConnection) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(connection.displayName)
                .font(OCTheme.mono(16, weight: .medium))
                .foregroundStyle(OCTheme.textBright)
                .accessibilityAddTraits(.isHeader)

            Text("\(connection.kind.displayName) · \(connection.isDemo ? model.t("Demo", "Demo") : connection.sshProfile.displayName)")
                .font(OCTheme.mono(10))
                .foregroundStyle(OCTheme.textMuted)

            Text(connection.directory)
                .font(OCTheme.mono(10))
                .foregroundStyle(OCTheme.textMuted)

            if let mode = connection.serverMode {
                Text(model.t(
                    "Modo servidor: \(mode.displayName)",
                    "Server mode: \(mode.displayName)"
                ))
                .font(OCTheme.mono(10))
                .foregroundStyle(OCTheme.textMuted)
                .fixedSize(horizontal: false, vertical: true)
            }

            if let version = model.harnessCheckResults[connection.id]?.version ?? connection.lastVersion,
               !version.isEmpty
            {
                Text(model.t("versión \(version)", "version \(version)"))
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.green)
            } else {
                Text(model.t("sin comprobar", "not checked"))
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.textMuted)
            }

            if let error = model.harnessDetailErrors[connection.id] {
                Text(error.message)
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func configSection(_ connection: HarnessConnection) -> some View {
        OCFormSection(title: model.t("Configuración descubierta", "Discovered configuration")) {
            HStack {
                Spacer()
                Button {
                    Task {
                        loadingConfig = true
                        _ = await model.refreshHarnessConfig(connectionID: connectionID)
                        loadingConfig = false
                    }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .contentShape(Rectangle())
                }
                .buttonStyle(OCGhostButtonStyle())
                .accessibilityLabel(model.t("Actualizar configuración", "Refresh configuration"))
                .accessibilityIdentifier("harness.connection.config.refresh")
                .disabled(loadingConfig)
            }

            let items = model.harnessConfigItems[connection.id] ?? []
            if loadingConfig && items.isEmpty {
                ProgressView()
            } else if items.isEmpty {
                Text(model.t("Sin configuración descubierta.", "No configuration discovered."))
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(configCategories, id: \.self) { category in
                    let group = items.filter { $0.category == category }
                    if !group.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            OCEyebrow(text: categoryTitle(category))
                            ForEach(group) { item in
                                configRow(item)
                            }
                        }
                    }
                }
            }
        }
        .accessibilityIdentifier("harness.connection.config")
    }

    private func configRow(_ item: HarnessConfigItem) -> some View {
        let label = [item.name, item.detail, item.path]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 2) {
            Text(item.name)
                .font(OCTheme.mono(12, weight: .medium))
                .foregroundStyle(OCTheme.textBright)
                .fixedSize(horizontal: false, vertical: true)
            if let detail = item.detail, !detail.isEmpty {
                Text(detail)
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let path = item.path, !path.isEmpty {
                Text(path)
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
    }

    private func sessionsSection(_ connection: HarnessConnection) -> some View {
        OCFormSection(title: model.t("Sesiones nativas", "Native sessions")) {
            HStack {
                Spacer()
                Button {
                    Task {
                        loadingSessions = true
                        _ = await model.refreshHarnessSessions(connectionID: connectionID)
                        loadingSessions = false
                    }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .contentShape(Rectangle())
                }
                .buttonStyle(OCGhostButtonStyle())
                .accessibilityLabel(model.t("Actualizar sesiones", "Refresh sessions"))
                .accessibilityIdentifier("harness.connection.sessions.refresh")
                .disabled(loadingSessions)
            }

            let sessions = model.harnessNativeSessions[connection.id] ?? []
            if loadingSessions && sessions.isEmpty {
                ProgressView()
            } else if sessions.isEmpty {
                if connection.kind == .codex {
                    Text(model.t("No hay sesiones nativas de Codex.", "No Codex native sessions."))
                        .font(OCTheme.mono(10))
                        .foregroundStyle(OCTheme.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(model.t("No hay sesiones nativas de Claude Code.", "No Claude Code native sessions."))
                        .font(OCTheme.mono(10))
                        .foregroundStyle(OCTheme.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                ForEach(sessions) { summary in
                    Button {
                        Task {
                            openingSessionID = summary.id
                            if await model.openNativeHarnessSession(connectionID: connectionID, summary: summary) != nil {
                                dismiss()
                                onOpenConversation?()
                            } else {
                                openingSessionID = nil
                            }
                        }
                    } label: {
                        HStack(alignment: .top, spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(summary.title)
                                    .font(OCTheme.mono(12, weight: .medium))
                                    .foregroundStyle(OCTheme.textBright)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(summary.directory ?? summary.path ?? "")
                                    .font(OCTheme.mono(10))
                                    .foregroundStyle(OCTheme.textMuted)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            if openingSessionID == summary.id {
                                ProgressView()
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: OCTheme.tapTarget, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(sessionLabel(summary))
                }
            }
        }
        .accessibilityIdentifier("harness.sessions")
    }

    private func sessionLabel(_ summary: HarnessSessionSummary) -> String {
        [summary.title, summary.directory, summary.path]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    private var configCategories: [HarnessConfigCategory] {
        [.instructions, .settings, .hooks, .mcp, .agents, .skills, .other]
    }

    private func categoryTitle(_ category: HarnessConfigCategory) -> String {
        switch category {
        case .instructions:
            return model.t("Instrucciones", "Instructions")
        case .settings:
            return model.t("Ajustes", "Settings")
        case .hooks:
            return model.t("Hooks", "Hooks")
        case .mcp:
            return model.t("MCP", "MCP")
        case .agents:
            return model.t("Agentes", "Agents")
        case .skills:
            return model.t("Skills", "Skills")
        case .other:
            return model.t("Otros", "Other")
        }
    }

    private func loadIfNeeded() async {
        guard let connection, connection.kind == .claudeCode || connection.kind == .codex || connection.kind == .antigravity || connection.kind == .openCode else { return }
        if (model.harnessConfigItems[connectionID] ?? []).isEmpty {
            loadingConfig = true
            _ = await model.refreshHarnessConfig(connectionID: connectionID)
            loadingConfig = false
        }
        if hasNativeSessions(connection), (model.harnessNativeSessions[connectionID] ?? []).isEmpty {
            loadingSessions = true
            _ = await model.refreshHarnessSessions(connectionID: connectionID)
            loadingSessions = false
        }
    }
}

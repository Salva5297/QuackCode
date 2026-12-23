import SwiftUI

private extension SubmitLabel {
    /// The keyboard shows its Go key; Return still runs the command via onSubmit.
    static var run: SubmitLabel { .go }
}

/// Terminal-like console for the in-app `gh`/`glab` command layer.
struct GitCLISheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var selectedHostID: UUID?
    @State private var input = ""
    @State private var lines: [GitOutputLine] = []
    @State private var isRunning = false
    @State private var history: [String] = []
    @State private var showGitHostSheet = false
    @State private var copied = false

    var body: some View {
        NavigationStack {
            ZStack {
                OCTheme.canvas.ignoresSafeArea()

                VStack(alignment: .leading, spacing: 10) {
                    hostBar
                    if model.gitHosts.isEmpty {
                        emptyState
                    }
                    transcript
                    quickActions
                    recentRow
                    inputRow
                }
                .padding(14)
            }
            .navigationTitle(model.t("GitLab / GitHub CLI", "GitLab / GitHub CLI"))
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
        .presentationBackground(OCTheme.canvas)
        .accessibilityIdentifier("git.cli.sheet")
        .sheet(isPresented: $showGitHostSheet, onDismiss: {
            syncSelectedHost()
        }) {
            GitHostSheet()
        }
        .onAppear {
            history = GitCLIHistory.load()
            syncSelectedHost()
            if lines.isEmpty {
                lines = GitOutputFormatter.help(nil)
            }
        }
        .onChange(of: model.gitHosts) { _, _ in
            syncSelectedHost()
        }
    }

    // MARK: - Host bar

    private var hostBar: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                OCEyebrow(text: model.t("Host", "Host"))

                if selectedHost != nil {
                    hostSelector
                } else {
                    noHostSelector
                }
            }

            Spacer(minLength: 0)

            Button {
                copyTranscript()
            } label: {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: OCTheme.tapTarget, height: OCTheme.tapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(OCGhostButtonStyle())
            .accessibilityLabel(model.t("Copiar transcripción", "Copy transcript"))
            .accessibilityIdentifier("git.cli.copy")
            .disabled(lines.isEmpty || isRunning)
        }
    }

    @ViewBuilder
    private var hostSelector: some View {
        if let current = selectedHost {
            if model.gitHosts.count > 1 {
                Menu {
                    ForEach(model.gitHosts) { host in
                        Button {
                            selectedHostID = host.id
                        } label: {
                            Label(
                                host.displayName,
                                systemImage: host.id == current.id ? "checkmark" : "server.rack"
                            )
                        }
                    }
                } label: {
                    hostLabel(current)
                }
                .disabled(isRunning)
                .accessibilityIdentifier("git.cli.host")
                .accessibilityLabel(hostAccessibilityLabel(current))
            } else {
                hostLabel(current)
                    .accessibilityIdentifier("git.cli.host")
                    .accessibilityLabel(hostAccessibilityLabel(current))
            }
        }
    }

    private var noHostSelector: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(model.t("Sin servidor", "No server"))
                .font(OCTheme.mono(12, weight: .medium))
                .foregroundStyle(OCTheme.textBright)
                .lineLimit(1)

            Text(model.t("Añade un servidor Git", "Add a Git server"))
                .font(OCTheme.mono(10))
                .foregroundStyle(OCTheme.textMuted)
                .lineLimit(1)
        }
        .frame(minHeight: OCTheme.tapTarget, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityIdentifier("git.cli.host")
        .accessibilityLabel(model.t("Sin servidor", "No server"))
    }

    private func hostLabel(_ host: GitHost) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(host.displayName)
                .font(OCTheme.mono(12, weight: .medium))
                .foregroundStyle(OCTheme.textBright)
                .lineLimit(1)

            Text("\(host.provider.displayName) · \(accountText(host))")
                .font(OCTheme.mono(10))
                .foregroundStyle(OCTheme.textMuted)
                .lineLimit(1)
        }
        .frame(minHeight: OCTheme.tapTarget, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func hostAccessibilityLabel(_ host: GitHost) -> String {
        model.t(
            "Host \(host.displayName), \(host.provider.displayName), \(accountText(host))",
            "Host \(host.displayName), \(host.provider.displayName), \(accountText(host))"
        )
    }

    private func accountText(_ host: GitHost) -> String {
        if host.isDemo {
            return model.t("Demo", "Demo")
        }
        if let account = host.account, !account.isEmpty {
            return "@\(account)"
        }
        return model.t("sin comprobar", "not checked")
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
        .accessibilityLabel(model.t("Cerrar", "Close"))
    }

    // MARK: - Empty state

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(model.t(
                "Aún no hay ningún servidor Git. Añade uno con su token en el Llavero o prueba un servidor de ejemplo.",
                "No Git server yet. Add one with its token in the Keychain or try a sample server."
            ))
            .font(OCTheme.mono(11))
            .foregroundStyle(OCTheme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)

            Button {
                showGitHostSheet = true
            } label: {
                Text(model.t("Añadir servidor Git", "Add Git server"))
                    .frame(minHeight: OCTheme.tapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(OCSecondaryButtonStyle())
            .accessibilityIdentifier("git.cli.addHost")
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: OCTheme.radiusPanel, style: .continuous)
                .fill(OCTheme.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: OCTheme.radiusPanel, style: .continuous)
                .stroke(OCTheme.border, lineWidth: 1)
        )
        .accessibilityIdentifier("git.cli.empty")
    }

    // MARK: - Transcript

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(lines.indices, id: \.self) { index in
                        transcriptLine(lines[index])
                    }

                    Spacer()
                        .frame(height: 1)
                        .id("bottom")
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(model.t("Transcripción", "Transcript"))
                .accessibilityValue(lines.suffix(20).map(\.text).joined(separator: "\n"))
            }
            .onChange(of: lines) { _, _ in
                proxy.scrollTo("bottom", anchor: .bottom)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: OCTheme.radiusPanel, style: .continuous)
                .fill(OCTheme.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: OCTheme.radiusPanel, style: .continuous)
                .stroke(OCTheme.border, lineWidth: 1)
        )
        .accessibilityIdentifier("git.cli.transcript")
    }

    private func transcriptLine(_ line: GitOutputLine) -> some View {
        Group {
            switch line.style {
            case .plain:
                Text(line.text)
                    .font(OCTheme.mono(11))
                    .foregroundStyle(OCTheme.textPrimary)
            case .heading:
                Text(line.text)
                    .font(OCTheme.mono(12, weight: .semibold))
                    .foregroundStyle(OCTheme.textBright)
            case .muted:
                Text(line.text)
                    .font(OCTheme.mono(11))
                    .foregroundStyle(OCTheme.textMuted)
            case .success:
                Text(line.text)
                    .font(OCTheme.mono(11))
                    .foregroundStyle(OCTheme.green)
            case .error:
                Text(line.text)
                    .font(OCTheme.mono(11))
                    .foregroundStyle(OCTheme.red)
            case .link:
                Text(line.text)
                    .font(OCTheme.mono(11))
                    .foregroundStyle(OCTheme.accent)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func copyTranscript() {
        UIPasteboard.general.string = lines.map(\.text).joined(separator: "\n")
        copied = true
        Haptics.success()
    }

    // MARK: - Actions and input

    private var quickActions: some View {
        HStack(spacing: 8) {
            Button {
                submit(quickAssignedCommand)
            } label: {
                Text(model.t("Asignados", "Assigned"))
                    .frame(minHeight: OCTheme.tapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(OCSecondaryButtonStyle())
            .accessibilityIdentifier("git.cli.quick.assigned")
            .disabled(selectedHost == nil || isRunning)

            Button {
                submit("help")
            } label: {
                Text(model.t("Ayuda", "Help"))
                    .frame(minHeight: OCTheme.tapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(OCGhostButtonStyle())
            .accessibilityIdentifier("git.cli.quick.help")
            .disabled(isRunning)
        }
    }

    private var quickAssignedCommand: String {
        guard let host = selectedHost else { return "gh issue list" }
        return host.provider == .github ? "gh issue list" : "glab issue list"
    }

    @ViewBuilder
    private var recentRow: some View {
        let recent = GitCLIHistory.recent(history)
        if !recent.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(recent.indices, id: \.self) { index in
                        let command = recent[index]
                        Button {
                            submit(command)
                        } label: {
                            Text(command)
                                .font(OCTheme.mono(10))
                                .foregroundStyle(OCTheme.textSecondary)
                                .lineLimit(1)
                                .padding(.horizontal, 8)
                                .frame(minHeight: OCTheme.tapTarget)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(model.t("Repetir \(command)", "Repeat \(command)"))
                        .accessibilityIdentifier("git.cli.recent.\(index)")
                        .disabled(isRunning)
                    }
                }
            }
            .accessibilityIdentifier("git.cli.recent")
        }
    }

    private var inputRow: some View {
        HStack(alignment: .center, spacing: 8) {
            TextField(model.t("Comando: gh issue list", "Command: gh issue list"), text: $input)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.run)
                .onSubmit { submit(input) }
                .font(OCTheme.mono(12))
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
                .disabled(isRunning || selectedHost == nil)
                .accessibilityLabel(model.t("Comando de Git", "Git command"))
                .accessibilityIdentifier("git.cli.input")

            if isRunning {
                ProgressView()
                    .accessibilityIdentifier("git.cli.progress")
            }

            Button {
                submit(input)
            } label: {
                Text(model.t("Ejecutar", "Run"))
                    .frame(minHeight: OCTheme.tapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(OCPrimaryButtonStyle())
            .accessibilityIdentifier("git.cli.run")
            .disabled(
                isRunning
                    || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || selectedHost == nil
            )
        }
    }

    // MARK: - Model helpers

    private var selectedHost: GitHost? {
        if let id = selectedHostID, let host = model.gitHosts.first(where: { $0.id == id }) {
            return host
        }
        if let active = model.activeGitHostID, let host = model.gitHosts.first(where: { $0.id == active }) {
            return host
        }
        return model.gitHosts.first
    }

    private func syncSelectedHost() {
        if let id = selectedHostID, model.gitHosts.contains(where: { $0.id == id }) {
            return
        }
        if let requested = model.gitConsoleHostID, model.gitHosts.contains(where: { $0.id == requested }) {
            selectedHostID = requested
        } else if let active = model.activeGitHostID, model.gitHosts.contains(where: { $0.id == active }) {
            selectedHostID = active
        } else {
            selectedHostID = model.gitHosts.first?.id
        }
    }

    private func resolvedHost(for command: String, hosts: [GitHost], active: GitHost) -> GitHost {
        if case .success(let invocation) = GitCLIParser.parse(
            line: command,
            hosts: hosts,
            activeHostID: active.id
        ),
        let resolved = invocation.host {
            return resolved
        }
        return active
    }

    private func submit(_ raw: String) {
        let command = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !command.isEmpty, !isRunning else { return }
        input = ""

        if command == "clear" {
            lines.removeAll()
            return
        }

        history = GitCLIHistory.record(command, into: history)
        GitCLIHistory.save(history)

        if command == "help" {
            lines.append(contentsOf: GitOutputFormatter.help(nil))
            return
        }

        guard let host = selectedHost else { return }
        lines.append(GitOutputLine(style: .muted, text: "› " + command))
        isRunning = true

        let hosts = model.gitHosts
        let tokens = model.gitTokens(for: hosts)
        let targetHost = resolvedHost(for: command, hosts: hosts, active: host)
        let transport = model.gitTransport(for: targetHost)

        Task {
            let executor = GitCLIExecutor(transport: transport)
            let result = await executor.execute(
                line: command,
                hosts: hosts,
                activeHostID: host.id,
                tokenProvider: { tokens[$0.id] ?? "" }
            )
            lines.append(contentsOf: result.lines)
            isRunning = false
        }
    }
}

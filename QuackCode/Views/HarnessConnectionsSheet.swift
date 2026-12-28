import SwiftUI

private struct HarnessCheckKey: Equatable {
    let kind: HarnessKind
    let host: String
    let port: Int
    let username: String
    let directory: String
    let command: String
    let modelText: String
    let isDemo: Bool
    let password: String
}

struct HarnessConnectionRow: View {
    @EnvironmentObject private var model: AppModel
    let connection: HarnessConnection
    let result: HarnessCheckResult?
    let error: HarnessRunError?
    var onForget: (() -> Void)? = nil
    var onOpen: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 10) {
            if let onOpen {
                Button {
                    onOpen()
                } label: {
                    infoContent
                }
                .buttonStyle(.plain)
            } else {
                infoContent
            }
            Spacer(minLength: 0)
            if onForget != nil {
                forgetButton
            }
        }
        .frame(minHeight: OCTheme.tapTarget)
        .contentShape(Rectangle())
    }

    private var infoContent: some View {
        HStack(spacing: 10) {
            Image(systemName: "hammer")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(OCTheme.accent)
                .frame(width: 16)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(connection.displayName)
                    .font(OCTheme.mono(12, weight: .medium))
                    .foregroundStyle(OCTheme.textBright)
                    .lineLimit(1)

                Text("\(connection.kind.displayName) · \(hostText)")
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.textMuted)
                    .lineLimit(1)

                Text(connection.directory)
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.textMuted)
                    .lineLimit(1)

                HStack(spacing: 4) {
                    statusIcon
                    Text(statusText)
                        .font(OCTheme.mono(10))
                        .foregroundStyle(statusColor)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rowAccessibilityLabel)
    }

    @ViewBuilder
    private var statusIcon: some View {
        if statusErrorText != nil {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(OCTheme.amber)
                .accessibilityHidden(true)
        } else if statusVersion != nil {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(OCTheme.green)
                .accessibilityHidden(true)
        } else {
            Image(systemName: "circle")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(OCTheme.textMuted)
                .accessibilityHidden(true)
        }
    }

    private var forgetButton: some View {
        Button {
            onForget?()
        } label: {
            Image(systemName: "trash")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(OCTheme.textMuted)
                .frame(minWidth: OCTheme.tapTarget, minHeight: OCTheme.tapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.t("Olvidar conexión", "Forget connection"))
    }

    private var hostText: String {
        if connection.isDemo {
            return model.t("Demo", "Demo")
        }
        return connection.sshProfile.displayName
    }

    private var statusErrorText: String? {
        if let error {
            let description = error.errorDescription ?? ""
            return model.t("error: \(description)", "error: \(description)")
        }
        if let failure = result?.failure {
            return failure.message
        }
        return nil
    }

    private var statusVersion: String? {
        if let version = result?.version, !version.isEmpty { return version }
        if let version = connection.lastVersion, !version.isEmpty { return version }
        return nil
    }

    private var statusText: String {
        if let statusErrorText { return statusErrorText }
        if let statusVersion {
            return model.t("versión \(statusVersion)", "version \(statusVersion)")
        }
        return model.t("sin comprobar", "not checked")
    }

    private var statusColor: Color {
        if statusErrorText != nil { return OCTheme.amber }
        if statusVersion != nil { return OCTheme.green }
        return OCTheme.textMuted
    }

    private var rowAccessibilityLabel: String {
        [
            connection.displayName,
            connection.kind.displayName,
            hostText,
            connection.directory,
            statusText
        ].joined(separator: ", ")
    }
}

struct HarnessConnectionsSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var kind: HarnessKind = .claudeCode
    @State private var name = ""
    @State private var host = ""
    @State private var port = "22"
    @State private var username = ""
    @State private var password = ""
    @State private var directory = ""
    @State private var command = HarnessKind.claudeCode.defaultCommand ?? "claude"
    @State private var modelText = ""
    @State private var posture: HarnessPosture = .readOnly
    @State private var isDemo = false
    @State private var formID = UUID()
    @State private var checking = false
    @State private var lastResult: HarnessCheckResult?
    @State private var lastError: HarnessRunError?
    @State private var checkedKey: HarnessCheckKey?
    @State private var pendingForget: HarnessConnection?
    @State private var detailConnection: HarnessConnection?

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
            .navigationTitle(model.t("Arneses CLI", "CLI harnesses"))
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
        .accessibilityIdentifier("harness.connection.sheet")
        .alert(
            model.t("Olvidar conexión", "Forget connection"),
            isPresented: Binding(
                get: { pendingForget != nil },
                set: { if !$0 { pendingForget = nil } }
            )
        ) {
            Button(model.t("Olvidar", "Forget"), role: .destructive) {
                if let pendingForget {
                    model.removeHarnessConnection(id: pendingForget.id)
                }
                pendingForget = nil
            }
            Button(model.t("Cancelar", "Cancel"), role: .cancel) {
                pendingForget = nil
            }
        } message: {
            Text(model.t(
                "Se borrará la conexión y su contraseña del Llavero.",
                "The connection and its password will be removed from the Keychain."
            ))
        }
        .sheet(item: $detailConnection) { connection in
            HarnessConnectionDetailSheet(connectionID: connection.id, onOpenConversation: { detailConnection = nil; dismiss() })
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
        .accessibilityLabel(model.t("Cerrar", "Close"))
    }

    private var savedSection: some View {
        OCFormSection(title: model.t("Conexiones guardadas", "Saved connections")) {
            if model.harnessConnections.isEmpty {
                Text(model.t(
                    "Todavía no hay conexiones CLI guardadas.",
                    "No CLI connections saved yet."
                ))
                .font(OCTheme.mono(10))
                .foregroundStyle(OCTheme.textMuted)
                .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(model.harnessConnections) { connection in
                    HarnessConnectionRow(
                        connection: connection,
                        result: model.harnessCheckResults[connection.id],
                        error: model.harnessErrors[connection.id],
                        onForget: { pendingForget = connection },
                        onOpen: { detailConnection = connection }
                    )
                }
            }
        }
    }

    private var addForm: some View {
        OCFormSection(title: model.t("Añadir conexión", "Add connection")) {
            Picker(model.t("Tipo", "Kind"), selection: $kind) {
                ForEach(HarnessKind.cliKinds, id: \.self) { candidate in
                    Text(candidate.displayName).tag(candidate)
                }
            }
            .pickerStyle(.menu)
            .tint(OCTheme.textPrimary)
            .accessibilityIdentifier("harness.connection.kind")

            OCTextField(
                placeholder: model.t("Nombre (opcional)", "Name (optional)"),
                text: $name
            )
            .accessibilityIdentifier("harness.connection.name")

            Toggle(isOn: $isDemo) {
                Text(model.t("Conexión de ejemplo", "Demo connection"))
                    .font(OCTheme.mono(11))
                    .foregroundStyle(OCTheme.textPrimary)
            }
            .tint(OCTheme.accent)
            .accessibilityIdentifier("harness.connection.demo")

            if isDemo {
                Text(model.t(
                    "La conexión de ejemplo usa /demo y no necesita SSH ni contraseña.",
                    "The demo connection uses /demo and needs no SSH or password."
                ))
                .font(OCTheme.mono(10))
                .foregroundStyle(OCTheme.textMuted)
                .fixedSize(horizontal: false, vertical: true)
            }

            if !isDemo {
                Text(model.t("Host SSH", "SSH host"))
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.textMuted)

                OCTextField(placeholder: "mac.local", text: $host, keyboard: .URL)
                    .accessibilityIdentifier("harness.connection.host")

                Text(model.t("Puerto", "Port"))
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.textMuted)

                OCTextField(placeholder: "22", text: $port, keyboard: .numberPad)
                    .accessibilityIdentifier("harness.connection.port")

                Text(model.t("Usuario", "User"))
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.textMuted)

                OCTextField(
                    placeholder: model.t("usuario", "user"),
                    text: $username
                )
                .accessibilityIdentifier("harness.connection.user")

                Text(model.t("Contraseña", "Password"))
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.textMuted)

                SecureField(model.t("Contraseña SSH", "SSH password"), text: $password)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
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
                    .accessibilityIdentifier("harness.connection.password")

                Text(model.t("Carpeta", "Directory"))
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.textMuted)

                OCTextField(
                    placeholder: model.t("/Users/tu/proyecto", "/Users/you/project"),
                    text: $directory
                )
                .accessibilityIdentifier("harness.connection.directory")

                Text(model.t("Comando", "Command"))
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.textMuted)

                OCTextField(
                    placeholder: kind.defaultCommand ?? "claude",
                    text: $command
                )
                .accessibilityIdentifier("harness.connection.command")

                Text(model.t("Modelo (opcional)", "Model (optional)"))
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.textMuted)

                OCTextField(
                    placeholder: model.t("Modelo (opcional)", "Model (optional)"),
                    text: $modelText
                )
                .accessibilityIdentifier("harness.connection.model")
            }

            Picker(model.t("Permisos", "Permissions"), selection: $posture) {
                ForEach(HarnessPosture.allCases, id: \.self) { candidate in
                    Text(candidate.displayName).tag(candidate)
                }
            }
            .pickerStyle(.menu)
            .tint(OCTheme.textPrimary)
            .accessibilityIdentifier("harness.connection.posture")

            Text(model.t(
                "La contraseña se guarda en el Llavero y la clave del servidor SSH se acepta automáticamente. No se admite autenticación con fichero de clave.",
                "The password is kept in the Keychain and the SSH server's key is accepted automatically. Key-file authentication is not supported."
            ))
            .font(OCTheme.mono(10))
            .foregroundStyle(OCTheme.textMuted)
            .fixedSize(horizontal: false, vertical: true)

            if let validationMessage {
                Text(validationMessage)
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                Button {
                    checkConnection()
                } label: {
                    Text(model.t("Comprobar", "Check"))
                        .contentShape(Rectangle())
                }
                .buttonStyle(OCSecondaryButtonStyle())
                .accessibilityIdentifier("harness.connection.check")
                .disabled(checking || !canCheck)

                if checking {
                    ProgressView()
                }
            }

            if let lastResult, let failure = lastResult.failure {
                Text(failure.message)
                    .font(OCTheme.mono(11))
                    .foregroundStyle(OCTheme.amber)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let lastResult {
                Text(checkSuccessText(lastResult))
                    .font(OCTheme.mono(11))
                    .foregroundStyle(OCTheme.green)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let lastError {
                Text(lastError.errorDescription ?? "")
                    .font(OCTheme.mono(11))
                    .foregroundStyle(OCTheme.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button {
                addConnection()
            } label: {
                Text(model.t("Añadir", "Add"))
                    .contentShape(Rectangle())
            }
            .buttonStyle(OCPrimaryButtonStyle())
            .accessibilityIdentifier("harness.connection.add")
            .disabled(!canAdd)
        }
        .onChange(of: kind) { oldKind, newKind in
            let oldDefault = oldKind.defaultCommand ?? ""
            if command.isEmpty || command == oldDefault {
                command = newKind.defaultCommand ?? ""
            }
            invalidateCheck()
        }
        .onChange(of: host) { _, _ in invalidateCheck() }
        .onChange(of: port) { _, _ in invalidateCheck() }
        .onChange(of: username) { _, _ in invalidateCheck() }
        .onChange(of: password) { _, _ in invalidateCheck() }
        .onChange(of: directory) { _, _ in invalidateCheck() }
        .onChange(of: command) { _, _ in invalidateCheck() }
        .onChange(of: modelText) { _, _ in invalidateCheck() }
        .onChange(of: isDemo) { _, _ in invalidateCheck() }
    }

    private func checkSuccessText(_ result: HarnessCheckResult) -> String {
        let version = result.version ?? "demo"
        let path = result.executablePath ?? ""
        if let mode = result.kind.serverMode {
            return model.t(
                "Comprobado: versión \(version) · \(path) · modo servidor: \(mode.displayName)",
                "Checked: version \(version) · \(path) · server mode: \(mode.displayName)"
            )
        }
        return model.t(
            "Comprobado: versión \(version) · \(path)",
            "Checked: version \(version) · \(path)"
        )
    }

    private var parsedPort: Int? {
        let trimmed = port.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return 22 }
        guard trimmed.allSatisfy({ $0.isASCII && $0.isNumber }),
              let value = Int(trimmed),
              (1...65535).contains(value)
        else {
            return nil
        }
        return value
    }

    private var validation: Result<HarnessConnection, HarnessConnectionError> {
        guard let portValue = parsedPort else { return .failure(.invalidPort) }
        return HarnessConnection.validate(
            name: name,
            kind: kind,
            host: host,
            port: portValue,
            username: username,
            directory: directory,
            command: command,
            model: modelText,
            posture: posture,
            isDemo: isDemo,
            id: formID
        )
    }

    private var currentKey: HarnessCheckKey? {
        guard case .success(let connection) = validation else { return nil }
        return HarnessCheckKey(
            kind: connection.kind,
            host: connection.host,
            port: connection.port,
            username: connection.username,
            directory: connection.directory,
            command: connection.command,
            modelText: connection.model ?? "",
            isDemo: connection.isDemo,
            password: isDemo ? "" : password
        )
    }

    private var canCheck: Bool {
        !checking && currentKey != nil && (isDemo || !password.isEmpty)
    }

    private var canAdd: Bool {
        guard !checking,
              let currentKey,
              let lastResult,
              let checkedKey,
              checkedKey == currentKey,
              case .success(let connection) = validation
        else {
            return false
        }
        return lastResult.failure == nil
            && lastResult.succeeded
            && lastResult.kind == connection.kind
    }

    private var validationMessage: String? {
        guard !isDemo else { return nil }
        let hasInput = !host.isEmpty || !username.isEmpty || !directory.isEmpty || !command.isEmpty
        guard hasInput, case .failure(let error) = validation else { return nil }
        return error.message
    }

    private func checkConnection() {
        guard canCheck,
              case .success(let connection) = validation,
              let key = currentKey
        else {
            return
        }
        let typedPassword = isDemo ? "" : password
        checking = true
        invalidateCheck()

        Task {
            let result = await model.checkHarnessConnection(connection, password: typedPassword)
            checking = false
            switch result {
            case .success(let value):
                guard currentKey == key else {
                    lastResult = nil
                    lastError = nil
                    checkedKey = nil
                    return
                }
                lastResult = value
                lastError = nil
                checkedKey = key
            case .failure(let error):
                lastResult = nil
                lastError = error
                checkedKey = nil
            }
        }
    }

    private func addConnection() {
        guard canAdd,
              case .success(let connection) = validation,
              let check = lastResult
        else {
            return
        }
        let typedPassword = isDemo ? "" : password
        if model.addHarnessConnection(connection, password: typedPassword, check: check) != nil {
            resetForm()
            Haptics.success()
        }
    }

    private func resetForm() {
        kind = .claudeCode
        name = ""
        host = ""
        port = "22"
        username = ""
        password = ""
        directory = ""
        command = HarnessKind.claudeCode.defaultCommand ?? "claude"
        modelText = ""
        posture = .readOnly
        isDemo = false
        formID = UUID()
        invalidateCheck()
    }

    private func invalidateCheck() {
        lastResult = nil
        lastError = nil
        checkedKey = nil
    }
}

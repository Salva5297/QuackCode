import SwiftUI

/// Form to check a GitHub or GitLab host against `/user` and save it with its
/// token in the Keychain.
struct GitHostSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var provider: GitProvider = .github
    @State private var name = ""
    @State private var baseURL = ""
    @State private var token = ""
    @State private var checking = false
    @State private var lastAccount: GitAccount?
    @State private var lastError: GitError?
    @State private var checkedProvider: GitProvider?
    @State private var checkedBaseURL: String?
    @State private var checkedToken: String?

    var body: some View {
        NavigationStack {
            ZStack {
                OCTheme.canvas.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        addForm
                        Spacer(minLength: 24)
                    }
                    .padding(18)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle(model.t("Servidor Git", "Git server"))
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
        .accessibilityIdentifier("git.host.sheet")
    }

    private var addForm: some View {
        OCFormSection(title: model.t("Añadir servidor Git", "Add Git server")) {
            Picker(model.t("Proveedor", "Provider"), selection: $provider) {
                ForEach(GitProvider.allCases, id: \.self) { provider in
                    Text(provider.displayName).tag(provider)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("git.host.provider")

            OCTextField(
                placeholder: model.t("Nombre (opcional)", "Name (optional)"),
                text: $name
            )
            .accessibilityIdentifier("git.host.name")

            Text(model.t("Dirección base", "Base URL"))
                .font(OCTheme.mono(10))
                .foregroundStyle(OCTheme.textMuted)

            OCTextField(
                placeholder: provider == .github ? "github.com" : "gitlab.com",
                text: $baseURL,
                keyboard: .URL
            )
            .accessibilityIdentifier("git.host.baseURL")

            Text(model.t("Token de acceso personal", "Personal access token"))
                .font(OCTheme.mono(10))
                .foregroundStyle(OCTheme.textMuted)

            SecureField(model.t("Token de acceso personal", "Personal access token"), text: $token)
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
                .accessibilityIdentifier("git.host.token")

            if GitTokenSecurity.sendsTokenUnencrypted(baseURL: baseURL, hasToken: !token.isEmpty) {
                Text(model.t(
                    "El token viajará sin cifrar por http://. Usa https:// o una red privada.",
                    "The token will travel unencrypted over http://. Use https:// or a private network."
                ))
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text(model.t(
                "El token se guarda en el Llavero, nunca en claro.",
                "The token is kept in the Keychain, never in clear text."
            ))
                .font(OCTheme.mono(10))
                .foregroundStyle(OCTheme.textMuted)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Button {
                    checkHost()
                } label: {
                    Text(model.t("Comprobar", "Check"))
                        .contentShape(Rectangle())
                }
                .buttonStyle(OCSecondaryButtonStyle())
                .accessibilityIdentifier("git.host.check")
                .disabled(checking)

                if checking {
                    ProgressView()
                }
            }

            if let lastAccount {
                Text(signedInText(lastAccount))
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
                addHost()
            } label: {
                Text(model.t("Añadir", "Add"))
                    .contentShape(Rectangle())
            }
            .buttonStyle(OCPrimaryButtonStyle())
            .accessibilityIdentifier("git.host.add")
            .disabled(!canAdd)

            Button {
                addDemoHost()
            } label: {
                Text(model.t("Probar con servidor de ejemplo", "Try the demo server"))
                    .frame(minHeight: OCTheme.tapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(OCSecondaryButtonStyle())
            .accessibilityIdentifier("git.host.demo")
        }
        .onChange(of: provider) { _, _ in invalidateCheck() }
        .onChange(of: baseURL) { _, _ in invalidateCheck() }
        .onChange(of: token) { _, _ in invalidateCheck() }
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

    private var normalizedBaseURL: String? {
        if case .success(let value) = GitHostURL.validate(baseURL) {
            return value
        }
        return nil
    }

    private var canAdd: Bool {
        guard lastAccount != nil, let normalizedBaseURL else { return false }
        return checkedProvider == provider
            && checkedBaseURL == normalizedBaseURL
            && checkedToken == token
    }

    private func signedInText(_ account: GitAccount) -> String {
        let base = model.t(
            "Conectado como @\(account.login)",
            "Signed in as @\(account.login)"
        )
        if let name = account.name, !name.isEmpty {
            return "\(base) · \(name)"
        }
        return base
    }

    private func checkHost() {
        let selectedProvider = provider
        let tokenValue = token
        let rawBaseURL = baseURL
        let normalized = normalizedBaseURL

        checking = true
        invalidateCheck()

        Task {
            let result = await model.checkGitHost(provider: selectedProvider, baseURL: rawBaseURL, token: tokenValue)
            checking = false
            switch result {
            case .success(let account):
                lastAccount = account
                checkedProvider = selectedProvider
                checkedBaseURL = normalized
                checkedToken = tokenValue
            case .failure(let error):
                lastError = error
            }
        }
    }

    private func addHost() {
        guard let account = lastAccount, canAdd else { return }
        model.addGitHost(
            name: name,
            provider: provider,
            baseURL: baseURL,
            token: token,
            account: account
        )
        name = ""
        baseURL = ""
        token = ""
        provider = .github
        invalidateCheck()
        dismiss()
    }

    private func addDemoHost() {
        model.addDemoGitHost(provider: provider)
        name = ""
        baseURL = ""
        token = ""
        provider = .github
        invalidateCheck()
        dismiss()
    }

    private func invalidateCheck() {
        lastAccount = nil
        lastError = nil
        checkedProvider = nil
        checkedBaseURL = nil
        checkedToken = nil
    }
}

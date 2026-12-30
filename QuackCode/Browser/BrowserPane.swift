import Foundation
import SwiftUI
import WebKit

/// The app's browser: a native WKWebView, with no proxy and no injected
/// credentials. It only loads http/https reachable from the iPhone.
/// The web view of a browser tab. A page only starts loading once the view is
/// in a window, so a tab restored in the background (or whose address was
/// moved when the demo server changed its port) is drawn at once instead of
/// staying blank.
final class BrowserWebView: WKWebView {
    var onWindow: (() -> Void)?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { onWindow?() }
    }
}

@MainActor
final class BrowserModel: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    /// Identity of this browser: the view is made again when the model of a
    /// tab changes (another server's workspace, say), with its own web view.
    let id = UUID()
    @Published var currentURL: String
    @Published var pageTitle: String = ""
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var isLoading = false
    @Published private(set) var failure: Error?
    @Published var address: String
    /// While the user edits the address field, page updates must not replace
    /// the text being typed.
    var isEditingAddress = false

    /// The browser's failure in the app's language. It is written when read
    /// so the text follows a change of language.
    var errorText: String? {
        failure.map { ErrorText.localized($0) }
    }

    let webView: BrowserWebView
    /// The page waiting to load until the web view is in a window.
    private var pendingURL: URL?

    init(url: String) {
        self.currentURL = url
        self.address = url

        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        self.webView = BrowserWebView(frame: .zero, configuration: configuration)

        super.init()

        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.onWindow = { [weak self] in
            self?.webViewDidAppear()
        }

        if let url = BrowserURL.normalize(url) {
            load(url)
        } else {
            failure = MessageError(
                spanish: "La dirección no es válida. Usa http:// o https://.",
                english: "The address is not valid. Use http:// or https://."
            )
        }
    }

    /// The web view came into a window: a page that was waiting for it is
    /// loaded now, so it is drawn the first time the tab is seen.
    private func webViewDidAppear() {
        guard let url = pendingURL else { return }
        pendingURL = nil
        failure = nil
        webView.load(URLRequest(url: url))
    }

    func submitAddress() {
        isEditingAddress = false
        guard let url = BrowserURL.normalize(address) else {
            failure = MessageError(
                spanish: "La dirección no es válida. Usa http:// o https://.",
                english: "The address is not valid. Use http:// or https://."
            )
            return
        }
        load(url)
    }

    func load(_ url: URL) {
        failure = nil
        currentURL = url.absoluteString
        address = url.absoluteString

        guard webView.window != nil else {
            pendingURL = url
            return
        }
        pendingURL = nil
        webView.load(URLRequest(url: url))
    }

    func goBack() {
        guard webView.canGoBack else { return }
        webView.goBack()
    }

    func goForward() {
        guard webView.canGoForward else { return }
        webView.goForward()
    }

    func reload() {
        if webView.isLoading {
            pendingURL = nil
            webView.stopLoading()
            isLoading = false
        } else if webView.url != nil {
            webView.reload()
        } else if let url = BrowserURL.normalize(currentURL) {
            load(url)
        }
    }

    private func syncFromWebView() {
        if let url = webView.url?.absoluteString, !url.isEmpty, url != "about:blank" {
            currentURL = url
            if !isEditingAddress {
                address = url
            }
        }
        if let title = webView.title, !title.isEmpty {
            pageTitle = title
        }
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
        isLoading = webView.isLoading
    }

    // MARK: - WKNavigationDelegate

    private func isWebURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https"
    }

    private func isCancellation(_ error: Error) -> Bool {
        (error as? URLError)?.code == .cancelled
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }

        decisionHandler(isWebURL(url) ? .allow : .cancel)
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        // target="_blank" and window.open were dropped without a UI delegate:
        // load them in this same browser tab so navigation never gets stuck.
        if navigationAction.targetFrame == nil,
           let url = navigationAction.request.url,
           isWebURL(url) {
            webView.load(navigationAction.request)
        }
        return nil
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        isLoading = true
        failure = nil
        syncFromWebView()
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        syncFromWebView()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        failure = nil
        syncFromWebView()
        isLoading = false
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        guard !isCancellation(error) else {
            syncFromWebView()
            return
        }
        isLoading = false
        failure = error
        syncFromWebView()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        guard !isCancellation(error) else {
            syncFromWebView()
            return
        }
        isLoading = false
        failure = error
        syncFromWebView()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        isLoading = false
        failure = MessageError(
            spanish: "El navegador se cerró por falta de memoria. Recarga la página.",
            english: "The browser closed for lack of memory. Reload the page."
        )
    }
}

struct BrowserPane: View {
    /// Observed so a change of language redraws the browser's error too.
    @EnvironmentObject private var app: AppModel
    @ObservedObject var browser: BrowserModel
    let onLocationChange: (String, String) -> Void
    @FocusState private var addressFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            // The model's identity is the view's: when a tab gets another
            // browser (switching server or restarting the demo), a new web
            // view is installed instead of keeping the old one.
            BrowserWebViewContainer(webView: browser.webView)
                .id(browser.id)

            if let error = browser.errorText {
                Text(error)
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.amber)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(OCTheme.canvas)
            }
        }
        .background(OCTheme.canvas)
        // A page loaded from the cache can finish before the view appears:
        // the title is also sent once here so the tab is not left generic.
        .onAppear {
            onLocationChange(browser.currentURL, browser.pageTitle)
        }
        .onChange(of: browser.currentURL) { _, newValue in
            onLocationChange(newValue, browser.pageTitle)
            if addressFocused { addressFocused = false }
        }
        .onChange(of: browser.pageTitle) { _, newValue in
            onLocationChange(browser.currentURL, newValue)
        }
        .onChange(of: addressFocused) { _, focused in
            browser.isEditingAddress = focused
        }
    }

    private var toolbar: some View {
        HStack(spacing: 5) {
            Button { browser.goBack() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 10, weight: .semibold))
            }
            .buttonStyle(OCGhostButtonStyle())
            .disabled(!browser.canGoBack)
            .opacity(browser.canGoBack ? 1 : 0.4)
            .accessibilityLabel(app.t("Atrás", "Back"))

            Button { browser.goForward() } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
            }
            .buttonStyle(OCGhostButtonStyle())
            .disabled(!browser.canGoForward)
            .opacity(browser.canGoForward ? 1 : 0.4)
            .accessibilityLabel(app.t("Adelante", "Forward"))

            Button { browser.reload() } label: {
                Image(systemName: browser.isLoading ? "xmark" : "arrow.clockwise")
                    .font(.system(size: 10, weight: .semibold))
            }
            .buttonStyle(OCGhostButtonStyle())
            .accessibilityLabel(
                browser.isLoading
                    ? app.t("Detener", "Stop")
                    : app.t("Recargar", "Reload")
            )

            TextField("http://0.0.0.0:3000", text: $browser.address)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .textFieldStyle(.plain)
                .font(OCTheme.mono(11))
                .foregroundStyle(OCTheme.textPrimary)
                .padding(.leading, 8)
                .padding(.trailing, addressFocused && !browser.address.isEmpty ? 30 : 8)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                        .fill(OCTheme.surfaceRaised)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                        .stroke(
                            addressFocused
                                ? OCTheme.accent.opacity(0.85)
                                : OCTheme.borderSoft,
                            lineWidth: 1
                        )
                )
                .overlay(alignment: .trailing) {
                    if addressFocused, !browser.address.isEmpty {
                        Button {
                            browser.address = ""
                            addressFocused = true
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(OCTheme.textMuted)
                        }
                        .buttonStyle(.plain)
                        .frame(width: 28, height: 30)
                        .contentShape(Rectangle())
                        .padding(.trailing, 2)
                        .accessibilityLabel(app.t("Borrar dirección", "Clear address"))
                    }
                }
                .focused($addressFocused)
                .submitLabel(.go)
                .onSubmit { browser.submitAddress() }
                .accessibilityLabel(app.t("Dirección", "Address"))

            Button { browser.submitAddress() } label: {
                Image(systemName: "arrow.right")
                    .font(.system(size: 10, weight: .semibold))
            }
            .buttonStyle(OCGhostButtonStyle())
            .accessibilityLabel(app.t("Ir", "Go"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(OCTheme.canvas)
        .overlay(alignment: .bottom) { OCDivider() }
    }
}

struct BrowserWebViewContainer: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView {
        webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Redeems an OpenCode connect link
/// (`https://…/auth/connect/<code>`) for the server's session cookie.
///
/// The link is single-use and expires in five minutes. It is redeemed with the
/// shared session, so the cookie ends up in `HTTPCookieStorage.shared` and is
/// sent by both the app's HTTP requests and its WebSockets.
enum PairingHandshake {
    enum Failure: LocalizedError {
        case missingCode
        case expired
        case rejected(Int)
        case unreachable(Error)

        var errorDescription: String? {
            switch self {
            case .missingCode:
                return L(
                    "El enlace no lleva el código de conexión. Copia el enlace entero, con lo que viene después de /auth/connect/.",
                    "The link has no connect code. Copy the whole link, with what comes after /auth/connect/."
                )
            case .expired:
                return L(
                    "El código de conexión ha caducado o no es válido. Genera otro con «make v2-pair» y ábrelo al momento.",
                    "The connect code has expired or is not valid. Generate another with “make v2-pair” and open it right away."
                )
            case .rejected(let status):
                return L("El servidor rechazó la conexión (\(status)).", "The server refused the connection (\(status)).")
            case .unreachable(let error):
                let detail = ErrorText.localized(error)
                return L(
                    "No se pudo canjear el enlace: \(detail)",
                    "The link could not be redeemed: \(detail)"
                )
            }
        }
    }

    /// Redeems the link and leaves the cookie saved. Throws `Failure` if the
    /// code is not valid or the server does not answer.
    static func redeem(_ raw: String) async throws {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)

        guard let url = URL(string: text),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https"
        else {
            throw Failure.missingCode
        }

        guard hasCode(url) else {
            throw Failure.missingCode
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 30
        request.setValue("text/html,application/xhtml+xml,application/json;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) OpenCode/1.0", forHTTPHeaderField: "User-Agent")

        let response: URLResponse
        do {
            (_, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw Failure.unreachable(error)
        }

        guard let http = response as? HTTPURLResponse else {
            throw Failure.unreachable(URLError(.badServerResponse))
        }

        switch http.statusCode {
        case 200..<400:
            // The server set the session cookie in the response (or after its
            // redirects) and it stays in the shared store.
            return
        case 401, 403:
            throw Failure.expired
        case 404:
            throw Failure.missingCode
        default:
            throw Failure.rejected(http.statusCode)
        }
    }

    /// The link must carry at least one segment after `/auth/connect/`.
    static func hasCode(_ url: URL) -> Bool {
        let segments = url.path.split(separator: "/").filter { !$0.isEmpty }
        guard segments.count >= 3,
              segments[0].lowercased() == "auth",
              segments[1].lowercased() == "connect"
        else {
            return false
        }
        return true
    }

    /// Removes the session cookies saved for a server when it is forgotten.
    /// `HTTPCookieStorage.shared` is where `/auth/connect/<code>` leaves the
    /// cookie the HTTP requests and WebSockets use later, so forgetting the
    /// server has to remove it too instead of leaving it behind.
    static func clearSessionCookies(for baseURL: URL) {
        guard let host = baseURL.host?.lowercased(), !host.isEmpty else { return }

        let storage = HTTPCookieStorage.shared
        for cookie in storage.cookies ?? [] where matches(cookie: cookie, host: host) {
            storage.deleteCookie(cookie)
        }
        for cookie in storage.cookies(for: baseURL) ?? [] {
            storage.deleteCookie(cookie)
        }
    }

    private static func matches(cookie: HTTPCookie, host: String) -> Bool {
        let domain = cookie.domain
            .lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard !domain.isEmpty else { return false }
        return host == domain || host.hasSuffix("." + domain)
    }
}

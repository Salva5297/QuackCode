import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A failed request's message in the app's language. `URLError` gives its
/// text in the iPhone's language, not the app's: when the app is in English on
/// a Spanish iPhone, the banner said "No se ha podido establecer conexión…".
/// The common network errors are translated here; the app's own errors already
/// carry both languages.
enum ErrorText {
    static func localized(_ error: Error) -> String {
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet:
                return L("Sin conexión a internet.", "No internet connection.")
            case .cannotConnectToHost:
                return L("No se pudo conectar con el servidor.", "Could not connect to the server.")
            case .cannotFindHost, .dnsLookupFailed:
                return L("No se encontró el servidor.", "The server was not found.")
            case .timedOut:
                return L(
                    "El servidor tardó demasiado en responder.",
                    "The server took too long to respond."
                )
            case .networkConnectionLost:
                return L("Se perdió la conexión.", "The connection was lost.")
            case .cancelled:
                return L("La petición se canceló.", "The request was cancelled.")
            case .badServerResponse:
                return L(
                    "Sin respuesta HTTP del servidor.",
                    "No HTTP response from the server."
                )
            case .badURL, .unsupportedURL:
                return L("La dirección no es válida.", "The address is not valid.")
            case .internationalRoamingOff, .dataNotAllowed, .callIsActive:
                return L("Sin conexión a internet.", "No internet connection.")
            case .secureConnectionFailed, .serverCertificateUntrusted,
                 .serverCertificateHasBadDate, .serverCertificateNotYetValid,
                 .serverCertificateHasUnknownRoot, .clientCertificateRejected:
                return L(
                    "La conexión segura con el servidor falló.",
                    "The secure connection to the server failed."
                )
            default:
                break
            }
        }

        if let decoding = error as? DecodingError {
            _ = decoding
            return L(
                "El servidor devolvió una respuesta inesperada.",
                "The server returned an unexpected response."
            )
        }

        return error.localizedDescription
    }
}

/// A failure the app itself writes, with its sentence in both languages.
///
/// Keeping the two sentences instead of the one in force lets the failure be
/// stored and said again when the app's language changes.
struct MessageError: LocalizedError {
    let spanish: String
    let english: String

    var errorDescription: String? { L(spanish, english) }
}

import Foundation

enum BrowserURL {
    static func normalize(_ raw: String) -> URL? {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !value.contains(" ") else { return nil }

        // `ftp://…`, `file://…` and the like cannot be browsed from here.
        if let scheme = AddressText.schemePrefix(value), !AddressText.isWebScheme(scheme) {
            return nil
        }

        let lowered = value.lowercased()
        if !lowered.hasPrefix("http://") && !lowered.hasPrefix("https://") {
            value = "http://" + value
        }

        guard let url = URL(string: value),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host,
              !host.isEmpty
        else {
            return nil
        }

        return url
    }

    /// `true` when both addresses share scheme, host and port. It is used to
    /// find the browser tab opened for the server's settings even after the
    /// page navigated to another path inside it.
    static func sameOrigin(_ first: URL, _ second: URL) -> Bool {
        guard let firstScheme = first.scheme?.lowercased(),
              let secondScheme = second.scheme?.lowercased(),
              firstScheme == secondScheme,
              let firstHost = first.host?.lowercased(),
              let secondHost = second.host?.lowercased(),
              firstHost == secondHost,
              let firstPort = normalizedPort(first, scheme: firstScheme),
              let secondPort = normalizedPort(second, scheme: secondScheme)
        else {
            return false
        }
        return firstPort == secondPort
    }

    private static func normalizedPort(_ url: URL, scheme: String) -> Int? {
        if let port = url.port { return port }
        switch scheme {
        case "http":
            return 80
        case "https":
            return 443
        default:
            return nil
        }
    }
}

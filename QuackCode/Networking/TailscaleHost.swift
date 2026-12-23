import Foundation

/// An address or a host reached through the Tailscale VPN. Its WireGuard
/// tunnel encrypts the connection, so a plain HTTP key, password or token does
/// not travel in the clear.
enum TailscaleHost {
    /// IPv4 address in the CGNAT range 100.64.0.0/10 or a Tailscale IPv6 one
    /// (the prefix fd7a:115c:a1e0::/48).
    static func isAddress(_ address: String) -> Bool {
        let value = address.lowercased()
        if value.hasPrefix("fd7a:115c:a1e0:") {
            return true
        }

        let octets = value.split(separator: ".")
        guard octets.count == 4,
              octets[0] == "100",
              let second = Int(octets[1])
        else {
            return false
        }

        return (64...127).contains(second)
    }

    /// A Tailscale address or a MagicDNS name (`machine.tailnet.ts.net`).
    static func isHost(_ host: String) -> Bool {
        let value = host.lowercased()
        return value.hasSuffix(".ts.net") || isAddress(value)
    }

    /// A normalized URL whose host is reached through the Tailscale VPN.
    static func isURL(_ url: URL?) -> Bool {
        guard let host = url?.host, !host.isEmpty else { return false }
        return isHost(host)
    }
}

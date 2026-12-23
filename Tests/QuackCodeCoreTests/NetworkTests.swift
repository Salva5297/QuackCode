import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import QuackCodeCore

final class EventRouterTests: XCTestCase {
    func testSessionIDShapes() {
        let cases: [(String, String)] = [
            (#"{"sessionID":"ses_1"}"#, "ses_1"),
            (#"{"data":{"sessionID":"ses_2"}}"#, "ses_2"),
            (#"{"data":{"session":{"id":"ses_3"}}}"#, "ses_3"),
            (#"{"data":{"info":{"id":"ses_4"}}}"#, "ses_4"),
            (#"{"data":{"session":{"info":{"id":"ses_5"}}}}"#, "ses_5"),
            (#"{"properties":{"sessionID":"ses_6"}}"#, "ses_6")
        ]

        for (json, expected) in cases {
            XCTAssertEqual(EventRouter.sessionID(in: Fixture.json(json)), expected, "para \(json)")
        }
    }

    func testSessionIDAbsent() {
        XCTAssertNil(EventRouter.sessionID(in: Fixture.json(#"{"data":{}}"#)))
        XCTAssertNil(EventRouter.sessionID(in: Fixture.json("[1,2]")))
    }

    func testParentIDShapes() {
        XCTAssertEqual(
            EventRouter.parentID(in: Fixture.json(#"{"data":{"parentID":"ses_p1"}}"#)),
            "ses_p1"
        )
        XCTAssertEqual(
            EventRouter.parentID(in: Fixture.json(#"{"parentID":"ses_p2"}"#)),
            "ses_p2"
        )
        XCTAssertEqual(
            EventRouter.parentID(in: Fixture.json(#"{"data":{"session":{"parentID":"ses_p3"}}}"#)),
            "ses_p3"
        )
        XCTAssertNil(EventRouter.parentID(in: Fixture.json(#"{"data":{}}"#)))
    }

    func testPtyIDShapes() {
        XCTAssertEqual(EventRouter.ptyID(in: Fixture.json(#"{"ptyID":"pty_1"}"#)), "pty_1")
        XCTAssertEqual(EventRouter.ptyID(in: Fixture.json(#"{"data":{"ptyID":"pty_2"}}"#)), "pty_2")
        XCTAssertEqual(EventRouter.ptyID(in: Fixture.json(#"{"data":{"pty":{"id":"pty_3"}}}"#)), "pty_3")
        XCTAssertEqual(EventRouter.ptyID(in: Fixture.json(#"{"data":{"info":{"id":"pty_4"}}}"#)), "pty_4")
        XCTAssertNil(EventRouter.ptyID(in: Fixture.json(#"{"data":{}}"#)))
    }

    func testServerEventParsing() throws {
        let event = try XCTUnwrap(ServerEvent(json: #"{"type":"session.idle","data":{"sessionID":"ses_9"}}"#))
        XCTAssertEqual(event.type, "session.idle")
        XCTAssertEqual(event.sessionID, "ses_9")
        XCTAssertEqual(event.payload["type"]?.stringValue, "session.idle")
    }

    func testServerEventRejectsBadInput() {
        XCTAssertNil(ServerEvent(json: "no es json"))
        XCTAssertNil(ServerEvent(json: #"{"data":{}}"#))
    }
}

final class BrowserURLTests: XCTestCase {
    func testAddsHTTPScheme() {
        XCTAssertEqual(BrowserURL.normalize("0.0.0.0:3000")?.absoluteString, "http://0.0.0.0:3000")
        XCTAssertEqual(BrowserURL.normalize("localhost:3000")?.absoluteString, "http://localhost:3000")
        XCTAssertEqual(BrowserURL.normalize("  mac.local  ")?.absoluteString, "http://mac.local")
    }

    func testKeepsHTTPSScheme() {
        let url = BrowserURL.normalize("https://mac.ts.net/login")
        XCTAssertEqual(url?.scheme, "https")
        XCTAssertEqual(url?.host, "mac.ts.net")
        XCTAssertEqual(url?.path, "/login")
    }

    func testKeepsHTTPForAnyHostAndPort() {
        // Web pages can call HTTP services, not only HTTPS or local addresses.
        let url = BrowserURL.normalize("http://api.example.com:8080/v1/health")
        XCTAssertEqual(url?.scheme, "http")
        XCTAssertEqual(url?.host, "api.example.com")
        XCTAssertEqual(url?.port, 8080)
        XCTAssertEqual(url?.path, "/v1/health")
    }

    func testKeepsQueryAndPath() {
        XCTAssertEqual(
            BrowserURL.normalize("0.0.0.0:3000/path?x=1")?.absoluteString,
            "http://0.0.0.0:3000/path?x=1"
        )
    }

    func testRejectsNonWebSchemes() {
        XCTAssertNil(BrowserURL.normalize("ftp://0.0.0.0"))
        XCTAssertNil(BrowserURL.normalize("file:///etc/passwd"))
    }

    func testRejectsEmptyAndSpacedInput() {
        XCTAssertNil(BrowserURL.normalize(""))
        XCTAssertNil(BrowserURL.normalize("   "))
        XCTAssertNil(BrowserURL.normalize("dos palabras"))
    }

    func testSameOriginFindsTheServersSettingsTab() throws {
        let base = try XCTUnwrap(URL(string: "https://mac.ts.net"))
        XCTAssertTrue(
            BrowserURL.sameOrigin(base, try XCTUnwrap(URL(string: "https://MAC.ts.net/settings/models?tab=1")))
        )
        XCTAssertTrue(
            BrowserURL.sameOrigin(
                try XCTUnwrap(URL(string: "http://0.0.0.0:4096/")),
                try XCTUnwrap(URL(string: "http://0.0.0.0:4096/settings"))
            )
        )
        XCTAssertTrue(
            BrowserURL.sameOrigin(
                try XCTUnwrap(URL(string: "https://mac.ts.net:443/settings")),
                try XCTUnwrap(URL(string: "https://mac.ts.net"))
            )
        )
        XCTAssertFalse(
            BrowserURL.sameOrigin(base, try XCTUnwrap(URL(string: "http://mac.ts.net")))
        )
        XCTAssertFalse(
            BrowserURL.sameOrigin(base, try XCTUnwrap(URL(string: "https://mac.ts.net:8443")))
        )
        XCTAssertFalse(
            BrowserURL.sameOrigin(base, try XCTUnwrap(URL(string: "https://other.ts.net")))
        )
    }
}

final class AddressTextTests: XCTestCase {
    func testSchemePrefix() {
        XCTAssertEqual(AddressText.schemePrefix("ftp://10.0.0.2"), "ftp")
        XCTAssertEqual(AddressText.schemePrefix("HTTP://x"), "http")
        XCTAssertEqual(AddressText.schemePrefix("a+b-c.d://x"), "a+b-c.d")
        XCTAssertNil(AddressText.schemePrefix("localhost:3000"))
        XCTAssertNil(AddressText.schemePrefix("mailto:ana@mac.local"))
        XCTAssertNil(AddressText.schemePrefix(""))
    }

    func testWebScheme() {
        XCTAssertTrue(AddressText.isWebScheme("http"))
        XCTAssertTrue(AddressText.isWebScheme("https"))
        XCTAssertFalse(AddressText.isWebScheme("ftp"))
        XCTAssertFalse(AddressText.isWebScheme(""))
    }
}

final class TailscaleHostTests: XCTestCase {
    func testAddressRanges() {
        XCTAssertTrue(TailscaleHost.isAddress("100.64.0.1"))
        XCTAssertTrue(TailscaleHost.isAddress("100.117.3.125"))
        XCTAssertTrue(TailscaleHost.isAddress("100.127.255.254"))
        XCTAssertFalse(TailscaleHost.isAddress("100.128.0.1"))
        XCTAssertFalse(TailscaleHost.isAddress("100.63.0.1"))
        XCTAssertFalse(TailscaleHost.isAddress("192.168.1.198"))
        XCTAssertFalse(TailscaleHost.isAddress("0.0.0.0"))
        XCTAssertTrue(TailscaleHost.isAddress("fd7a:115c:a1e0::1"))
        XCTAssertFalse(TailscaleHost.isAddress("fd00::1"))
    }

    func testMagicDNSHostsAndURLs() {
        XCTAssertTrue(TailscaleHost.isHost("spark-d645.tail1c8043.ts.net"))
        XCTAssertTrue(TailscaleHost.isHost("SPARK-D645.TAIL1C8043.TS.NET"))
        XCTAssertTrue(TailscaleHost.isHost("100.117.3.125"))
        XCTAssertFalse(TailscaleHost.isHost("mac.local"))
        XCTAssertFalse(TailscaleHost.isHost("192.168.1.198"))
        XCTAssertTrue(
            TailscaleHost.isURL(URL(string: "http://spark-d645.tail1c8043.ts.net:8000"))
        )
        XCTAssertTrue(TailscaleHost.isURL(URL(string: "http://100.117.3.125:8000/v1")))
        XCTAssertFalse(TailscaleHost.isURL(URL(string: "http://192.168.1.198:8000")))
        XCTAssertFalse(TailscaleHost.isURL(nil))
    }
}

#if canImport(Darwin)
final class TailscaleStatusTests: XCTestCase {
    func testIPv4Range() {
        XCTAssertTrue(TailscaleStatus.isTailscaleAddress("100.64.0.1"))
        XCTAssertTrue(TailscaleStatus.isTailscaleAddress("100.101.102.103"))
        XCTAssertTrue(TailscaleStatus.isTailscaleAddress("100.127.255.254"))
        XCTAssertFalse(TailscaleStatus.isTailscaleAddress("100.128.0.1"))
        XCTAssertFalse(TailscaleStatus.isTailscaleAddress("100.63.0.1"))
        XCTAssertFalse(TailscaleStatus.isTailscaleAddress("0.0.0.0"))
        XCTAssertFalse(TailscaleStatus.isTailscaleAddress("1.2.3"))
    }

    func testIPv6Prefix() {
        XCTAssertTrue(TailscaleStatus.isTailscaleAddress("fd7a:115c:a1e0::1"))
        XCTAssertFalse(TailscaleStatus.isTailscaleAddress("fd00::1"))
    }

    func testMagicDNSHosts() {
        XCTAssertTrue(TailscaleStatus.isTailscaleHost("mac.tailnet.ts.net"))
        XCTAssertTrue(TailscaleStatus.isTailscaleHost("MAC.TAILNET.TS.NET"))
        XCTAssertTrue(TailscaleStatus.isTailscaleHost("100.64.0.1"))
        XCTAssertFalse(TailscaleStatus.isTailscaleHost("mac.local"))
        XCTAssertFalse(TailscaleStatus.isTailscaleHost("0.0.0.0"))
    }

    func testCurrentReportIsConsistent() {
        // Without a VPN, the report says "not connected" and does not invent an address.
        let report = TailscaleStatus.current()
        if !report.connected {
            XCTAssertNil(report.address)
        }
    }
}
#endif

final class PairingHandshakeTests: XCTestCase {
    func testHasCode() throws {
        XCTAssertTrue(PairingHandshake.hasCode(
            try XCTUnwrap(URL(string: "https://mac.ts.net/auth/connect/abc123"))
        ))
        XCTAssertTrue(PairingHandshake.hasCode(
            try XCTUnwrap(URL(string: "https://mac.ts.net/AUTH/CONNECT/abc123"))
        ))
        XCTAssertFalse(PairingHandshake.hasCode(
            try XCTUnwrap(URL(string: "https://mac.ts.net/auth/connect/"))
        ))
        XCTAssertFalse(PairingHandshake.hasCode(
            try XCTUnwrap(URL(string: "https://mac.ts.net/health"))
        ))
        XCTAssertFalse(PairingHandshake.hasCode(
            try XCTUnwrap(URL(string: "https://mac.ts.net/auth/other/abc"))
        ))
    }

    func testFailureMessages() {
        let messages = [
            PairingHandshake.Failure.missingCode,
            .expired,
            .rejected(500),
            .unreachable(URLError(.cannotConnectToHost))
        ]

        for failure in messages {
            XCTAssertFalse(failure.errorDescription?.isEmpty ?? true)
        }

        XCTAssertTrue(
            PairingHandshake.Failure.rejected(500).errorDescription?.contains("500") ?? false
        )
    }
}

final class OpenCodeClientTests: XCTestCase {
    private func client(
        _ baseURL: String = "http://127.0.0.1:4096",
        username: String = "opencode",
        password: String = ""
    ) throws -> OpenCodeClient {
        let settings = ConnectionSettings(baseURL: baseURL, username: username)
        return try XCTUnwrap(OpenCodeClient(settings: settings, password: password))
    }

    func testInitRejectsInvalidURL() {
        XCTAssertNil(OpenCodeClient(settings: ConnectionSettings(baseURL: "ftp://x"), password: ""))
        XCTAssertNil(OpenCodeClient(settings: ConnectionSettings(baseURL: ""), password: ""))
    }

    func testInitDefaultsUsernameAndNormalizesURL() throws {
        let empty = try client(username: "   ")
        XCTAssertEqual(empty.username, "opencode")

        let trailing = try client("http://10.0.0.2:4096/")
        XCTAssertEqual(trailing.baseURL.absoluteString, "http://10.0.0.2:4096")
    }

    func testActiveSessionIDsShapes() {
        let running = Fixture.json("""
        {"data":{"ses_1":{"type":"running"},"ses_2":{"type":"running"},"ses_3":{"type":"idle"}}}
        """)
        XCTAssertEqual(OpenCodeClient.activeSessionIDs(from: running), ["ses_1", "ses_2"])

        let list = Fixture.json("""
        {"data":[{"id":"ses_4"},{"id":"ses_5"}]}
        """)
        XCTAssertEqual(OpenCodeClient.activeSessionIDs(from: list), ["ses_4", "ses_5"])

        let plain = Fixture.json(#"{"sessions":["ses_6"]}"#)
        XCTAssertEqual(OpenCodeClient.activeSessionIDs(from: plain), ["ses_6"])
        XCTAssertEqual(OpenCodeClient.activeSessionIDs(from: Fixture.json("{}")), [])
    }

    func testEventStreamRequest() throws {
        let request = try XCTUnwrap(try client(password: "secreto").eventStreamRequest(types: ["session", "pty"]))

        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "text/event-stream")

        let components = try XCTUnwrap(URLComponents(url: try XCTUnwrap(request.url), resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.path, "/api/event")
        XCTAssertEqual(
            components.queryItems?.map(\.name),
            ["types", "types"]
        )
        XCTAssertEqual(
            components.queryItems?.compactMap(\.value),
            ["session", "pty"]
        )

        let expected = Data("opencode:secreto".utf8).base64EncodedString()
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Basic \(expected)")
    }

    func testRequestWithoutPasswordHasNoAuthorizationHeader() throws {
        let request = try XCTUnwrap(try client().eventStreamRequest(types: []))
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
    }

    func testPtySocketRequestIsWebSocket() throws {
        let request = try XCTUnwrap(
            try client().ptySocketRequest(id: "pty_1", directory: "/tmp", cursor: 5, ticket: "abc")
        )
        let url = try XCTUnwrap(request.url)

        XCTAssertEqual(url.scheme, "ws")
        XCTAssertEqual(url.path, "/api/pty/pty_1/connect")

        let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        let values = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(values["location[directory]"], "/tmp")
        XCTAssertEqual(values["cursor"], "5")
        XCTAssertEqual(values["ticket"], "abc")
    }

    func testPtySocketRequestWithoutOptionalParameters() throws {
        let request = try XCTUnwrap(
            try client().ptySocketRequest(id: "pty_2", directory: "", cursor: nil)
        )
        let url = try XCTUnwrap(request.url)

        XCTAssertEqual(url.path, "/api/pty/pty_2/connect")
        XCTAssertNil(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
    }

    func testSecureServerUsesWSS() throws {
        let request = try XCTUnwrap(
            try client("https://mac.ts.net").ptySocketRequest(id: "pty_1", directory: "", cursor: nil)
        )
        XCTAssertEqual(request.url?.scheme, "wss")
    }

    func testPersistentPtySocketRequest() throws {
        let request = try XCTUnwrap(
            try client().persistentPTYSocketRequest(id: "pty_persistent_1", cursor: 12, ticket: "t")
        )
        let url = try XCTUnwrap(request.url)

        XCTAssertEqual(url.scheme, "ws")
        XCTAssertEqual(url.path, "/api/experimental/persistent-pty/pty_persistent_1/connect")

        let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        let values = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(values["cursor"], "12")
        XCTAssertEqual(values["ticket"], "t")
        XCTAssertNil(values["location[directory]"])
    }

    func testPersistentPtyCreatePayloadUsesTheAccountShell() throws {
        // The server started its own `$SHELL`, which was not always the
        // account's: from a bash context it opened bash, whose profiles knew
        // nothing of the zsh ones and `strata` answered «command not found».
        // A POSIX `sh` now looks the account up and hands the terminal to its
        // real login shell, interactive, as the machine's own terminal does.
        let payload = OpenCodeClient.persistentPTYPayload(
            directory: "/Users/ana/proyecto",
            title: "repo"
        )
        XCTAssertEqual(payload["command"] as? String, "/bin/sh")
        XCTAssertEqual(payload["args"] as? [String], PtyLaunch.args)
        XCTAssertEqual(payload["env"] as? [String: String], [:])
        XCTAssertEqual(payload["title"] as? String, "repo")
        XCTAssertEqual(payload["cwd"] as? String, "/Users/ana/proyecto")

        let data = try JSONValue.data(from: payload)
        let json = try XCTUnwrap(JSONValue.parse(data))
        XCTAssertEqual(json["command"]?.stringValue, "/bin/sh")
        XCTAssertEqual(json["args"]?.arrayValue?.compactMap(\.stringValue), PtyLaunch.args)
        XCTAssertEqual(json["env"]?.objectValue?.count, 0)
        XCTAssertEqual(json["title"]?.stringValue, "repo")
        XCTAssertEqual(json["cwd"]?.stringValue, "/Users/ana/proyecto")
        XCTAssertNil(json["size"])
    }

    func testPersistentPtyCreatePayloadWithoutDirectory() {
        let payload = OpenCodeClient.persistentPTYPayload(directory: "  ", title: "Terminal")
        XCTAssertEqual(payload["command"] as? String, "/bin/sh")
        XCTAssertNil(payload["cwd"])
        XCTAssertEqual(payload["args"] as? [String], PtyLaunch.args)
        XCTAssertEqual(payload["env"] as? [String: String], [:])
    }

    func testClassicPtyCreatePayloadUsesTheAccountShell() throws {
        // The classic endpoint describes no `env`: it only takes the shell.
        let payload = PtyLaunch.payload(directory: "/repo", title: "Terminal", environment: false)
        XCTAssertEqual(payload["command"] as? String, "/bin/sh")
        XCTAssertEqual(payload["args"] as? [String], PtyLaunch.args)
        XCTAssertNil(payload["env"])
        XCTAssertEqual(payload["cwd"] as? String, "/repo")
    }

    func testTerminalBootstrapLeavesTheServerArgumentAloneAndHardcodesNoShell() {
        // The server appends a `-l` of its own after the arguments, so `$0`
        // inside the `sh -c` script is `-l`, not the path it was given. The
        // account's shell comes from the password database, not from a path
        // hardcoded for one machine. The launch itself is exercised in
        // `TerminalLaunchTests`, with real `sh`, `bash` and `zsh`.
        let script = PtyLaunch.bootstrap
        XCTAssertFalse(script.contains("$0"), "$0 is the server's trailing -l, not ours")
        XCTAssertFalse(script.contains("/bin/zsh"), "the shell is not hardcoded to zsh")
        XCTAssertFalse(script.contains("/usr/bin/bash"), "there is no /usr/bin/bash on macOS")
        XCTAssertTrue(script.contains("id -un"), "the effective user comes first")
        XCTAssertTrue(script.contains("getent passwd"), "the password database is read")
        XCTAssertTrue(script.contains("id -P"), "id -P is the fallback")
        XCTAssertTrue(script.contains("dscl"), "dscl is the macOS fallback")
        XCTAssertTrue(script.contains("export HOME"), "the account's home is exported")
    }

    func testTerminalBootstrapSendsNoTrailingArgument() {
        // The arguments must stand on their own: whatever the server appends
        // goes after `-c script`, so the script must not read its position.
        XCTAssertEqual(PtyLaunch.args.first, "-l")
        XCTAssertEqual(PtyLaunch.args.dropFirst().first, "-c")
        XCTAssertEqual(PtyLaunch.args.count, 3)
    }

    func testCompactPayloadOnlyCarriesDelivery() throws {
        // The endpoint only allows `id` and `delivery`: with a boolean `steer`
        // it answered 400 and `/compact` never reached the server.
        let payload = OpenCodeClient.compactPayload()
        XCTAssertEqual(Set(payload.keys), ["delivery"])
        XCTAssertEqual(payload["delivery"] as? String, "steer")

        let data = try JSONValue.data(from: payload)
        let json = try XCTUnwrap(JSONValue.parse(data))
        XCTAssertEqual(json["delivery"]?.stringValue, "steer")
        XCTAssertNil(json["steer"])
    }

    func testTransientErrorClassificationForFileLoads() {
        XCTAssertTrue(OpenCodeClientError.transport("sin red").isTransient)
        XCTAssertTrue(OpenCodeClientError.network(URLError(.cannotConnectToHost)).isTransient)
        XCTAssertTrue(OpenCodeClientError.http(500, "").isTransient)
        XCTAssertTrue(OpenCodeClientError.http(503, "").isTransient)
        XCTAssertTrue(OpenCodeClientError.http(429, "").isTransient)
        XCTAssertTrue(OpenCodeClientError.http(408, "").isTransient)
        XCTAssertFalse(OpenCodeClientError.http(404, "").isTransient)
        XCTAssertFalse(OpenCodeClientError.http(401, "").isTransient)
        XCTAssertFalse(OpenCodeClientError.http(403, "").isTransient)
        XCTAssertFalse(OpenCodeClientError.http(418, "").isTransient)
        XCTAssertFalse(OpenCodeClientError.malformed("no es JSON").isTransient)
        XCTAssertFalse(OpenCodeClientError.invalidConfiguration("URL mala").isTransient)
    }

    func testErrorMessages() {
        withLanguage(.spanish) {
            XCTAssertTrue(
                OpenCodeClientError.http(401, "").localizedDescription.contains("contraseña")
            )
            XCTAssertTrue(
                OpenCodeClientError.http(404, "").localizedDescription.contains("404")
            )
            XCTAssertTrue(
                OpenCodeClientError.http(500, "").localizedDescription.contains("500")
            )
            XCTAssertEqual(
                OpenCodeClientError.http(418, "teapot").localizedDescription,
                "El servidor respondió 418. teapot"
            )
            XCTAssertEqual(
                OpenCodeClientError.http(418, "  ").localizedDescription,
                "El servidor respondió 418."
            )
            XCTAssertEqual(OpenCodeClientError.transport("sin red").localizedDescription, "sin red")
            XCTAssertEqual(
                OpenCodeClientError.network(URLError(.timedOut)).localizedDescription,
                "El servidor tardó demasiado en responder."
            )
            XCTAssertEqual(
                OpenCodeClientError.malformed("no es JSON").localizedDescription,
                "Respuesta inesperada: no es JSON"
            )
            XCTAssertEqual(
                OpenCodeClientError.invalidConfiguration("URL mala").localizedDescription,
                "URL mala"
            )
        }
        withLanguage(.english) {
            XCTAssertTrue(
                OpenCodeClientError.http(401, "").localizedDescription.contains("password")
            )
            XCTAssertEqual(
                OpenCodeClientError.http(418, "teapot").localizedDescription,
                "The server answered 418. teapot"
            )
            XCTAssertEqual(
                OpenCodeClientError.network(URLError(.cannotConnectToHost)).localizedDescription,
                "Could not connect to the server."
            )
            XCTAssertEqual(
                OpenCodeClientError.malformed("no es JSON").localizedDescription,
                "Unexpected response: no es JSON"
            )
        }
    }
}

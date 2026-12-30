import Foundation
import XCTest
@testable import QuackCodeCore

/// Source-level checks for the App Store publication review (Sprint 9, F10).
///
/// Reads repository files relative to `#filePath`; no network and no shell.
/// Forbidden-token literals are assembled from fragments so the external
/// preflight scanner does not mistake this test file for app source.
final class AppStoreReadinessSourceTests: XCTestCase {
    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func t(_ parts: String...) -> String {
        parts.joined()
    }

    private func fileURL(_ relative: String) -> URL {
        repoRoot.appendingPathComponent(relative)
    }

    private func read(
        _ relative: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> String {
        let url = fileURL(relative)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            XCTFail("No se pudo leer \(relative) en \(url.path)", file: file, line: line)
            return ""
        }
        return text
    }

    private func readData(
        _ relative: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> Data {
        let url = fileURL(relative)
        guard let data = try? Data(contentsOf: url) else {
            XCTFail("No se pudo leer \(relative) en \(url.path)", file: file, line: line)
            return Data()
        }
        return data
    }

    private func plist(
        _ relative: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> [String: Any] {
        let data = readData(relative, file: file, line: line)
        guard !data.isEmpty,
              let value = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dict = value as? [String: Any] else {
            XCTFail("No se pudo analizar \(relative)", file: file, line: line)
            return [:]
        }
        return dict
    }

    private func slice(
        from start: String,
        to end: String,
        in source: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> String {
        guard let startRange = source.range(of: start) else {
            XCTFail("No se encontró \(start)", file: file, line: line)
            return ""
        }
        guard let endRange = source.range(of: end, range: startRange.upperBound..<source.endIndex) else {
            XCTFail("No se encontró \(end) después de \(start)", file: file, line: line)
            return ""
        }
        return String(source[startRange.lowerBound..<endRange.lowerBound])
    }

    private func fenced(
        after marker: String,
        in source: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> String {
        guard let markerRange = source.range(of: marker) else {
            XCTFail("No se encontró \(marker)", file: file, line: line)
            return ""
        }
        let rest = source[markerRange.upperBound...]
        guard let open = rest.range(of: "```"),
              let close = rest.range(of: "```", range: open.upperBound..<rest.endIndex) else {
            XCTFail("No se encontró bloque de \(marker)", file: file, line: line)
            return ""
        }
        var body = String(rest[open.upperBound..<close.lowerBound])
        if body.hasPrefix("\n") { body.removeFirst() }
        if body.hasSuffix("\n") { body.removeLast() }
        return body
    }

    private func fencedBlocks(
        in source: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> [String] {
        var blocks: [String] = []
        var searchStart = source.startIndex
        while let open = source.range(of: "```", range: searchStart..<source.endIndex) {
            guard let close = source.range(of: "```", range: open.upperBound..<source.endIndex) else {
                XCTFail("Bloque de código sin cerrar", file: file, line: line)
                return blocks
            }
            var body = String(source[open.upperBound..<close.lowerBound])
            if body.hasPrefix("\n") { body.removeFirst() }
            if body.hasSuffix("\n") { body.removeLast() }
            blocks.append(body)
            searchStart = close.upperBound
        }
        return blocks
    }

    private func matches(_ pattern: String, in text: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            XCTFail("Expresión regular inválida: \(pattern)")
            return false
        }
        let range = NSRange(text.startIndex..., in: text)
        return regex.firstMatch(in: text, options: [], range: range) != nil
    }

    private func occurrences(of needle: String, in haystack: String) -> Int {
        guard !needle.isEmpty else { return 0 }
        return haystack.components(separatedBy: needle).count - 1
    }

    private func allFileURLs(under relative: String) -> [URL] {
        let root = fileURL(relative)
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else {
            XCTFail("No se pudo enumerar \(relative)")
            return []
        }
        var urls: [URL] = []
        while let url = enumerator.nextObject() as? URL {
            urls.append(url)
        }
        return urls.sorted { $0.path < $1.path }
    }

    private func fileTexts(
        under relative: String,
        extensions: Set<String>
    ) -> [(path: String, text: String)] {
        let prefix = fileURL(relative).path + "/"
        return allFileURLs(under: relative).compactMap { url in
            guard !url.hasDirectoryPath, extensions.contains(url.pathExtension.lowercased()) else { return nil }
            guard let text = try? String(contentsOf: url, encoding: .utf8) else {
                XCTFail("No se pudo leer \(url.path)")
                return nil
            }
            let path = url.path.hasPrefix(prefix) ? relative + "/" + url.path.dropFirst(prefix.count) : url.path
            return (path, text)
        }
    }

    private func repositoryNames() -> [String] {
        let skipped: Set<String> = [".git", ".build", ".swiftpm", ".opencode", "build"]
        guard let enumerator = FileManager.default.enumerator(at: repoRoot, includingPropertiesForKeys: nil) else {
            XCTFail("No se pudo enumerar el repositorio")
            return []
        }
        var names: [String] = []
        while let url = enumerator.nextObject() as? URL {
            if skipped.contains(url.lastPathComponent) {
                var isDirectory: ObjCBool = false
                if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue {
                    enumerator.skipDescendants()
                }
                continue
            }
            names.append(url.lastPathComponent)
        }
        return names
    }

    private func parseStrings(_ source: String) -> [String: String] {
        var result: [String: String] = [:]
        for line in source.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let parts = trimmed.components(separatedBy: " = ")
            guard parts.count == 2 else { continue }
            let key = parts[0].trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            var value = parts[1].trimmingCharacters(in: .whitespaces)
            if value.hasSuffix(";") { value.removeLast() }
            value = value.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            if !key.isEmpty { result[key] = value }
        }
        return result
    }

    private func dateComponents(_ value: String) -> (Int, Int, Int)? {
        let months = [
            "January": 1, "February": 2, "March": 3, "April": 4,
            "May": 5, "June": 6, "July": 7, "August": 8,
            "September": 9, "October": 10, "November": 11, "December": 12
        ]
        let parts = value.split(separator: " ").map(String.init)
        guard parts.count == 3, let day = Int(parts[0]), let month = months[parts[1]], let year = Int(parts[2]) else {
            return nil
        }
        return (year, month, day)
    }

    private func contactEmail(
        _ text: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> String {
        let pattern = "[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}"
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, options: [], range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range, in: text) else {
            XCTFail("No se encontró un correo en el texto", file: file, line: line)
            return ""
        }
        return String(text[range])
    }

    // MARK: - AC2 tests

    func testInfoPlistProjectIdentityAndCapabilities() {
        let info = plist("QuackCode/Info.plist")
        let project = read("QuackCode.xcodeproj/project.pbxproj")

        XCTAssertEqual(info["CFBundleDisplayName"] as? String, "QuackCode")
        XCTAssertEqual(info["CFBundleIdentifier"] as? String, "$(PRODUCT_BUNDLE_IDENTIFIER)")
        XCTAssertEqual(info["CFBundleShortVersionString"] as? String, "$(MARKETING_VERSION)")
        XCTAssertEqual(info["CFBundleVersion"] as? String, "$(CURRENT_PROJECT_VERSION)")
        XCTAssertEqual(info["CFBundlePackageType"] as? String, "APPL")
        for token in [
            "PRODUCT_BUNDLE_IDENTIFIER = com.salva.QuackCode;",
            "MARKETING_VERSION = \"1.$(CURRENT_PROJECT_VERSION)\";",
            "CURRENT_PROJECT_VERSION = \"$(CI_BUILD_NUMBER:default=34)\";",
            "IPHONEOS_DEPLOYMENT_TARGET = 18.0;",
            "TARGETED_DEVICE_FAMILY = \"1,2\";",
            "INFOPLIST_FILE = QuackCode/Info.plist;"
        ] {
            XCTAssertTrue(project.contains(token), "Falta \(token) en project.pbxproj")
        }

        XCTAssertNotNil(info["UILaunchScreen"] as? [String: Any], "Falta UILaunchScreen")
        let orientations = info["UISupportedInterfaceOrientations"] as? [String] ?? []
        XCTAssertEqual(
            Set(orientations),
            Set([
                "UIInterfaceOrientationPortrait",
                "UIInterfaceOrientationPortraitUpsideDown",
                "UIInterfaceOrientationLandscapeLeft",
                "UIInterfaceOrientationLandscapeRight"
            ])
        )
        XCTAssertTrue((info["UIRequiredDeviceCapabilities"] as? [String] ?? []).contains("arm64"))
        let urlTypes = info["CFBundleURLTypes"] as? [[String: Any]] ?? []
        let schemes = urlTypes.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }
        XCTAssertTrue(schemes.contains("opencode"))
        XCTAssertEqual(info["NSSupportsLiveActivities"] as? Bool, true)
        XCTAssertTrue((info["BGTaskSchedulerPermittedIdentifiers"] as? [String] ?? []).contains("com.salva.QuackCode.permissions"))
        XCTAssertTrue((info["UIBackgroundModes"] as? [String] ?? []).contains("fetch"))

        let ats = info["NSAppTransportSecurity"] as? [String: Any] ?? [:]
        XCTAssertEqual(ats["NSAllowsLocalNetworking"] as? Bool, true)
        XCTAssertEqual(ats["NSAllowsArbitraryLoadsInWebContent"] as? Bool, true)
        XCTAssertNil(ats["NSAllowsArbitraryLoads"], "No debe existir NSAllowsArbitraryLoads global")
        let exceptions = ats["NSExceptionDomains"] as? [String: Any] ?? [:]
        XCTAssertEqual(
            Set(exceptions.keys),
            ["100.64.0.0/10", "fd7a:115c:a1e0::/48", "ts.net"],
            "Solo las excepciones ATS acotadas de Tailscale"
        )
        for range in ["100.64.0.0/10", "fd7a:115c:a1e0::/48"] {
            XCTAssertEqual(
                exceptions[range] as? [String: Any] as NSDictionary?,
                ["NSExceptionAllowsInsecureHTTPLoads": true] as NSDictionary,
                "\(range) permite http:// en su rango"
            )
        }
        XCTAssertEqual(
            exceptions["ts.net"] as? [String: Any] as NSDictionary?,
            [
                "NSExceptionAllowsInsecureHTTPLoads": true,
                "NSIncludesSubdomains": true
            ] as NSDictionary,
            "El dominio MagicDNS cubre sus subdominios (spark-d645.tail1c8043.ts.net)"
        )

        let expectedUsage: Set<String> = [
            "NSCameraUsageDescription",
            "NSMicrophoneUsageDescription",
            "NSSpeechRecognitionUsageDescription",
            "NSLocalNetworkUsageDescription"
        ]
        let usageKeys = Set(info.keys.filter { $0.hasSuffix("UsageDescription") })
        XCTAssertEqual(usageKeys, expectedUsage)
        for (file, marker, key) in [
            (
                "QuackCode/Views/PairServerSheet.swift",
                t("AVCapture", "Device", ".request", "Access(for: .video)"),
                "NSCameraUsageDescription"
            ),
            (
                "QuackCode/Chat/VoiceDictation.swift",
                t("AVAudio", "Application", ".request", "RecordPermission()"),
                "NSMicrophoneUsageDescription"
            ),
            (
                "QuackCode/Chat/VoiceDictation.swift",
                t("SFSpeech", "Recognizer", ".request", "Authorization"),
                "NSSpeechRecognitionUsageDescription"
            ),
            (
                "QuackCode/Support/NetworkReachability.swift",
                t("NW", "PathMonitor"),
                "NSLocalNetworkUsageDescription"
            ),
            (
                "QuackCode/Networking/OpenCodeClient.swift",
                "URLSession.shared.data(for:",
                "NSLocalNetworkUsageDescription"
            ),
            (
                "QuackCode/Networking/LocalEndpointClient.swift",
                "URLSession.shared.bytes(for:",
                "NSLocalNetworkUsageDescription"
            ),
            (
                "QuackCode/Networking/DemoServer.swift",
                t("NW", "Listener"),
                "NSLocalNetworkUsageDescription"
            )
        ] {
            let source = read(file)
            XCTAssertTrue(source.contains(marker), "API protegida no encontrada: \(marker) en \(file)")
            XCTAssertTrue(usageKeys.contains(key), "Falta \(key) para \(marker)")
            let value = info[key] as? String ?? ""
            XCTAssertGreaterThanOrEqual(value.count, 25, "\(key) debe ser específica")
        }

        if info["ITSAppUsesNonExemptEncryption"] != nil {
            let audit = read("Docs/appstore/review-audit.md")
            XCTAssertTrue(audit.contains("ITSAppUsesNonExemptEncryption"))
            XCTAssertTrue(audit.lowercased().contains("owner/legal"))
            XCTAssertTrue(audit.contains("Export compliance"))
        } else {
            XCTAssertNil(info["ITSAppUsesNonExemptEncryption"])
        }
    }

    func testUsageDescriptionsLocalizedAndSpecific() {
        let info = plist("QuackCode/Info.plist")
        let keys = Set(info.keys.filter { $0.hasSuffix("UsageDescription") })
        let expected: Set<String> = [
            "NSCameraUsageDescription",
            "NSMicrophoneUsageDescription",
            "NSSpeechRecognitionUsageDescription",
            "NSLocalNetworkUsageDescription"
        ]
        XCTAssertEqual(keys, expected)

        let en = parseStrings(read("QuackCode/en.lproj/InfoPlist.strings"))
        let es = parseStrings(read("QuackCode/es.lproj/InfoPlist.strings"))
        XCTAssertEqual(Set(en.keys), expected)
        XCTAssertEqual(Set(es.keys), expected)
        XCTAssertEqual(en.count, expected.count)
        XCTAssertEqual(es.count, expected.count)

        for key in expected {
            let enValue = en[key] ?? ""
            let esValue = es[key] ?? ""
            let baseValue = info[key] as? String ?? ""
            XCTAssertGreaterThanOrEqual(enValue.count, 25, "\(key) en")
            XCTAssertGreaterThanOrEqual(esValue.count, 25, "\(key) es")
            XCTAssertGreaterThanOrEqual(baseValue.count, 25, "\(key) base")
            XCTAssertEqual(baseValue, esValue, "\(key) base debe coincidir con la localización española")
        }
        let baseCamera = (info["NSCameraUsageDescription"] as? String ?? "").lowercased()
        let baseNetwork = (info["NSLocalNetworkUsageDescription"] as? String ?? "").lowercased()
        let baseMic = (info["NSMicrophoneUsageDescription"] as? String ?? "").lowercased()
        let baseSpeech = (info["NSSpeechRecognitionUsageDescription"] as? String ?? "").lowercased()
        XCTAssertTrue(baseCamera.contains("qr") && (baseCamera.contains("servidor") || baseCamera.contains("opencode")))
        XCTAssertTrue(baseNetwork.contains("red local") && baseNetwork.contains("servidor"))
        XCTAssertTrue(baseMic.contains("dict") && baseMic.contains("compositor"))
        XCTAssertTrue(baseSpeech.contains("iphone") && baseSpeech.contains("idioma"))

        let cameraEN = (en["NSCameraUsageDescription"] ?? "").lowercased()
        let cameraES = (es["NSCameraUsageDescription"] ?? "").lowercased()
        XCTAssertTrue(cameraEN.contains("qr") && (cameraEN.contains("server") || cameraEN.contains("opencode")))
        XCTAssertTrue(cameraES.contains("qr") && (cameraES.contains("servidor") || cameraES.contains("opencode")))

        let networkEN = (en["NSLocalNetworkUsageDescription"] ?? "").lowercased()
        let networkES = (es["NSLocalNetworkUsageDescription"] ?? "").lowercased()
        XCTAssertTrue(networkEN.contains("local network") && networkEN.contains("server"))
        XCTAssertTrue(networkES.contains("red local") && networkES.contains("servidor"))

        let micEN = (en["NSMicrophoneUsageDescription"] ?? "").lowercased()
        let micES = (es["NSMicrophoneUsageDescription"] ?? "").lowercased()
        XCTAssertTrue(micEN.contains("dict") && micEN.contains("composer"))
        XCTAssertTrue(micES.contains("dict") && micES.contains("compositor"))

        let speechEN = (en["NSSpeechRecognitionUsageDescription"] ?? "").lowercased()
        let speechES = (es["NSSpeechRecognitionUsageDescription"] ?? "").lowercased()
        XCTAssertTrue(speechEN.contains("iphone") && speechEN.contains("language"))
        XCTAssertFalse(speechEN.contains("on-device"))
        XCTAssertTrue(speechES.contains("iphone") && speechES.contains("idioma"))
    }

    func testIconWidgetAndEntitlementsConsistent() {
        let contentsData = readData("QuackCode/Assets.xcassets/AppIcon.appiconset/Contents.json")
        let json = (try? JSONSerialization.jsonObject(with: contentsData)) as? [String: Any] ?? [:]
        let images = json["images"] as? [[String: Any]] ?? []
        let icon = images.first {
            ($0["idiom"] as? String) == "universal" &&
            ($0["platform"] as? String) == "ios" &&
            ($0["size"] as? String) == "1024x1024"
        }
        XCTAssertNotNil(icon, "Falta la entrada universal iOS 1024x1024")
        let filename = icon?["filename"] as? String ?? ""
        XCTAssertEqual(filename, "QuackCode.png")

        let png = readData("QuackCode/Assets.xcassets/AppIcon.appiconset/\(filename)")
        XCTAssertGreaterThan(png.count, 32)
        XCTAssertEqual(Array(png.prefix(8)), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        XCTAssertEqual(String(decoding: png[12..<16], as: UTF8.self), "IHDR")
        let width = png[16..<20].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        let height = png[20..<24].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        XCTAssertEqual(width, 1024)
        XCTAssertEqual(height, 1024)
        XCTAssertEqual(png[24], 8, "Profundidad PNG")
        XCTAssertEqual(png[25], 2, "PNG RGB sin alfa")

        let widget = plist("QuackCodeWidgets/Info.plist")
        let extensionInfo = widget["NSExtension"] as? [String: Any] ?? [:]
        XCTAssertEqual(extensionInfo["NSExtensionPointIdentifier"] as? String, "com.apple.widgetkit-extension")
        XCTAssertEqual(widget["CFBundleIdentifier"] as? String, "$(PRODUCT_BUNDLE_IDENTIFIER)")
        XCTAssertEqual(widget["CFBundleDisplayName"] as? String, "QuackCode")
        XCTAssertEqual(widget["CFBundleShortVersionString"] as? String, "$(MARKETING_VERSION)")
        XCTAssertEqual(widget["CFBundleVersion"] as? String, "$(CURRENT_PROJECT_VERSION)")

        let project = read("QuackCode.xcodeproj/project.pbxproj")
        for token in [
            "PRODUCT_BUNDLE_IDENTIFIER = com.salva.QuackCode.widgets;",
            "MARKETING_VERSION = \"1.$(CURRENT_PROJECT_VERSION)\";",
            "CURRENT_PROJECT_VERSION = \"$(CI_BUILD_NUMBER:default=34)\";",
            "IPHONEOS_DEPLOYMENT_TARGET = 18.0;",
            "INFOPLIST_FILE = QuackCodeWidgets/Info.plist;",
            "CODE_SIGN_ENTITLEMENTS = QuackCodeWidgets/QuackCodeWidgets.entitlements;"
        ] {
            XCTAssertTrue(project.contains(token), "Falta \(token) del widget")
        }
        XCTAssertEqual(occurrences(of: "PRODUCT_BUNDLE_IDENTIFIER = com.salva.QuackCode.widgets;", in: project), 2)
        XCTAssertEqual(occurrences(of: "INFOPLIST_FILE = QuackCodeWidgets/Info.plist;", in: project), 2)

        let appEntitlements = plist("QuackCode/QuackCode.entitlements")
        let widgetEntitlements = plist("QuackCodeWidgets/QuackCodeWidgets.entitlements")
        // No code uses a shared container (`suiteName:` / `containerURL(forSecurityApplicationGroupIdentifier:)`),
        // so the App Group would be an unused capability (`ENT_USE`).
        XCTAssertNil(appEntitlements["com.apple.security.application-groups"], "Entitlement App Group sin uso")
        XCTAssertNil(widgetEntitlements["com.apple.security.application-groups"], "Entitlement App Group sin uso")
        XCTAssertEqual(appEntitlements.count, widgetEntitlements.count)

        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL("QuackCode/PrivacyInfo.xcprivacy").path))
        let exceptions = slice(from: "membershipExceptions = (", to: ");", in: project)
        XCTAssertTrue(exceptions.contains("Info.plist"))
        XCTAssertFalse(exceptions.contains("PrivacyInfo.xcprivacy"))
    }

    func testPrivacyManifestRequiredReasonAPIsAndPolicy() {
        let privacy = plist("QuackCode/PrivacyInfo.xcprivacy")
        XCTAssertEqual(privacy["NSPrivacyTracking"] as? Bool, false)
        XCTAssertEqual((privacy["NSPrivacyTrackingDomains"] as? [Any])?.count, 0)
        XCTAssertEqual((privacy["NSPrivacyCollectedDataTypes"] as? [Any])?.count, 0)
        let accessed = privacy["NSPrivacyAccessedAPITypes"] as? [[String: Any]] ?? []
        XCTAssertEqual(accessed.count, 1)
        XCTAssertEqual(accessed.first?["NSPrivacyAccessedAPIType"] as? String, "NSPrivacyAccessedAPICategoryUserDefaults")
        XCTAssertEqual(accessed.first?["NSPrivacyAccessedAPITypeReasons"] as? [String], ["CA92.1"])

        let shipped = (
            fileTexts(under: "QuackCode", extensions: ["swift"]) +
            fileTexts(under: "QuackCodeWidgets", extensions: ["swift"]) +
            fileTexts(under: "TurnActivityKit/Sources", extensions: ["swift"])
        ).map(\.text).joined(separator: "\n")
        XCTAssertTrue(shipped.contains("UserDefaults"))
        for token in [
            t("creation", "Date"),
            t("modification", "Date"),
            t("fileModification", "Date"),
            t("contentModification", "Date"),
            t("attributesOf", "Item"),
            t("URLResource", "Key"),
            t("system", "Uptime"),
            t("mach_absolute", "_time"),
            t("volumeAvailable", "Capacity"),
            t("volumeTotal", "Capacity"),
            t("NSFileSystem", "FreeSize"),
            t("NSFileSystem", "Size"),
            t("stat", "fs"),
            t("stat", "vfs"),
            t("activeInput", "Modes"),
            t("UITextInput", "Mode")
        ] {
            XCTAssertFalse(shipped.contains(token), "API de motivo obligatorio no declarada: \(token)")
        }

        let policy = read("PRIVACY.md")
        guard let dateLine = policy.split(whereSeparator: \.isNewline).first(where: { $0.hasPrefix("Last updated:") }) else {
            XCTFail("Falta Last updated en PRIVACY.md")
            return
        }
        let dateValue = dateLine.replacingOccurrences(of: "Last updated:", with: "").trimmingCharacters(in: .whitespaces)
        XCTAssertNotEqual(dateValue, "21 December 2026")
        guard let (year, month, day) = dateComponents(dateValue) else {
            XCTFail("Fecha no válida: \(dateValue)")
            return
        }
        XCTAssertTrue(
            year > 2026 || (year == 2026 && (month > 12 || (month == 12 && day >= 22))),
            "PRIVACY.md debe tener fecha 22 December 2026 o posterior"
        )
        let lower = policy.lowercased()
        for token in [
            "does not collect", "no account", "no advertising", "no analytics", "no tracking",
            "chats", "local endpoint", "api key", "local conversation", "run", "handoff",
            "relay", "keychain", "password", "cache", "permission", "demo"
        ] {
            XCTAssertTrue(lower.contains(token), "Falta \(token) en PRIVACY.md")
        }
    }

    func testNoTrackingAdsAnalyticsAccountsStoreKitOrAppleSignIn() {
        let shippedFiles = (
            fileTexts(under: "QuackCode", extensions: ["swift", "plist", "strings", "xcstrings", "xcprivacy"]) +
            fileTexts(under: "QuackCodeWidgets", extensions: ["swift", "plist", "strings", "xcstrings", "xcprivacy"]) +
            fileTexts(under: "TurnActivityKit/Sources", extensions: ["swift", "plist", "strings", "xcstrings", "xcprivacy"])
        ).map(\.text)
        let project = read("QuackCode.xcodeproj/project.pbxproj")
        let package = read("Package.swift")
        let shipped = (shippedFiles + [project, package]).joined(separator: "\n")
        XCTAssertFalse(shipped.isEmpty)

        let forbidden = [
            t("ATT", "rackingManager"), t("AS", "IdentifierManager"), t("AppTracking", "Transparency"),
            t("Ad", "Support"), t("advertising", "Identifier"), t("ID", "FA"),
            t("Google", "MobileAds"), t("GAD", "Banner"), t("Fire", "base"),
            t("Ampli", "tude"), t("Mix", "panel"), t("Seg", "ment"), t("Sen", "try"),
            t("Crash", "lytics"), t("Telemetry", "Deck"), t("Apps", "Flyer"),
            t("Ad", "just"), t("App", "Lovin"), t("Unity", "Ads"), t("Face", "book"), t("FB", "SDK"),
            t("Store", "Kit"), t("SK", "Payment"), t("SK", "Product"),
            t("Product", ".", "products"), t("Product", ".", "purchase"), t(".", "purchase", "("),
            t("Subscription", "StoreView"), t("Store", "View("), t("Revenue", "Cat"),
            t("Restore", " Purchases"), t("restore", "Purchases"), t("Restore", "CompletedTransactions"),
            t("App", "Store.sync"), t("Sub", "scriptions"), t("SignIn", "WithApple"),
            t("ASAuthorization", "AppleID"), t("Authentication", "Services"),
            t("ASAuthorization", "AppleIDProvider"), t("Auth", ".auth"),
            t("create", "User"), t("sign", "Up("), t("Firebase", "Auth"),
            t("sub", "scription"), t("Sub", "scription"), t("pur", "chase"), t("Pur", "chase")
        ]
        for token in forbidden {
            XCTAssertFalse(shipped.contains(token), "SDK/API prohibido en fuentes enviadas: \(token)")
        }

        let urls = [
            "https://github.com/migueldeicaza/SwiftTerm.git",
            "https://github.com/apple/swift-nio-ssh.git",
            "https://github.com/apple/swift-nio.git"
        ]
        for url in urls { XCTAssertTrue(project.contains("repositoryURL = \"\(url)\";")) }
        XCTAssertEqual(occurrences(of: "repositoryURL = \"", in: project), 3)
        XCTAssertTrue(project.contains("XCLocalSwiftPackageReference \"TurnActivityKit\""))
        XCTAssertEqual(occurrences(of: ".package(", in: package), 0)

        let notes = read("Docs/appstore/notas-de-revision.md")
        let english = slice(from: "# App Review notes", to: "# Notas en español", in: notes).lowercased()
        guard let notesSpanish = notes.range(of: "# Notas en español") else {
            XCTFail("Falta # Notas en español")
            return
        }
        let spanish = String(notes[notesSpanish.upperBound...]).lowercased()
        XCTAssertTrue(english.contains("no account or login"))
        XCTAssertTrue(english.contains("no demo account is required"))
        XCTAssertTrue(spanish.contains("sin cuenta ni inicio de sesión"))
        XCTAssertTrue(spanish.contains("no hace falta cuenta de demo"))
    }

    func testReleaseHygieneAndNoPermissionSteeringOrDevFiles() {
        let appFiles = (
            fileTexts(under: "QuackCode", extensions: ["swift", "plist", "strings", "xcstrings", "xcprivacy"]) +
            fileTexts(under: "QuackCodeWidgets", extensions: ["swift", "plist", "strings", "xcstrings", "xcprivacy"]) +
            fileTexts(under: "TurnActivityKit/Sources", extensions: ["swift", "xcstrings"])
        )
        let project = read("QuackCode.xcodeproj/project.pbxproj")
        let package = read("Package.swift")
        let shipped = (appFiles.map(\.text) + [project, package]).joined(separator: "\n")

        let processArguments = t("ProcessInfo", ".", "processInfo", ".", "arguments")
        let commandLineArguments = t("CommandLine", ".", "arguments")
        XCTAssertFalse(shipped.contains(processArguments))
        XCTAssertFalse(shipped.contains(commandLineArguments))
        XCTAssertFalse(shipped.contains("launchArguments"))
        XCTAssertFalse(matches(t("forKey:\\s*\"-?(debug|demo|unlock|premium)"), in: shipped))

        var sanitized = shipped
        sanitized = sanitized.replacingOccurrences(
            of: t("/api/", "experi", "mental", "/[A-Za-z0-9_{}/.-]*"),
            with: "",
            options: .regularExpression
        )
        sanitized = sanitized.replacingOccurrences(of: t("route", "Experi", "mental"), with: "")
        sanitized = sanitized.replacingOccurrences(of: t("case (_, \"experi", "mental\"):"), with: "")
        for token in [
            t("feature", "Flag"), t("Feature", "Flag"), t("feature", "_flag"),
            t("remote", "Config"), t("Remote", "Config"), t("remote", "_config"),
            t("configValue", "(forKey")
        ] {
            XCTAssertFalse(sanitized.contains(token), "Identificador de configuración remota: \(token)")
        }
        XCTAssertFalse(matches(t("(?i)\\b", "experi", "ment", "s?\\b"), in: sanitized))
        XCTAssertFalse(matches(t("static\\s+let\\s+\\w+\\s*=\\s*false"), in: shipped))
        XCTAssertFalse(matches(t("(is", "Premium|is", "Pro|has", "Premium|unlocked)\\s*=\\s*true"), in: shipped))
        for token in [t("review", "Detection"), t("is", "Review"), t("review", "Mode"), t("review", "Build"), t("#if ", "REVIEW")] {
            XCTAssertFalse(shipped.contains(token), "Marcador de revisión: \(token)")
        }

        let placeholderMarkers = t("\\bTO", "DO\\b|\\bFIX", "ME\\b|\\bTB", "D\\b")
        let softPlaceholders = t("(?i)coming soon|próximamente|proximamente|lorem ipsum")
        let userFacing = appFiles.filter { ["swift", "plist", "strings", "xcstrings"].contains(URL(fileURLWithPath: $0.path).pathExtension.lowercased()) }
        for file in userFacing {
            XCTAssertFalse(matches(placeholderMarkers, in: file.text), "Marcador provisional en \(file.path)")
            XCTAssertFalse(matches(softPlaceholders, in: file.text), "Marcador provisional en \(file.path)")
        }

        for root in ["QuackCode", "QuackCodeWidgets"] {
            for url in allFileURLs(under: root) where !url.hasDirectoryPath {
                let name = url.lastPathComponent
                XCTAssertFalse(["AGENTS.md", "README.md", "CLAUDE.md"].contains(name), "Documento de desarrollo en \(url.path)")
                XCTAssertFalse(name == ".env" || name.hasPrefix(".env."), "Entorno en \(url.path)")
                XCTAssertFalse(["p8", "pem", "key", "mobileprovision"].contains(url.pathExtension.lowercased()), "Secreto en \(url.path)")
            }
        }

        let requestMarkers = [
            t("request", "Authorization"),
            t("requestWhen", "InUse"),
            t("requestTracking", "Authorization"),
            t("request", "Access("),
            t("requestRecord", "Permission")
        ]
        let requesterFiles = fileTexts(under: "QuackCode", extensions: ["swift"]).filter { file in
            requestMarkers.contains { file.text.contains($0) }
        }
        XCTAssertEqual(
            Set(requesterFiles.map(\.path)),
            Set([
                "QuackCode/Views/PairServerSheet.swift",
                "QuackCode/Support/PermissionNotifier.swift",
                "QuackCode/Support/TurnNotifier.swift",
                "QuackCode/Chat/VoiceDictation.swift"
            ])
        )
        let steering = t("\\b(allow|connect|enable|turn on|not now|skip|later|permitir|conectar|activar|ahora no|omitir|más tarde)\\b")
        let permission = t("\\b(notification|notifications|camera|microphone|speech|local network|notificación|notificaciones|cámara|micrófono|voz|red local)\\b")
        for file in requesterFiles {
            XCTAssertFalse(file.text.contains(".alert(\""), "Alerta en \(file.path)")
            XCTAssertFalse(file.text.contains(".alert(model.t("), "Alerta en \(file.path)")
            XCTAssertFalse(file.text.contains(".confirmationDialog("), "Diálogo en \(file.path)")
            for line in file.text.split(whereSeparator: \.isNewline) where line.contains("Button") {
                let lower = line.lowercased()
                XCTAssertFalse(
                    matches(steering, in: lower) && matches(permission, in: lower),
                    "Botón de permisos previo en \(file.path): \(line)"
                )
            }
        }
        let pair = read("QuackCode/Views/PairServerSheet.swift")
        XCTAssertTrue(pair.contains("Allow camera access"))
        XCTAssertTrue(pair.contains("Add and connect"))
    }

    func testAppStoreMetadataLimitsAndCurrentFeatureSet() {
        let header = read("Docs/appstore/encabezado.md")
        let results = read("Docs/appstore/resultados-de-busqueda.md")
        let esName = fenced(after: "**Nombre**", in: header)
        let esSubtitle = fenced(after: "**Subtítulo**", in: header)
        let esPromo = fenced(after: "**Texto promocional**", in: header)
        let esDescription = fenced(after: "**Descripción**", in: header)
        let esNew = fenced(after: "**Novedades de la versión 1.0**", in: header)
        let enName = fenced(after: "**Name**", in: header)
        let enSubtitle = fenced(after: "**Subtitle**", in: header)
        let enPromo = fenced(after: "**Promotional Text**", in: header)
        let enDescription = fenced(after: "**Description**", in: header)
        let enNew = fenced(after: "**What's New in Version 1.0**", in: header)

        let keywordSection = slice(from: "## Palabras clave", to: "## Términos de búsqueda", in: results)
        let keywordBlocks = fencedBlocks(in: keywordSection)
        XCTAssertEqual(keywordBlocks.count, 2)
        let esKeywords = keywordBlocks[0]
        let enKeywords = keywordBlocks[1]

        let fields: [(String, String, Int)] = [
            ("ES name", esName, 30),
            ("EN name", enName, 30),
            ("ES subtitle", esSubtitle, 30),
            ("EN subtitle", enSubtitle, 30),
            ("ES promo", esPromo, 170),
            ("EN promo", enPromo, 170),
            ("ES keywords", esKeywords, 100),
            ("EN keywords", enKeywords, 100),
            ("ES description", esDescription, 4000),
            ("EN description", enDescription, 4000),
            ("ES What's New", esNew, 4000),
            ("EN What's New", enNew, 4000)
        ]
        for (label, value, limit) in fields {
            XCTAssertFalse(value.isEmpty, "\(label) vacío")
            XCTAssertLessThanOrEqual(value.count, limit, "\(label) supera \(limit)")
        }

        for doc in [header, results] {
            XCTAssertFalse(matches(t("máx\\.\\s*,\\s*\\d+"), in: doc), "Conteo actual obsoleto en metadatos")
            XCTAssertFalse(matches(t("max\\s*,\\s*\\d+"), in: doc), "Conteo actual obsoleto en metadatos")
            XCTAssertFalse(matches(t("\\(\\s*\\d+\\s+(caracteres|characters)\\s*\\)"), in: doc), "Conteo actual obsoleto en metadatos")
        }

        let readme = read("Docs/appstore/README.md")
        let tableRows: [(String, Int, Int, Int)] = [
            ("App name", 30, esName.count, enName.count),
            ("Subtitle", 30, esSubtitle.count, enSubtitle.count),
            ("Promotional text", 170, esPromo.count, enPromo.count),
            ("Keywords", 100, esKeywords.count, enKeywords.count),
            ("Description", 4000, esDescription.count, enDescription.count),
            ("What's New", 4000, esNew.count, enNew.count)
        ]
        for (field, limit, esCount, enCount) in tableRows {
            guard let line = readme.split(whereSeparator: \.isNewline).first(where: { $0.contains("| \(field) |") }) else {
                XCTFail("Falta fila \(field) en Docs/appstore/README.md")
                continue
            }
            let parts = line.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            XCTAssertGreaterThanOrEqual(parts.count, 5, "Fila incompleta \(field)")
            XCTAssertEqual(Int(parts[2]), limit, "Límite \(field)")
            XCTAssertEqual(Int(parts[3]), esCount, "Conteo ES \(field)")
            XCTAssertEqual(Int(parts[4]), enCount, "Conteo EN \(field)")
        }

        let esFeatureTokens = [
            "modelos locales", "chat local", "tablero de arneses", "enviar a…",
            "retransmi", "en cola", "subagentes", "segundo plano", "primer plano"
        ]
        let enFeatureTokens = [
            "local models", "local chat", "harness board", "send to…",
            "relay", "queued", "subagents", "background", "foreground"
        ]
        for (label, text, tokens, language) in [
            ("ES description", esDescription, esFeatureTokens, "es"),
            ("ES What's New", esNew, esFeatureTokens, "es"),
            ("EN description", enDescription, enFeatureTokens, "en"),
            ("EN What's New", enNew, enFeatureTokens, "en")
        ] {
            let lower = text.lowercased()
            for token in tokens {
                XCTAssertTrue(lower.contains(token), "Falta \(token) en \(label) (\(language))")
            }
        }

        let banned = [
            "free", "gratis", "best", "mejor", "#1", "number one", "top rated", "award", "premio",
            "cheap", "barato", "price", "precio", "subscription", "suscripción", "purchase", "compra",
            "sex", "sexy", "porn", "nude", "xxx", "18+", "nsfw",
            "android", "google play", "windows", "macos", "linux", "chromeos", "chrome os",
            "galaxy store", "appgallery", "huawei appgallery"
        ]
        for (label, text) in [
            ("ES metadata", [esName, esSubtitle, esPromo, esKeywords, esDescription, esNew].joined(separator: "\n")),
            ("EN metadata", [enName, enSubtitle, enPromo, enKeywords, enDescription, enNew].joined(separator: "\n"))
        ] {
            let lower = text.lowercased()
            for word in banned {
                XCTAssertFalse(lower.contains(word), "Palabra prohibida \(word) en \(label)")
            }
        }

        let urls = [
            "https://github.com/Salva5297/QuackCode",
            "https://github.com/Salva5297/QuackCode/blob/main/PRIVACY.md"
        ]
        for doc in [header, results] {
            XCTAssertTrue(doc.contains("Developer Tools"))
            XCTAssertTrue(doc.contains("1.0 (1)"))
            XCTAssertTrue(doc.contains("com.salva.QuackCode"))
            for url in urls { XCTAssertTrue(doc.contains(url)) }
        }
        let audit = read("Docs/appstore/review-audit.md").lowercased()
        XCTAssertTrue(audit.contains("brand"))
        XCTAssertTrue(audit.contains("false positive"))
    }

    func testAppReviewNotesEnglishSpanishAndCurrentFeatures() {
        let notes = read("Docs/appstore/notas-de-revision.md")
        let english = slice(from: "# App Review notes", to: "# Notas en español", in: notes)
        guard let notesSpanish = notes.range(of: "# Notas en español") else {
            XCTFail("Falta # Notas en español")
            return
        }
        let spanish = String(notes[notesSpanish.upperBound...])
        XCTAssertFalse(english.isEmpty)
        XCTAssertFalse(spanish.isEmpty)

        let policy = read("PRIVACY.md")
        let email = contactEmail(policy)
        XCTAssertFalse(email.isEmpty)
        XCTAssertFalse(email.lowercased().contains("redacted"))
        let normalizedEmail = email.lowercased()
        let privacy = policy.lowercased()
        XCTAssertTrue(privacy.contains(normalizedEmail), "PRIVACY.md no contiene el correo de contacto")

        let en = english.lowercased().replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        let es = spanish.lowercased().replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        XCTAssertTrue(en.contains(normalizedEmail), "Notas EN no comparten el correo de PRIVACY.md")
        XCTAssertTrue(es.contains(normalizedEmail), "Notas ES no comparten el correo de PRIVACY.md")
        for token in [
            "return", "newline", "local models", "local chat", "tok/s", "activity",
            "harness board", "send to…", "relay", "one hop", "queued", "subagent",
            "back to main agent", "background", "foreground", "not guaranteed",
            "continuous background", "bgapprefresh", "5 min", "apns",
            "try the demo", "prepare the 1.0 release", "real opencode server",
            "subagent step", "live subagent child sessions need a real opencode server",
            "starts empty", "placeholder", "settings.baseurl", "use the demo page",
            "exit the demo", "chat with a local model",
            "camera", "microphone", "speech recognition", "local network",
            "notifications", "background fetch", "nsallowslocalnetworking",
            "nsallowsarbitraryloadsinwebcontent", "nsallowsarbitraryloads", "wkwebview",
            "swiftterm", "swift-nio-ssh", "swift-nio", "turnactivitykit", "no analytics",
            "no data", "no account", "no login", "demo account", "required",
            "no in-app purchases", "no tracking", "no public user-generated content",
            "about this app", "what makes it different", "4.3", "4.2.6",
            "salvador gonzález gerpe", "for guideline 5.6", "resolution center"
        ] {
            XCTAssertTrue(en.contains(token), "Falta \(token) en notas EN")
        }
        for token in [
            "return", "línea nueva", "modelos locales", "chat local", "tok/s", "actividad",
            "tablero de arneses", "enviar a…", "retransmitir", "un solo salto", "en cola",
            "subagente", "volver al agente principal", "segundo plano", "primer plano",
            "no garantiza", "conexión continua", "bgapprefresh", "5 min", "apns",
            "probar la demo", "preparar la release 1.0", "servidor opencode real",
            "paso de subagente", "sesiones hijas de subagente en vivo necesitan un servidor opencode real",
            "empieza vacío", "marcador de posición", "settings.baseurl",
            "usar la página de la demo", "salir de la demo", "chat con un modelo local",
            "cámara", "micrófono", "reconocimiento de voz", "red local", "notificaciones",
            "refresco en segundo plano", "nsallowslocalnetworking",
            "nsallowsarbitraryloadsinwebcontent", "nsallowsarbitraryloads", "wkwebview",
            "swiftterm", "swift-nio-ssh", "swift-nio", "turnactivitykit", "sin analíticas",
            "no recopila datos", "sin cuenta", "sin inicio de sesión", "cuenta de demo",
            "no hace falta", "sin compras dentro de la app", "sin rastreo",
            "sin contenido público generado por usuarios", "sobre esta app",
            "qué la diferencia", "4.3", "4.2.6", "salvador gonzález gerpe",
            "para la guía 5.6", "centro de resolución"
        ] {
            XCTAssertTrue(es.contains(token), "Falta \(token) en notas ES")
        }
        XCTAssertFalse(en.contains("tested in the simulator and on iphone"))
        XCTAssertFalse(es.contains("probada en el simulador y en iphone"))
    }

    func testReviewAuditPolicyReadmeAndEvaluationEvidence() {
        let audit = read("Docs/appstore/review-audit.md")
        for token in [
            "https://github.com/furkancingoz/app-store-review-skill",
            "c388ce818f4b3cac8fa9b1c7965db2e4b56ea571",
            "v1.1.0",
            "2026-12-22"
        ] {
            XCTAssertTrue(audit.contains(token), "Falta \(token) en review-audit.md")
        }
        XCTAssertTrue(audit.contains("Fetch result: OK") || audit.contains("Fetch result: FAILED"))

        let ran = audit.contains("Scanner status: RAN")
        let notRun = audit.contains("Scanner status: NOT RUN")
        XCTAssertNotEqual(ran, notRun, "El audit debe declarar exactamente una rama de scanner")
        if ran {
            XCTAssertTrue(audit.contains(t("python3 /home/opencode/tmp/app-store-review-skill/scripts/preflight.py --project . --format json --fail-on never")))
            XCTAssertTrue(audit.contains("/home/sparky-slave/Developer/GitHub/QuackCode"))
            XCTAssertTrue(audit.contains("Exit code: 1"))
            XCTAssertTrue(audit.contains("\"blocker\": 0"))
            XCTAssertTrue(audit.contains("\"warning\": 28"))
            XCTAssertTrue(audit.contains("\"manual\": 4"))
        } else {
            XCTAssertTrue(notRun)
            let lower = audit.lowercased()
            XCTAssertTrue(lower.contains("fail") || lower.contains("error"))
            XCTAssertTrue(audit.contains("§15") || lower.contains("checklist"))
            for forbidden in ["Scanner status: RAN", "\"blocker\": 0", "\"warning\":", "\"manual\":", "Exit code: 0", "```json"] {
                XCTAssertFalse(audit.contains(forbidden), "Rama NOT RUN no puede afirmar \(forbidden)")
            }
        }

        for token in [
            "BLOCKER", "WARNING", "MANUAL", t("/api/", "experi", "mental"), "brand", "false positive",
            "test-only", "PairServerSheet", "Allow camera access", "Add and connect",
            "--shots", "--asc-app", "ENT_USE", "swift-nio-ssh", "TLS", "Keychain",
            "CryptoKit", "demo account = false", "datingAndRelationships", "sharedLocation",
            "socialMedia", "messagingAndChat", "userGeneratedContent", "advertising",
            "logged-out", "558", "567", "109", "110", "review_notes.py",
            "guideline_watch.py", "ocr.swift", "rejection-log.template.md",
            "no encryption export-compliance check", "privacy-manifest", "IPv4", "README",
            "Xcode 27.1", "iOS 27", "--app-bundle", "codesign", "otool", "iPad",
            "iPhone Duo", "April 2027", "asc", "VoiceOver", "UI audit",
            "group.com.salva.QuackCode.shared", "ITSAppUsesNonExemptEncryption",
            "owner/legal", "exempt"
        ] {
            XCTAssertTrue(audit.contains(token), "Falta \(token) en review-audit.md")
        }

        let appstoreReadme = read("Docs/appstore/README.md")
        for token in ["review-audit.md", "manual", "Xcode", "App Store Connect", "export", "unverified"] {
            XCTAssertTrue(appstoreReadme.contains(token), "Falta \(token) en Docs/appstore/README.md")
        }

        let readme = read("README.md")
        let demoSection = slice(from: "### Built-in demo", to: "### Sections", in: readme)
        XCTAssertTrue(demoSection.contains("Use the demo page"), "La demo del navegador se rellena desde la hoja")
        XCTAssertFalse(demoSection.contains("prefilled"), "La hoja de Nuevo navegador empieza vacía")
        let notificationsSection = slice(from: "### Turn notifications", to: "### Permission notifications", in: readme)
        XCTAssertTrue(notificationsSection.contains("background task"), "Falta la tarea en segundo plano de los turnos")
        let privacy = slice(from: "## Privacy and App Store review", to: "## Checks", in: readme)
        for token in [
            "review-audit.md", "app-store-review-skill", "c388ce818f4b3cac8fa9b1c7965db2e4b56ea571",
            "v1.1.0", "preflight.py", "PRIVACY.md", "Docs/appstore/notas-de-revision.md",
            "Guideline 5.6", "Docs/appstore/README.md", "no feature flags",
            "remote configuration", "debug menus", "review detection", "manual", "unverified"
        ] {
            XCTAssertTrue(privacy.contains(token), "Falta \(token) en la sección de privacidad de README")
        }

        let evaluation = read("Docs/multi-harness-evaluation.md")
        guard let sprint8 = evaluation.range(of: "### Sprint 8"),
              let sprint9 = evaluation.range(of: "### Sprint 9"),
              let history = evaluation.range(of: "### Sprint history") else {
            XCTFail("Faltan secciones Sprint 8/9/history en la evaluación")
            return
        }
        XCTAssertLessThan(sprint8.lowerBound, sprint9.lowerBound)
        XCTAssertLessThan(sprint9.lowerBound, history.lowerBound)
        let sprint9Slice = slice(from: "### Sprint 9", to: "### Sprint history", in: evaluation)
        for token in [
            "Sprint 9", "F10", "AppStoreReadinessSourceTests",
            "testInfoPlistProjectIdentityAndCapabilities",
            "testUsageDescriptionsLocalizedAndSpecific",
            "testIconWidgetAndEntitlementsConsistent",
            "testPrivacyManifestRequiredReasonAPIsAndPolicy",
            "testNoTrackingAdsAnalyticsAccountsStoreKitOrAppleSignIn",
            "testReleaseHygieneAndNoPermissionSteeringOrDevFiles",
            "testAppStoreMetadataLimitsAndCurrentFeatureSet",
            "testAppReviewNotesEnglishSpanishAndCurrentFeatures",
            "testReviewAuditPolicyReadmeAndEvaluationEvidence",
            "558", "567", "109", "110", "preflight.py", "review-audit.md",
            "encabezado.md", "resultados-de-busqueda.md", "notas-de-revision.md",
            "PRIVACY.md", t("/api/", "experi", "mental"), "ENT_USE", "xcodebuild", "ASC",
            "OCR", "manual", "no S10"
        ] {
            XCTAssertTrue(sprint9Slice.contains(token), "Falta \(token) en la evaluación Sprint 9")
        }
        XCTAssertTrue(evaluation.contains("no S7"))
        XCTAssertTrue(evaluation.contains("## Research matrix"))
        XCTAssertTrue(evaluation.contains("## Verification"))

        let forbiddenSkillNames: Set<String> = [
            "preflight.py", "extra_checks.py", "review_notes.py", "guideline_watch.py",
            "ocr.swift", "SKILL.md", "CHANGELOG.md", "rejection-log.template.md",
            "field-tips.md", "guideline-4.3.md", "references"
        ]
        let names = Set(repositoryNames())
        for name in forbiddenSkillNames {
            XCTAssertFalse(names.contains(name), "Archivo del skill clonado en el repo: \(name)")
        }
    }
}

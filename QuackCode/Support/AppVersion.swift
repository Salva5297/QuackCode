import Foundation

/// The app's version as people see it in Settings and in support messages.
///
/// The marketing version sets the major line and the build number completes
/// the identifier: build 31 on version 1.x is version ID 1.31.
enum AppVersion {
    struct Info: Equatable, Sendable {
        let marketingVersion: String
        let buildNumber: String

        var identifier: String {
            AppVersion.identifier(version: marketingVersion, build: buildNumber)
        }
    }

    /// Builds the version ID from the marketing version and the build number.
    /// The major component is kept and the build number is appended: version
    /// 1.0 with build 31 gives 1.31. A missing build falls back to the version.
    static func identifier(version: String, build: String) -> String {
        let cleanVersion = version.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanBuild = build.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanBuild.isEmpty else { return cleanVersion }

        let buildPart = cleanBuild.split(separator: ".").first.map(String.init) ?? cleanBuild
        let normalizedBuild = Int(buildPart).map(String.init) ?? buildPart
        let major = cleanVersion.split(separator: ".").first.map(String.init) ?? ""
        guard !major.isEmpty else { return normalizedBuild }
        return "\(major).\(normalizedBuild)"
    }

    static func current(bundle: Bundle = .main) -> Info {
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        return Info(marketingVersion: version, buildNumber: build)
    }
}

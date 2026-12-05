import Foundation

/// The colour style chosen in Settings, without its colours: the part that does
/// not need SwiftUI, so the test package can check it. `ColorStyle` in
/// `ColorStyle.swift` adds the palettes.
enum ColorStyleChoice: String, CaseIterable, Identifiable {
    case opencode
    case quackCode

    static let storageKey = "opencode.colorStyle.v1"

    var id: String { rawValue }

    static func stored(defaults: UserDefaults = .standard) -> ColorStyleChoice {
        guard let raw = defaults.string(forKey: storageKey),
              let value = ColorStyleChoice(rawValue: raw)
        else {
            return .opencode
        }
        return value
    }

    func save(defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.storageKey)
    }

    var label: String {
        switch self {
        case .opencode: return "OpenCode"
        case .quackCode: return "QuackCode"
        }
    }
}

import Foundation

/// The colour style chosen in Settings, without its colours: the part that does
/// not need SwiftUI, so the test package can check it. `ColorStyle` in
/// `ColorStyle.swift` adds the palettes.
enum ColorStyleChoice: String, CaseIterable, Identifiable {
    case opencode
    case quackCode
    case terminal
    case nord
    case dracula
    case gruvbox
    case paper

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
        case .terminal: return "Terminal"
        case .nord: return "Nord"
        case .dracula: return L("Drácula", "Dracula")
        case .gruvbox: return "Gruvbox"
        case .paper: return L("Papel", "Paper")
        }
    }

    /// What the style is, in one line for Settings.
    var detail: String {
        switch self {
        case .opencode:
            return L("Negro, gris y azul neutros de OpenCode.", "OpenCode's neutral black, grey and blue.")
        case .quackCode:
            return L("Azul espacial y naranja del icono de QuackCode.", "Space blue and orange from the QuackCode icon.")
        case .terminal:
            return L("Verde de terminal clásica sobre negro.", "Classic terminal green on black.")
        case .nord:
            return L("Azules polares y grises fríos.", "Polar blues and cool greys.")
        case .dracula:
            return L("Morado, rosa y cian sobre gris oscuro.", "Purple, pink and cyan on dark grey.")
        case .gruvbox:
            return L("Madera cálida y ámbar.", "Warm wood and amber.")
        case .paper:
            return L("Papel claro y tinta oscura.", "Light paper and dark ink.")
        }
    }

    /// A light style also switches the system's status bar and controls to
    /// their light appearance.
    var isDark: Bool { self != .paper }
}

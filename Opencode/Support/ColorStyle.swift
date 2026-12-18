import SwiftUI

/// The colours of each style. `OCTheme` reads them, so the whole app follows
/// the choice in Settings as soon as it changes.
///
/// OpenCode is the site's neutral look. QuackCode takes its colours from the
/// icon: the night sky, the glowing blue and the orange of its bill. Terminal,
/// Nord, Dracula, Gruvbox and Paper add more palettes, with one light theme.
extension ColorStyleChoice {
    /// The palette in use. `OCTheme.style` holds the choice and is set from Settings.
    var palette: ColorPalette {
        switch self {
        case .opencode: return .opencode
        case .quackCode: return .quackCode
        case .terminal: return .terminal
        case .nord: return .nord
        case .dracula: return .dracula
        case .gruvbox: return .gruvbox
        case .paper: return .paper
        }
    }
}

/// The colours one style uses. Values come from the style's own source: the
/// site for OpenCode, the icon's pixels for QuackCode, and the classic
/// palettes they are named after for the rest.
struct ColorPalette {
    let canvas: Color
    let surface: Color
    let surfaceRaised: Color
    let surfaceButton: Color
    let chip: Color

    let textBright: Color
    let textPrimary: Color
    let textSecondary: Color
    let textMuted: Color
    let textFaint: Color

    let border: Color
    let borderSoft: Color

    let accent: Color
    let amber: Color
    let green: Color
    let red: Color
    let isDark: Bool

    static let opencode = ColorPalette(
        canvas: Color(hex: 0x0A0A0A),
        surface: Color(hex: 0x121212),
        surfaceRaised: Color(hex: 0x171717),
        surfaceButton: Color(hex: 0x1F1F1F),
        chip: Color(hex: 0x262626),
        textBright: Color(hex: 0xFAFAFA),
        textPrimary: Color(hex: 0xEDEDED),
        textSecondary: Color(hex: 0xA3A3A3),
        textMuted: Color(hex: 0x737373),
        textFaint: Color(hex: 0x525252),
        border: Color(hex: 0x262626),
        borderSoft: Color(hex: 0x1F1F1F),
        accent: Color(hex: 0x3B82F6),
        amber: Color(hex: 0xC9A227),
        green: Color(hex: 0x22C55E),
        red: Color(hex: 0xEF4444),
        isDark: true
    )

    /// Colours sampled from QuackCode.png: the deep night blue of the sky and
    /// the cyan glow for the canvas, the icon's blue for the accent, its orange
    /// bill for the amber, and its white suit for the bright text.
    static let quackCode = ColorPalette(
        canvas: Color(hex: 0x000C3D),
        surface: Color(hex: 0x00174F),
        surfaceRaised: Color(hex: 0x002064),
        surfaceButton: Color(hex: 0x0046C1),
        chip: Color(hex: 0x0067C2),
        textBright: Color(hex: 0xFDFDF8),
        textPrimary: Color(hex: 0xE1D6DB),
        textSecondary: Color(hex: 0xB2C8DE),
        textMuted: Color(hex: 0x7FA6CC),
        textFaint: Color(hex: 0x4F7AA8),
        border: Color(hex: 0x0067C2),
        borderSoft: Color(hex: 0x00308A),
        accent: Color(hex: 0x009BFE),
        amber: Color(hex: 0xFEAC00),
        green: Color(hex: 0x22C55E),
        red: Color(hex: 0xEF4444),
        isDark: true
    )

    /// Classic green phosphor terminal on black.
    static let terminal = ColorPalette(
        canvas: Color(hex: 0x020A05),
        surface: Color(hex: 0x04120A),
        surfaceRaised: Color(hex: 0x061A0F),
        surfaceButton: Color(hex: 0x0B2B18),
        chip: Color(hex: 0x103A22),
        textBright: Color(hex: 0xD9FFE3),
        textPrimary: Color(hex: 0xB8F5C8),
        textSecondary: Color(hex: 0x7ED89B),
        textMuted: Color(hex: 0x4E9E6B),
        textFaint: Color(hex: 0x2F6B46),
        border: Color(hex: 0x1B4A2E),
        borderSoft: Color(hex: 0x0F2E1D),
        accent: Color(hex: 0x22C55E),
        amber: Color(hex: 0xEAB308),
        green: Color(hex: 0x4ADE80),
        red: Color(hex: 0xF87171),
        isDark: true
    )

    /// Nord: polar blues and cool greys.
    static let nord = ColorPalette(
        canvas: Color(hex: 0x2E3440),
        surface: Color(hex: 0x3B4252),
        surfaceRaised: Color(hex: 0x434C5E),
        surfaceButton: Color(hex: 0x4C566A),
        chip: Color(hex: 0x5E81AC),
        textBright: Color(hex: 0xECEFF4),
        textPrimary: Color(hex: 0xE5E9F0),
        textSecondary: Color(hex: 0xD8DEE9),
        textMuted: Color(hex: 0xA3ABB8),
        textFaint: Color(hex: 0x7B88A1),
        border: Color(hex: 0x4C566A),
        borderSoft: Color(hex: 0x434C5E),
        accent: Color(hex: 0x88C0D0),
        amber: Color(hex: 0xEBCB8B),
        green: Color(hex: 0xA3BE8C),
        red: Color(hex: 0xBF616A),
        isDark: true
    )

    /// Dracula: purple, pink and cyan on dark grey.
    static let dracula = ColorPalette(
        canvas: Color(hex: 0x282A36),
        surface: Color(hex: 0x2F3140),
        surfaceRaised: Color(hex: 0x373A4B),
        surfaceButton: Color(hex: 0x44475A),
        chip: Color(hex: 0x4B4E63),
        textBright: Color(hex: 0xF8F8F2),
        textPrimary: Color(hex: 0xF8F8F2),
        textSecondary: Color(hex: 0xCFCFE0),
        textMuted: Color(hex: 0x8C8DA8),
        textFaint: Color(hex: 0x6272A4),
        border: Color(hex: 0x44475A),
        borderSoft: Color(hex: 0x373A4B),
        accent: Color(hex: 0xBD93F9),
        amber: Color(hex: 0xFFB86C),
        green: Color(hex: 0x50FA7B),
        red: Color(hex: 0xFF5555),
        isDark: true
    )

    /// Gruvbox: warm wood and amber tones.
    static let gruvbox = ColorPalette(
        canvas: Color(hex: 0x1D2021),
        surface: Color(hex: 0x282828),
        surfaceRaised: Color(hex: 0x32302F),
        surfaceButton: Color(hex: 0x3C3836),
        chip: Color(hex: 0x504945),
        textBright: Color(hex: 0xFBF1C7),
        textPrimary: Color(hex: 0xEBDBB2),
        textSecondary: Color(hex: 0xD5C4A1),
        textMuted: Color(hex: 0xA89984),
        textFaint: Color(hex: 0x7C6F64),
        border: Color(hex: 0x504945),
        borderSoft: Color(hex: 0x3C3836),
        accent: Color(hex: 0x83A598),
        amber: Color(hex: 0xD79921),
        green: Color(hex: 0xB8BB26),
        red: Color(hex: 0xFB4934),
        isDark: true
    )

    /// Paper: the only light theme, with dark ink on warm paper.
    static let paper = ColorPalette(
        canvas: Color(hex: 0xF7F4EC),
        surface: Color(hex: 0xFFFDF8),
        surfaceRaised: Color(hex: 0xFFFFFF),
        surfaceButton: Color(hex: 0xE9E3D5),
        chip: Color(hex: 0xDDD5C3),
        textBright: Color(hex: 0x1E1B16),
        textPrimary: Color(hex: 0x2C2720),
        textSecondary: Color(hex: 0x5A5144),
        textMuted: Color(hex: 0x7D7260),
        textFaint: Color(hex: 0xA59882),
        border: Color(hex: 0xD5CCB9),
        borderSoft: Color(hex: 0xE7DFCF),
        accent: Color(hex: 0x2563EB),
        amber: Color(hex: 0xB45309),
        green: Color(hex: 0x15803D),
        red: Color(hex: 0xDC2626),
        isDark: false
    )
}

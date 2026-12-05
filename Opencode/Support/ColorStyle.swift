import SwiftUI

/// The colours of each style. `OCTheme` reads them, so the whole app follows
/// the choice in Settings as soon as it changes.
///
/// OpenCode is the site's neutral look. QuackCode takes its colours from the
/// icon: the night sky, the glowing blue and the orange of its bill.
extension ColorStyleChoice {
    /// The palette in use. `OCTheme.style` holds the choice and is set from Settings.
    var palette: ColorPalette {
        switch self {
        case .opencode: return .opencode
        case .quackCode: return .quackCode
        }
    }
}

/// The colours one style uses. Values come from the style's own source: the
/// site for OpenCode, the icon's pixels for QuackCode.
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
        red: Color(hex: 0xEF4444)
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
        red: Color(hex: 0xEF4444)
    )
}

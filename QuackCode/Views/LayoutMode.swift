import CoreGraphics

enum LayoutMode: Equatable {
    case folded
    case semiOpen
    case open

    /// The outer display is compact in both orientations. On the inner display
    /// only a wide landscape window shows a second pane beside the active tab:
    /// a tall portrait window or a compact screen shows the active tab alone.
    static func resolve(
        width: CGFloat,
        height: CGFloat,
        compactWidth: Bool
    ) -> LayoutMode {
        if compactWidth || width < 560 {
            return .folded
        }
        if width < 900 || width <= height {
            return .semiOpen
        }
        return .open
    }

    var label: String {
        switch self {
        case .folded:
            return L("Pantalla externa", "Outer display")
        case .semiOpen:
            return L("Pantalla vertical", "Portrait display")
        case .open:
            return L("Abierto", "Open")
        }
    }
}

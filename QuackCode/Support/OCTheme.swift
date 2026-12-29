import SwiftUI
import Observation

/// The chosen palette, observable so every view that reads `OCTheme`'s colours
/// is drawn again as soon as the style changes in Settings.
@Observable
final class OCThemeStore {
    static let shared = OCThemeStore()
    var style: ColorStyleChoice = ColorStyleChoice.stored()
    private init() {}
}

/// Visual identity taken from OpenCode v2's site: near-black canvas, a single
/// monospaced typeface, 1 px rules instead of shadows, almost square corners
/// and one blue accent used sparingly.
enum OCTheme {
    /// The colour style chosen in Settings. The palette below is read from it,
    /// so every view that uses `OCTheme` changes with the style.
    static var style: ColorStyleChoice {
        get { OCThemeStore.shared.style }
        set { OCThemeStore.shared.style = newValue }
    }

    /// The palette is dark: the system controls and status bar stay light.
    /// Paper is the light one and switches them to their light appearance.
    static var isDark: Bool { style.palette.isDark }

    // Surfaces (the site's neutral scale, or the icon's night sky)
    static var canvas: Color { style.palette.canvas }
    static var surface: Color { style.palette.surface }
    static var surfaceRaised: Color { style.palette.surfaceRaised }
    static var surfaceButton: Color { style.palette.surfaceButton }
    static var chip: Color { style.palette.chip }

    // Text
    static var textBright: Color { style.palette.textBright }
    static var textPrimary: Color { style.palette.textPrimary }
    static var textSecondary: Color { style.palette.textSecondary }
    static var textMuted: Color { style.palette.textMuted }
    static var textFaint: Color { style.palette.textFaint }

    // Borders
    static var border: Color { style.palette.border }
    static var borderSoft: Color { style.palette.borderSoft }

    // Functional accents
    static var accent: Color { style.palette.accent }
    static var amber: Color { style.palette.amber }
    static var green: Color { style.palette.green }
    static var red: Color { style.palette.red }

    // Radii
    static let radiusChip: CGFloat = 3
    static let radiusControl: CGFloat = 4
    static let radiusPanel: CGFloat = 6

    // Spacing scale: every gap in the app comes from here, so the rhythm is
    // the same in the chat, the forms and the sheets.
    static let spaceXS: CGFloat = 4
    static let spaceS: CGFloat = 8
    static let spaceM: CGFloat = 12
    static let spaceL: CGFloat = 16
    static let spaceXL: CGFloat = 20

    // Hit areas: the site's controls are small, so the visible box stays small
    // and the tap target grows around it, up to 44 pt as iOS asks.
    static let tapTarget: CGFloat = 44
    static let controlHeight: CGFloat = 30

    // Typography: all of the site's UI is monospaced
    static func mono(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

// MARK: - Shared components

/// Uppercase label with tracking, as on the site.
struct OCEyebrow: View {
    let text: String

    var body: some View {
        Text(text)
            .font(OCTheme.mono(10, weight: .semibold))
            .textCase(.uppercase)
            .tracking(1.3)
            .foregroundStyle(OCTheme.textMuted)
    }
}

/// OpenCode's glyph: an outlined rectangle with a solid lower half.
struct OCMark: View {
    var size: CGFloat = 15

    var body: some View {
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .stroke(OCTheme.textBright, lineWidth: 1.3)
                .frame(width: size * 0.72, height: size)

            RoundedRectangle(cornerRadius: 0.5, style: .continuous)
                .fill(OCTheme.textBright)
                .frame(width: size * 0.4, height: size * 0.52)
                .padding(.bottom, size * 0.14)
        }
        .frame(width: size * 0.72, height: size)
        .accessibilityHidden(true)
    }
}

struct OCStatusDot: View {
    var color: Color = OCTheme.green
    var size: CGFloat = 5

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .overlay(
                Circle()
                    .stroke(color.opacity(0.28), lineWidth: size >= 5 ? 2 : 1)
                    .padding(-2)
            )
            .accessibilityHidden(true)
    }
}

struct OCDivider: View {
    var body: some View {
        Rectangle()
            .fill(OCTheme.borderSoft)
            .frame(height: 1)
    }
}

/// Uppercase section label with a hairline that carries the eye to the end of
/// the row. It is the same header in forms, lists and empty states.
struct OCSectionHeader: View {
    let title: String

    var body: some View {
        HStack(spacing: OCTheme.spaceS) {
            OCEyebrow(text: title)
            Rectangle()
                .fill(OCTheme.borderSoft)
                .frame(height: 1)
        }
        .accessibilityAddTraits(.isHeader)
    }
}

/// Small symbol in a bordered tile, used by empty states and panel rows.
struct OCIconBadge: View {
    let symbol: String
    var size: CGFloat = 34
    var tint: Color = OCTheme.accent

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.4, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: OCTheme.radiusPanel, style: .continuous)
                    .fill(OCTheme.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: OCTheme.radiusPanel, style: .continuous)
                    .stroke(OCTheme.border, lineWidth: 1)
            )
            .accessibilityHidden(true)
    }
}

/// One tappable row of an empty state or a starting panel: symbol, title,
/// optional detail and a chevron, in a panel that responds to the press.
struct OCActionRow: View {
    let symbol: String
    let title: String
    var detail: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: OCTheme.spaceM) {
                OCIconBadge(symbol: symbol, size: 32, tint: OCTheme.accent)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(OCTheme.mono(12, weight: .medium))
                        .foregroundStyle(OCTheme.textPrimary)
                        .lineLimit(2)

                    if let detail, !detail.isEmpty {
                        Text(detail)
                            .font(OCTheme.mono(10))
                            .foregroundStyle(OCTheme.textMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer(minLength: OCTheme.spaceXS)

                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(OCTheme.textFaint)
            }
            .padding(.horizontal, OCTheme.spaceM)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: OCTheme.tapTarget, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: OCTheme.radiusPanel, style: .continuous)
                    .fill(OCTheme.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: OCTheme.radiusPanel, style: .continuous)
                    .stroke(OCTheme.borderSoft, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

extension View {
    /// The app's panel surface: a rounded fill, a hairline border and a faint
    /// top edge that separates layers without a shadow.
    func ocPanel(
        fill: Color = OCTheme.surface,
        border: Color = OCTheme.border,
        radius: CGFloat = OCTheme.radiusPanel
    ) -> some View {
        self
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(fill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(border, lineWidth: 1)
            )
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(OCTheme.textBright.opacity(0.04))
                    .frame(height: 1)
                    .padding(.horizontal, radius + 2)
            }
    }
}

struct OCPrimaryButtonStyle: ButtonStyle {
    var fullWidth = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(OCTheme.mono(12, weight: .medium))
            .foregroundStyle(OCTheme.canvas)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .padding(.horizontal, OCTheme.spaceM)
            .padding(.vertical, 8)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .frame(minHeight: OCTheme.controlHeight + 4)
            .background(
                RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                    .fill(configuration.isPressed ? OCTheme.textPrimary : OCTheme.textBright)
            )
            .overlay(
                RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                    .stroke(OCTheme.textBright.opacity(configuration.isPressed ? 0 : 0.18), lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.92 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(
                RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
            )
    }
}

struct OCSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(OCTheme.mono(12, weight: .medium))
            .foregroundStyle(OCTheme.textPrimary)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .padding(.horizontal, OCTheme.spaceM)
            .padding(.vertical, 8)
            .frame(minHeight: OCTheme.controlHeight)
            .background(
                RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                    .fill(configuration.isPressed ? OCTheme.chip : OCTheme.surfaceButton)
            )
            .overlay(
                RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                    .stroke(OCTheme.border.opacity(configuration.isPressed ? 1 : 0.75), lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(
                RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
            )
    }
}

struct OCGhostButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(OCTheme.mono(11, weight: .semibold))
            .textCase(.uppercase)
            .tracking(0.8)
            .foregroundStyle(configuration.isPressed ? OCTheme.textBright : OCTheme.textSecondary)
            .lineLimit(1)
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .frame(minHeight: OCTheme.controlHeight)
            .background(
                RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                    .fill(configuration.isPressed ? OCTheme.surfaceButton : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                    .stroke(configuration.isPressed ? OCTheme.textMuted.opacity(0.55) : OCTheme.border, lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(
                RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
            )
    }
}

/// Settings screen with the site's same grid: sections with an uppercase label
/// and panels with a border.
struct OCFormSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: OCTheme.spaceS) {
            OCSectionHeader(title: title)

            VStack(alignment: .leading, spacing: OCTheme.spaceM) {
                content
            }
            .padding(OCTheme.spaceL)
            .frame(maxWidth: .infinity, alignment: .leading)
            .ocPanel()
        }
    }
}

/// The site's text field: #171717 fill, radius 4, with an accent ring while
/// it has the focus so the active field is obvious in every form.
struct OCTextField: View {
    let placeholder: String
    @Binding var text: String
    var keyboard: UIKeyboardType = .default
    var secure = false
    @FocusState private var isFocused: Bool

    var body: some View {
        Group {
            if secure {
                SecureField(placeholder, text: $text)
            } else {
                TextField(placeholder, text: $text)
            }
        }
        .focused($isFocused)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .keyboardType(keyboard)
        .font(OCTheme.mono(13))
        .foregroundStyle(OCTheme.textPrimary)
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                .fill(OCTheme.surfaceRaised)
        )
        .overlay(
            RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                .stroke(isFocused ? OCTheme.accent.opacity(0.85) : OCTheme.borderSoft, lineWidth: 1)
        )
        .animation(.easeOut(duration: 0.15), value: isFocused)
    }
}

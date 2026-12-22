import SwiftUI

/// One board with the active server's OpenCode chats and every local chat.
struct HarnessBoardSheet: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    var onNewLocal: () -> Void = {}

    var body: some View {
        let items = app.harnessBoardItems()
        NavigationStack {
            ZStack {
                OCTheme.canvas.ignoresSafeArea()
                ScrollView {
                    if items.isEmpty {
                        emptyState
                    } else {
                        LazyVStack(alignment: .leading, spacing: 18) {
                            ForEach(HarnessBoardBuilder.grouped(items), id: \.presence) { section in
                                sectionView(section)
                            }
                        }
                        .padding(18)
                    }
                }
            }
            .navigationTitle(app.t("Arneses", "Harnesses"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    closeButton
                }
            }
            .toolbarBackground(OCTheme.canvas, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(OCTheme.isDark ? .dark : .light, for: .navigationBar)
        }
        .presentationBackground(OCTheme.canvas)
        .accessibilityIdentifier("harness.board")
    }

    private var closeButton: some View {
        Button {
            dismiss()
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .semibold))
                .frame(width: OCTheme.tapTarget, height: OCTheme.tapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(OCGhostButtonStyle())
        .accessibilityLabel(app.t("Cerrar", "Close"))
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 12) {
            OCEyebrow(text: HarnessBoardCopy.emptyEyebrow)
            Text(HarnessBoardCopy.emptyMessage)
                .font(OCTheme.mono(12))
                .foregroundStyle(OCTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 8) {
                if app.client != nil {
                    Button(HarnessBoardCopy.newSessionLabel) {
                        dismiss()
                        Task { await app.newChat() }
                    }
                    .buttonStyle(OCPrimaryButtonStyle(fullWidth: true))
                }

                Button(HarnessBoardCopy.localChatLabel) {
                    dismiss()
                    onNewLocal()
                }
                .buttonStyle(OCSecondaryButtonStyle())
                .accessibilityIdentifier("harness.board.newLocal")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: OCTheme.radiusPanel, style: .continuous)
                .fill(OCTheme.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: OCTheme.radiusPanel, style: .continuous)
                .stroke(OCTheme.borderSoft, lineWidth: 1)
        )
        .padding(18)
    }

    private func sectionView(_ section: HarnessBoardSection) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                OCEyebrow(text: HarnessBoardBuilder.presenceLabel(section.presence).uppercased())
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(section.items.count)")
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.textMuted)
            }

            VStack(alignment: .leading, spacing: 8) {
                ForEach(section.items) { item in
                    row(item)
                }
            }
        }
    }

    private func row(_ item: HarnessBoardItem) -> some View {
        Button {
            Haptics.tap()
            dismiss()
            app.openHarness(item.target)
        } label: {
            HStack(alignment: .center, spacing: 10) {
                glyph(item.presence)

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.harnessLabel.uppercased())
                        .font(OCTheme.mono(10, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(OCTheme.textMuted)
                        .lineLimit(1)
                    Text(item.title)
                        .font(OCTheme.mono(12, weight: .medium))
                        .foregroundStyle(OCTheme.textBright)
                        .lineLimit(1)
                    if let subtitle = item.subtitle {
                        Text(subtitle)
                            .font(OCTheme.mono(10))
                            .foregroundStyle(OCTheme.textMuted)
                            .lineLimit(1)
                    }
                    if let detail = item.detail {
                        Text(detail)
                            .font(OCTheme.mono(10))
                            .foregroundStyle(OCTheme.amber)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)
                trailing(item)
            }
            .padding(10)
            .frame(
                maxWidth: .infinity,
                minHeight: max(56, OCTheme.tapTarget),
                alignment: .leading
            )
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
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(item))
        .accessibilityValue(accessibilityValue(item))
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private func glyph(_ presence: HarnessPresence) -> some View {
        Group {
            switch presence {
            case .needsYou:
                Image(systemName: "questionmark.circle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(OCTheme.amber)
            case .working:
                ProgressView().controlSize(.mini).tint(OCTheme.amber)
            case .done:
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(OCTheme.green)
            case .failed:
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(OCTheme.red)
            case .idle:
                OCStatusDot(color: OCTheme.textFaint, size: 6)
            }
        }
        .frame(width: 16, height: 16)
    }

    @ViewBuilder
    private func trailing(_ item: HarnessBoardItem) -> some View {
        if item.unread > 0 {
            Text("\(item.unread)")
                .font(OCTheme.mono(10, weight: .semibold))
                .foregroundStyle(OCTheme.textBright)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(OCTheme.chip))
        } else if let rate = item.rate {
            Text(LocalFormat.rate(rate))
                .font(OCTheme.mono(11))
                .foregroundStyle(OCTheme.textSecondary)
        }
    }

    private func accessibilityLabel(_ item: HarnessBoardItem) -> String {
        "\(item.title), \(HarnessBoardBuilder.presenceLabel(item.presence)), \(item.harnessLabel)"
    }

    private func accessibilityValue(_ item: HarnessBoardItem) -> String {
        if let detail = item.detail {
            return detail
        }
        if item.unread > 0 {
            return app.t("\(item.unread) mensajes sin leer", "\(item.unread) unread messages")
        }
        if let rate = item.rate {
            return LocalFormat.rate(rate)
        }
        return ""
    }
}

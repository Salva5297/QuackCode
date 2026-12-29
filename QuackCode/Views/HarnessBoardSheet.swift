import SwiftUI

/// One board with the active server's OpenCode chats and every local chat.
struct HarnessBoardSheet: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    var onNewLocal: () -> Void = {}

    @State private var isSelecting = false
    @State private var selection: Set<String> = []
    @State private var pendingDeletion: HarnessBoardItem?
    @State private var confirmingSelectionDeletion = false

    var body: some View {
        let items = app.harnessBoardItems()
        let removableIDs = items.filter { $0.isRemovable }.map(\.id)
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
            .safeAreaInset(edge: .bottom) {
                if isSelecting {
                    selectionBar(removableIDs: removableIDs)
                }
            }
            .navigationTitle(app.t("Arneses", "Harnesses"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !removableIDs.isEmpty {
                        Button(isSelecting
                            ? HarnessBoardCopy.doneLabel
                            : HarnessBoardCopy.selectLabel) {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                isSelecting.toggle()
                                if !isSelecting { selection.removeAll() }
                            }
                        }
                        .accessibilityIdentifier("harness.board.select")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    closeButton
                }
            }
            .toolbarBackground(OCTheme.canvas, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(OCTheme.isDark ? .dark : .light, for: .navigationBar)
            .alert(
                HarnessBoardCopy.deleteConfirmTitle,
                isPresented: Binding(
                    get: { pendingDeletion != nil },
                    set: { if !$0 { pendingDeletion = nil } }
                ),
                presenting: pendingDeletion
            ) { item in
                Button(HarnessBoardCopy.deleteLabel, role: .destructive) {
                    delete(item)
                }
                Button(app.t("Cancelar", "Cancel"), role: .cancel) {
                    pendingDeletion = nil
                }
            } message: { item in
                Text("«\(item.title)». \(HarnessBoardCopy.deleteConfirmMessage)")
            }
            .alert(
                HarnessBoardCopy.deleteSelectionConfirmTitle(selection.count),
                isPresented: $confirmingSelectionDeletion
            ) {
                Button(HarnessBoardCopy.deleteLabel, role: .destructive) {
                    deleteSelection()
                }
                Button(app.t("Cancelar", "Cancel"), role: .cancel) {}
            } message: {
                Text(HarnessBoardCopy.deleteSelectionMessage)
            }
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
        .accessibilityLabel(app.t("Cerrar", "Close"))
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: OCTheme.spaceM) {
            HStack(alignment: .top, spacing: OCTheme.spaceM) {
                OCIconBadge(symbol: "square.grid.2x2", size: 38)

                VStack(alignment: .leading, spacing: 4) {
                    OCEyebrow(text: HarnessBoardCopy.emptyEyebrow)
                    Text(HarnessBoardCopy.emptyMessage)
                        .font(OCTheme.mono(12))
                        .foregroundStyle(OCTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: OCTheme.spaceS) {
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
        .padding(OCTheme.spaceL)
        .frame(maxWidth: .infinity, alignment: .leading)
        .ocPanel(fill: OCTheme.surface, border: OCTheme.borderSoft, radius: OCTheme.radiusPanel)
        .padding(18)
    }

    private func selectionBar(removableIDs: [String]) -> some View {
        HStack(spacing: 8) {
            Text(HarnessBoardCopy.selectionCountLabel(selection.count))
                .font(OCTheme.mono(10))
                .foregroundStyle(OCTheme.textSecondary)

            Spacer(minLength: 0)

            Button(selection.count == removableIDs.count
                ? HarnessBoardCopy.selectNoneLabel
                : HarnessBoardCopy.selectAllLabel) {
                selection = selection.count == removableIDs.count
                    ? []
                    : Set(removableIDs)
                Haptics.selection()
            }
            .buttonStyle(OCGhostButtonStyle())

            Button(selection.isEmpty
                ? HarnessBoardCopy.deleteLabel
                : HarnessBoardCopy.deleteCountLabel(selection.count)) {
                confirmingSelectionDeletion = true
            }
            .buttonStyle(OCSecondaryButtonStyle())
            .disabled(selection.isEmpty)
            .accessibilityIdentifier("harness.board.deleteSelection")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(OCTheme.surface.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) {
            Rectangle()
                .fill(OCTheme.borderSoft)
                .frame(height: 1)
        }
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
        HStack(alignment: .center, spacing: 6) {
            Button {
                if isSelecting {
                    if item.isRemovable {
                        Haptics.selection()
                        toggleSelection(item.id)
                    }
                } else {
                    Haptics.tap()
                    dismiss()
                    app.openHarness(item.target)
                }
            } label: {
                HStack(alignment: .center, spacing: 10) {
                    if isSelecting && item.isRemovable {
                        Image(systemName: selection.contains(item.id) ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(selection.contains(item.id) ? OCTheme.accent : OCTheme.textFaint)
                    }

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

            if !isSelecting && item.isRemovable {
                Button {
                    Haptics.selection()
                    pendingDeletion = item
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(OCTheme.textMuted)
                        .frame(width: OCTheme.tapTarget, height: OCTheme.tapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(HarnessBoardCopy.deleteRowLabel)
                .accessibilityIdentifier("harness.board.delete")
            }
        }
        .opacity(isSelecting && !item.isRemovable ? 0.45 : 1)
    }

    private func toggleSelection(_ id: String) {
        if selection.contains(id) {
            selection.remove(id)
        } else {
            selection.insert(id)
        }
    }

    private func delete(_ item: HarnessBoardItem) {
        app.deleteHarnessBoardItem(item)
        selection.remove(item.id)
        pendingDeletion = nil
        Haptics.success()
    }

    private func deleteSelection() {
        let targets = app.harnessBoardItems().filter {
            selection.contains($0.id) && $0.isRemovable
        }
        guard !targets.isEmpty else { return }
        for item in targets {
            app.deleteHarnessBoardItem(item)
        }
        selection.removeAll()
        isSelecting = false
        Haptics.success()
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

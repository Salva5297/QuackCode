import SwiftUI

/// Horizontal roster of the subagents working for a chat. Tapping a chip
/// focuses or opens its child session tab.
struct SubagentBar: View {
    @EnvironmentObject private var app: AppModel
    @ObservedObject var chat: ChatSessionModel

    private var workingCount: Int {
        chat.subagentItems.filter { $0.status == .working }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                OCEyebrow(text: app.t("Subagentes", "Subagents"))
                    .accessibilityAddTraits(.isHeader)
                Text(app.t("\(workingCount) trabajando", "\(workingCount) working")).font(OCTheme.mono(10)).foregroundStyle(OCTheme.textMuted)
                Spacer(minLength: 0)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(chat.subagentItems) { entry in
                        chip(entry)
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(OCTheme.canvas)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(app.t("Subagentes", "Subagents"))
        .accessibilityIdentifier("chat.subagents")
    }

    private func chip(_ entry: SubagentEntry) -> some View {
        Button {
            Task {
                await app.openSubagent(
                    sessionID: entry.id,
                    title: entry.title,
                    parentID: entry.parentID
                )
            }
        } label: {
            HStack(spacing: 5) {
                glyph(for: entry.status)
                VStack(alignment: .leading, spacing: 1) {
                    Text(SubagentRoster.displayName(entry)).font(OCTheme.mono(11, weight: .medium)).foregroundStyle(OCTheme.textBright)
                    Text("\(SubagentRoster.shortID(entry.id)) · \(SubagentRoster.statusLabel(entry.status))").font(OCTheme.mono(10)).foregroundStyle(OCTheme.textMuted)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .frame(minHeight: OCTheme.tapTarget)
            .background(
                RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                    .fill(OCTheme.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                    .stroke(OCTheme.borderSoft, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(SubagentRoster.displayName(entry)), \(SubagentRoster.statusLabel(entry.status)), \(entry.id)")
        .accessibilityHint(app.t("Abre la sesión del subagente", "Opens the subagent session"))
        .accessibilityIdentifier("chat.subagent.\(entry.id)")
    }

    @ViewBuilder
    private func glyph(for status: SubagentStatus) -> some View {
        switch status {
        case .working:
            ProgressView().controlSize(.mini).tint(OCTheme.amber)
        case .completed:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(OCTheme.green)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(OCTheme.red)
        }
    }
}

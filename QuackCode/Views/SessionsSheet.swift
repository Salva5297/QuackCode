import SwiftUI
import UIKit

/// Sessions that already exist on the server: they open in their tab, or the tab
/// is focused if it was already open.
struct SessionsSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var sessions: [ServerSession] = []
    @State private var loading = false
    /// Why the list could not be read or a session could not be deleted: it
    /// is kept as a failure or a message in both languages so its text
    /// follows a change of language.
    @State private var error: SheetError?
    @State private var pendingDeletion: ServerSession?

    /// Multiple selection to delete several sessions at once.
    @State private var isSelecting = false
    @State private var selection: Set<String> = []
    @State private var confirmingSelectionDeletion = false

    private enum SheetError {
        case message(String, String)
        case lastServerFailure
        case deleteFailed([String])
        case failure(Error)
    }

    private var errorText: String? {
        switch error {
        case .none:
            return nil
        case .message(let spanish, let english):
            return model.t(spanish, english)
        case .lastServerFailure:
            return model.lastError ?? model.t(
                "No se pudo borrar la sesión.",
                "Could not delete the session."
            )
        case .deleteFailed(let failed):
            return model.t(
                "No se pudieron borrar: \(failed.joined(separator: ", ")).",
                "Could not delete: \(failed.joined(separator: ", "))."
            )
        case .failure(let error):
            return ErrorText.localized(error)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                OCTheme.canvas.ignoresSafeArea()

                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 4) {
                            OCEyebrow(text: model.t("Servidor", "Server"))
                            Text(model.t("Sesiones", "Sessions"))
                                .font(OCTheme.mono(20))
                                .foregroundStyle(OCTheme.textBright)
                        }

                        Spacer()

                        Button(model.t("Cerrar", "Close")) { dismiss() }
                            .buttonStyle(OCGhostButtonStyle())
                    }

                    HStack(spacing: 8) {
                        Button(model.t("Nueva sesión", "New session")) {
                            Task {
                                await model.newChat()
                                dismiss()
                            }
                        }
                        .buttonStyle(OCPrimaryButtonStyle())

                        Button(loading
                            ? model.t("Cargando…", "Loading…")
                            : model.t("Actualizar", "Reload")) {
                            Task { await load() }
                        }
                        .buttonStyle(OCSecondaryButtonStyle())
                        .disabled(loading)

                        Spacer(minLength: 0)

                        if !sessions.isEmpty {
                            Button(isSelecting
                                ? model.t("Hecho", "Done")
                                : model.t("Seleccionar", "Select")) {
                                withAnimation(.easeInOut(duration: 0.15)) {
                                    isSelecting.toggle()
                                    if !isSelecting { selection.removeAll() }
                                }
                            }
                            .buttonStyle(OCGhostButtonStyle())
                        }
                    }

                    if let errorText {
                        Text(errorText)
                            .font(OCTheme.mono(11))
                            .foregroundStyle(OCTheme.amber)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if sessions.isEmpty && !loading && errorText == nil {
                        VStack(spacing: OCTheme.spaceM) {
                            OCIconBadge(symbol: "list.bullet", size: 38, tint: OCTheme.textMuted)

                            Text(model.t(
                                "El servidor no tiene sesiones todavía.",
                                "The server has no sessions yet."
                            ))
                            .font(OCTheme.mono(12))
                            .foregroundStyle(OCTheme.textSecondary)
                            .multilineTextAlignment(.center)
                        }
                        .padding(OCTheme.spaceXL)
                        .frame(maxWidth: .infinity, alignment: .center)
                    }

                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: OCTheme.spaceS) {
                            ForEach(sessions, id: \.id) { session in
                                sessionRow(session)
                            }
                        }
                    }

                    if isSelecting {
                        selectionBar
                    } else if !sessions.isEmpty {
                        Text(model.t(
                            "Mantén pulsada una sesión para copiar su identificador, seleccionar varias o borrarla.",
                            "Long-press a session to copy its identifier, select several or delete it."
                        ))
                            .font(OCTheme.mono(9))
                            .foregroundStyle(OCTheme.textFaint)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(18)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .task {
                await load()
            }
            .alert(
                model.t("¿Borrar la sesión?", "Delete the session?"),
                isPresented: Binding(
                    get: { pendingDeletion != nil },
                    set: { if !$0 { pendingDeletion = nil } }
                ),
                presenting: pendingDeletion
            ) { session in
                Button(model.t("Borrar", "Delete"), role: .destructive) {
                    Task { await delete(session) }
                }
                Button(model.t("Cancelar", "Cancel"), role: .cancel) {
                    pendingDeletion = nil
                }
            } message: { session in
                Text(model.t(
                    "Se elimina «\(displayTitle(session))» del servidor junto con sus sesiones hijas. No se puede deshacer.",
                    "“\(displayTitle(session))” is removed from the server along with its child sessions. It cannot be undone."
                ))
            }
        }
    }

    /// Multiple-selection bar: how many are marked and the delete action.
    private var selectionBar: some View {
        HStack(spacing: 8) {
            Text(selectionCountLabel)
                .font(OCTheme.mono(10))
                .foregroundStyle(OCTheme.textSecondary)

            Spacer(minLength: 0)

            Button(selection.count == sessions.count
                ? model.t("Ninguna", "None")
                : model.t("Todas", "All")) {
                selection = selection.count == sessions.count
                    ? []
                    : Set(sessions.map(\.id))
                Haptics.selection()
            }
            .buttonStyle(OCGhostButtonStyle())

            Button(selection.isEmpty
                ? model.t("Borrar", "Delete")
                : model.t("Borrar (\(selection.count))", "Delete (\(selection.count))")) {
                confirmingSelectionDeletion = true
            }
            .buttonStyle(OCSecondaryButtonStyle())
            .disabled(selection.isEmpty)
        }
        .padding(.top, 4)
        .alert(
            model.t("¿Borrar \(selectionCountLabel)?", "Delete \(selectionCountLabel)?"),
            isPresented: $confirmingSelectionDeletion
        ) {
            Button(model.t("Borrar", "Delete"), role: .destructive) {
                Task { await deleteSelection() }
            }
            Button(model.t("Cancelar", "Cancel"), role: .cancel) {}
        } message: {
            Text(model.t(
                "Se eliminan del servidor con sus sesiones hijas. No se puede deshacer.",
                "They are removed from the server along with their child sessions. It cannot be undone."
            ))
        }
    }

    private var selectionCountLabel: String {
        selection.count == 1
            ? model.t("1 sesión", "1 session")
            : model.t("\(selection.count) sesiones", "\(selection.count) sessions")
    }

    private func sessionRow(_ session: ServerSession) -> some View {
        Button {
            Haptics.tap()
            if isSelecting {
                toggleSelection(session.id)
            } else {
                model.openChat(session)
                dismiss()
            }
        } label: {
            HStack(spacing: 10) {
                if isSelecting {
                    Image(systemName: selection.contains(session.id) ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(selection.contains(session.id) ? OCTheme.accent : OCTheme.textFaint)
                } else {
                    OCIconBadge(symbol: "bubble.left.and.text.bubble.right", size: 32, tint: OCTheme.textSecondary)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(displayTitle(session))
                        .font(OCTheme.mono(13, weight: .medium))
                        .foregroundStyle(OCTheme.textBright)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    // The identifier in view: it is what is copied to cite this
                    // session from another chat.
                    Text(session.id)
                        .font(OCTheme.mono(10))
                        .foregroundStyle(OCTheme.textFaint)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if session.updated > 0 {
                    Text(Date(timeIntervalSince1970: session.updated / 1000), style: .relative)
                        .font(OCTheme.mono(10))
                        .foregroundStyle(OCTheme.textMuted)
                        .lineLimit(1)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: OCTheme.radiusPanel, style: .continuous)
                    .fill(selection.contains(session.id) ? OCTheme.surfaceRaised : OCTheme.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: OCTheme.radiusPanel, style: .continuous)
                    .stroke(
                        selection.contains(session.id) ? OCTheme.accent.opacity(0.45) : OCTheme.borderSoft,
                        lineWidth: 1
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                UIPasteboard.general.string = session.id
                Haptics.tap()
            } label: {
                Label(model.t("Copiar identificador", "Copy identifier"), systemImage: "doc.on.doc")
            }

            Button {
                Haptics.selection()
                withAnimation(.easeInOut(duration: 0.15)) { isSelecting = true }
                toggleSelection(session.id)
            } label: {
                Label(model.t("Seleccionar varias", "Select several"), systemImage: "checklist")
            }

            Button(role: .destructive) {
                Haptics.selection()
                pendingDeletion = session
            } label: {
                Label(model.t("Borrar sesión", "Delete session"), systemImage: "trash")
            }
        }
    }

    private func toggleSelection(_ id: String) {
        if selection.contains(id) {
            selection.remove(id)
        } else {
            selection.insert(id)
        }
    }

    /// Deletes on the server every marked session, one after another.
    private func deleteSelection() async {
        let targets = sessions.filter { selection.contains($0.id) }
        guard !targets.isEmpty else { return }

        var failed: [String] = []

        for session in targets {
            if await model.deleteSession(session) {
                sessions.removeAll { $0.id == session.id }
                selection.remove(session.id)
            } else {
                failed.append(displayTitle(session))
            }
        }

        if failed.isEmpty {
            error = nil
            isSelecting = false
            Haptics.success()
        } else {
            error = .deleteFailed(failed)
            Haptics.error()
        }
    }

    /// Deletes the session on the server and removes it from the list.
    private func delete(_ session: ServerSession) async {
        let removed = await model.deleteSession(session)
        selection.remove(session.id)

        if removed {
            sessions.removeAll { $0.id == session.id }
            error = nil
            Haptics.success()
        } else {
            error = .lastServerFailure
            Haptics.error()
        }

        pendingDeletion = nil
    }

    private func displayTitle(_ session: ServerSession) -> String {
        let title = session.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return title.isEmpty ? model.t("Sesión sin título", "Untitled session") : title
    }

    private func load() async {
        guard let client = model.client else {
            error = .message(
                "Añade un servidor para ver sus sesiones.",
                "Add a server to see its sessions."
            )
            return
        }

        loading = true
        error = nil

        do {
            let values = try await client.sessions()
            // The sessions the app uses only to host its terminals are not chats
            // and are not offered here.
            sessions = values
                .filter { !$0.isTerminalHost }
                .sorted { $0.updated > $1.updated }
        } catch {
            self.error = .failure(error)
        }

        loading = false
    }
}

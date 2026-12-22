import SwiftUI

/// Recent local turns and their aggregate usage.
struct LocalActivitySheet: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss

    private var summary: LocalUsageSummary {
        LocalRunLog.summary(app.localRuns)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                OCTheme.canvas.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        OCFormSection(title: app.t("RESUMEN", "SUMMARY")) {
                            summaryRow(app.t("Turnos", "Turns"), LocalFormat.tokens(summary.turns))
                            summaryRow(
                                app.t("Tokens de entrada", "Prompt tokens"),
                                LocalFormat.tokens(summary.promptTokens)
                            )
                            summaryRow(
                                app.t("Tokens de salida", "Output tokens"),
                                LocalFormat.tokens(summary.completionTokens)
                            )
                            summaryRow(
                                app.t("Velocidad media", "Average speed"),
                                summary.averageGenerationRate.map(LocalFormat.rate) ?? "—"
                            )
                        }

                        if app.localRuns.isEmpty {
                            Text(app.t(
                                "Aún no hay turnos locales.",
                                "No local turns yet."
                            ))
                                .font(OCTheme.mono(11))
                                .foregroundStyle(OCTheme.textMuted)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            OCFormSection(title: app.t("TURNOS", "TURNS")) {
                                ForEach(Array(app.localRuns.prefix(LocalRunLog.maxRuns))) { run in
                                    runRow(run)
                                }
                            }
                        }
                    }
                    .padding(18)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle(app.t("Actividad local", "Local activity"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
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
            }
            .toolbarBackground(OCTheme.canvas, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(OCTheme.isDark ? .dark : .light, for: .navigationBar)
        }
        .presentationBackground(OCTheme.canvas)
        .accessibilityIdentifier("local.activity.sheet")
    }

    private func summaryRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(OCTheme.mono(10, weight: .semibold))
                .textCase(.uppercase)
                .tracking(0.8)
                .foregroundStyle(OCTheme.textMuted)
            Spacer()
            Text(value)
                .font(OCTheme.mono(12, weight: .medium))
                .foregroundStyle(OCTheme.textPrimary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label), \(value)")
    }

    private func runRow(_ run: LocalRunRecord) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(run.modelDisplayName)
                    .font(OCTheme.mono(12, weight: .medium))
                    .foregroundStyle(OCTheme.textBright)
                    .lineLimit(1)
                Text("\(run.endpointName) · \(run.finishedAt.formatted(date: .omitted, time: .shortened))")
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.textMuted)
                    .lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(run.metrics.generationTokensPerSecond.map(LocalFormat.rate) ?? "—")
                    .font(OCTheme.mono(12, weight: .medium))
                    .foregroundStyle(OCTheme.textPrimary)
                Text("\(LocalFormat.tokens(run.metrics.completionTokens ?? 0)) tok · \(LocalFormat.seconds(run.metrics.elapsedSeconds ?? 0))")
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.textMuted)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

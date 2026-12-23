import SwiftUI

struct HarnessQuestionsPanel: View {
    @ObservedObject var chat: HarnessChatSessionModel

    var body: some View {
        if let batch = chat.currentQuestion {
            HarnessQuestionCard(chat: chat, batch: batch)
                .id(batch.id)
        }
    }
}

struct HarnessQuestionCard: View {
    @EnvironmentObject private var app: AppModel
    @ObservedObject var chat: HarnessChatSessionModel
    let batch: HarnessQuestionBatch

    @State private var questionIndex = 0
    @State private var selectedOptions: [String: Set<String>] = [:]
    @State private var otherSelected: [String: Bool] = [:]
    @State private var otherText: [String: String] = [:]
    @State private var validationError: String?

    var body: some View {
        Group {
            if let question = currentQuestion {
                cardContent(question)
            }
        }
        .onChange(of: batch.id) { _, _ in
            resetState()
        }
    }

    private var safeIndex: Int {
        guard !batch.questions.isEmpty else { return 0 }
        return min(questionIndex, batch.questions.count - 1)
    }

    private var currentQuestion: HarnessQuestion? {
        batch.questions.indices.contains(safeIndex) ? batch.questions[safeIndex] : nil
    }

    private func cardContent(_ question: HarnessQuestion) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if question.header != nil || batch.questions.count > 1 {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if let header = question.header, !header.isEmpty {
                        OCEyebrow(text: header.uppercased())
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("harness.question.header")
                    }
                    Spacer()
                    if batch.questions.count > 1 {
                        Text("\(safeIndex + 1) / \(batch.questions.count)")
                            .font(OCTheme.mono(11))
                            .foregroundStyle(OCTheme.textMuted)
                            .accessibilityIdentifier("harness.question.progress")
                    }
                }
            }

            if let message = batch.message?.trimmingCharacters(in: .whitespacesAndNewlines),
               !message.isEmpty
            {
                Text(message)
                    .font(OCTheme.mono(11))
                    .foregroundStyle(OCTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text(question.question)
                .font(OCTheme.mono(13, weight: .semibold))
                .foregroundStyle(OCTheme.textBright)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("harness.question.text")

            if !question.options.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(question.options.enumerated()), id: \.element.id) { index, option in
                        optionButton(question: question, option: option, index: index)
                    }
                }
            }

            if question.allowsMultiple {
                Text(app.t("Puedes elegir varias.", "Select all that apply."))
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.textMuted)
                    .accessibilityIdentifier("harness.question.multi.hint")
            }

            if question.allowsOther || question.options.isEmpty {
                if !question.options.isEmpty {
                    otherOptionButton(question: question)
                }
                if question.options.isEmpty || (otherSelected[question.id] ?? false) {
                    otherField(question: question)
                }
            }

            actions()

            if chat.questionSubmissionInFlight {
                ProgressView()
                    .tint(OCTheme.textSecondary)
                    .accessibilityIdentifier("harness.question.pending")
            }

            if let error = chat.questionError {
                Text(error)
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.amber)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("harness.question.error")
            } else if let validationError {
                Text(validationError)
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.amber)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("harness.question.error")
            } else if let numericError = currentNumericError {
                Text(numericError)
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.amber)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("harness.question.error")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: OCTheme.radiusPanel, style: .continuous)
                .fill(OCTheme.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: OCTheme.radiusPanel, style: .continuous)
                .stroke(chat.questionSubmissionInFlight ? OCTheme.amber : OCTheme.border, lineWidth: 1)
        )
        .accessibilityIdentifier("harness.question.card")
    }

    private func optionButton(
        question: HarnessQuestion,
        option: HarnessQuestionOption,
        index: Int
    ) -> some View {
        let selected = selectedOptions[question.id]?.contains(option.id) ?? false
        let symbol: String
        if question.allowsMultiple {
            symbol = selected ? "checkmark.square.fill" : "square"
        } else {
            symbol = selected ? "largecircle.fill.circle" : "circle"
        }
        return Button {
            toggleOption(question: question, optionID: option.id)
        } label: {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(selected ? OCTheme.accent : OCTheme.textSecondary)
                    .frame(width: 16)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(option.label)
                        .font(OCTheme.mono(12, weight: .semibold))
                        .foregroundStyle(OCTheme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let description = option.description, !description.isEmpty {
                        Text(description)
                            .font(OCTheme.mono(11))
                            .foregroundStyle(OCTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: OCTheme.tapTarget, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                    .fill(selected ? OCTheme.surfaceRaised : OCTheme.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                    .stroke(selected ? OCTheme.accent : OCTheme.border, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(chat.questionSubmissionInFlight)
        .accessibilityIdentifier("harness.question.option.\(index)")
        .accessibilityLabel(optionAccessibilityLabel(option: option, selected: selected))
        .modifier(SelectedTrait(isSelected: selected))
    }

    private func otherOptionButton(question: HarnessQuestion) -> some View {
        let selected = otherSelected[question.id] ?? false
        let symbol: String
        if question.allowsMultiple {
            symbol = selected ? "checkmark.square.fill" : "square"
        } else {
            symbol = selected ? "largecircle.fill.circle" : "circle"
        }
        return Button {
            toggleOther(question: question)
        } label: {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(selected ? OCTheme.accent : OCTheme.textSecondary)
                    .frame(width: 16)
                    .accessibilityHidden(true)
                Text(app.t("Escribir mi propia respuesta", "Type your own answer"))
                    .font(OCTheme.mono(12, weight: .semibold))
                    .foregroundStyle(OCTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: OCTheme.tapTarget, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                    .fill(selected ? OCTheme.surfaceRaised : OCTheme.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                    .stroke(selected ? OCTheme.accent : OCTheme.border, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(chat.questionSubmissionInFlight)
        .accessibilityIdentifier("harness.question.other")
        .accessibilityLabel(app.t("Escribir mi propia respuesta", "Type your own answer"))
        .modifier(SelectedTrait(isSelected: selected))
    }

    @ViewBuilder
    private func otherField(question: HarnessQuestion) -> some View {
        Group {
            if question.isSecret {
                SecureField(app.t("Escribe tu respuesta", "Type your own answer"), text: otherTextBinding(for: question.id))
            } else {
                TextField(app.t("Escribe tu respuesta", "Type your own answer"), text: otherTextBinding(for: question.id))
            }
        }
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .font(OCTheme.mono(12))
        .foregroundStyle(OCTheme.textPrimary)
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                .fill(OCTheme.surfaceRaised)
        )
        .overlay(
            RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                .stroke(OCTheme.borderSoft, lineWidth: 1)
        )
        .disabled(chat.questionSubmissionInFlight)
        .accessibilityIdentifier("harness.question.otherField")
    }

    private func actions() -> some View {
        HStack(alignment: .center, spacing: 8) {
            Button {
                if safeIndex < batch.questions.count - 1 {
                    validationError = nil
                    questionIndex = safeIndex + 1
                } else if canAdvance {
                    let response = HarnessQuestionResponse(
                        batchID: batch.id,
                        answers: batch.questions.map { answerFor($0) },
                        isDeclined: false
                    )
                    chat.submitQuestion(response)
                } else {
                    validationError = app.t("Responde la pregunta.", "Answer the question.")
                }
            } label: {
                Text(isLastQuestion ? app.t("Enviar", "Submit") : app.t("Siguiente", "Next"))
                    .contentShape(Rectangle())
                    .frame(minHeight: OCTheme.tapTarget)
            }
            .buttonStyle(OCPrimaryButtonStyle())
            .disabled(currentQuestion == nil || !canAdvance || chat.questionSubmissionInFlight)
            .accessibilityIdentifier("harness.question.next")

            Button {
                chat.skipCurrentQuestion()
            } label: {
                Text(app.t("Omitir", "Skip"))
                    .contentShape(Rectangle())
                    .frame(minHeight: OCTheme.tapTarget)
            }
            .buttonStyle(OCSecondaryButtonStyle())
            .disabled(chat.questionSubmissionInFlight)
            .accessibilityIdentifier("harness.question.skip")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var isLastQuestion: Bool {
        safeIndex >= batch.questions.count - 1
    }

    private var currentNumericError: String? {
        guard let question = currentQuestion else { return nil }
        let text = (otherText[question.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return ACPQuestionCodec.numericError(for: question.id, text: text, in: batch)
    }

    private var canAdvance: Bool {
        guard let question = currentQuestion else { return false }
        if currentNumericError != nil { return false }
        let selected = selectedOptions[question.id] ?? []
        let otherActive = question.options.isEmpty || (otherSelected[question.id] ?? false)
        let otherValue = otherActive
            ? (otherText[question.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            : ""
        if !question.isRequired {
            return true
        }
        if question.options.isEmpty {
            return !otherValue.isEmpty
        }
        if !selected.isEmpty {
            return true
        }
        return question.allowsOther && otherActive && !otherValue.isEmpty
    }

    private func answerFor(_ question: HarnessQuestion) -> HarnessQuestionAnswer {
        let ids = Array(selectedOptions[question.id] ?? [])
        let otherActive = question.options.isEmpty || (otherSelected[question.id] ?? false)
        let other = otherActive ? otherText[question.id] : nil
        return HarnessQuestionAnswer(
            questionID: question.id,
            selectedOptionIDs: ids,
            otherText: other
        )
    }

    private func toggleOption(question: HarnessQuestion, optionID: String) {
        var selected = selectedOptions[question.id] ?? []
        if question.allowsMultiple {
            if selected.contains(optionID) {
                selected.remove(optionID)
            } else {
                selected.insert(optionID)
            }
        } else {
            selected = selected.contains(optionID) ? [] : [optionID]
            if !selected.isEmpty {
                otherSelected[question.id] = false
            }
        }
        selectedOptions[question.id] = selected
        validationError = nil
    }

    private func toggleOther(question: HarnessQuestion) {
        let currentlySelected = otherSelected[question.id] ?? false
        let next = !currentlySelected
        otherSelected[question.id] = next
        if next && !question.allowsMultiple {
            selectedOptions[question.id] = []
        }
        validationError = nil
    }

    private func otherTextBinding(for questionID: String) -> Binding<String> {
        Binding(
            get: { otherText[questionID] ?? "" },
            set: { otherText[questionID] = $0 }
        )
    }

    private func optionAccessibilityLabel(option: HarnessQuestionOption, selected: Bool) -> String {
        var parts = [option.label]
        if let description = option.description, !description.isEmpty {
            parts.append(description)
        }
        parts.append(selected ? app.t("seleccionada", "selected") : app.t("no seleccionada", "not selected"))
        return parts.joined(separator: ", ")
    }

    private func resetState() {
        questionIndex = 0
        selectedOptions = [:]
        otherSelected = [:]
        otherText = [:]
        validationError = nil
    }
}

private struct SelectedTrait: ViewModifier {
    let isSelected: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if isSelected {
            content.accessibilityAddTraits(.isSelected)
        } else {
            content
        }
    }
}

//
//  DailyReflectionFormView.swift
//  Kairo
//
//  Created by Andrii Kovner on 03.12.26.
//

import SwiftUI
import SwiftData

struct DailyReflectionFormView: View {

    // MARK: - Environment

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.locale) private var locale

    // MARK: - State

    @State private var draft: DailyReflectionDraft
    @State private var saveErrorMessage: String?

    // MARK: - Properties

    private let onSave: () -> Void

    // MARK: - Initialization

    init(
        draft: DailyReflectionDraft,
        onSave: @escaping () -> Void
    ) {
        _draft = State(initialValue: draft)
        self.onSave = onSave
    }

    // MARK: - Computed Properties

    private var navigationTitle: String {
        draft.isEditing
        ? "Edit Reflection"
        : "Daily Reflection"
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.background
                    .ignoresSafeArea()

                AnimatedAppBackground()
                    .ignoresSafeArea()
                    .accessibilityHidden(true)

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        header

                        answerEditor(
                            title: "What went well today?",
                            systemImage: "sun.max",
                            text: $draft.wentWell,
                            accessibilityID: "reflection.answer.wentWell"
                        )

                        answerEditor(
                            title: "What was challenging?",
                            systemImage: "mountain.2",
                            text: $draft.wasChallenging,
                            accessibilityID: "reflection.answer.wasChallenging"
                        )

                        answerEditor(
                            title: "What am I grateful for?",
                            systemImage: "heart",
                            text: $draft.gratefulFor,
                            accessibilityID: "reflection.answer.gratefulFor"
                        )
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) {
                        dismiss()
                    }
                    .font(AppTheme.Typography.button)
                    .accessibilityIdentifier("reflection.cancel")
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saveReflection()
                    }
                    .font(AppTheme.Typography.button)
                    .disabled(!draft.isValid)
                    .accessibilityIdentifier("reflection.save")
                }
            }
            .alert(
                "Couldn't Save Reflection",
                isPresented: Binding(
                    get: {
                        saveErrorMessage != nil
                    },
                    set: { isPresented in
                        if !isPresented {
                            saveErrorMessage = nil
                        }
                    }
                )
            ) {
                Button("OK", role: .cancel) {
                    saveErrorMessage = nil
                }
            } message: {
                Text(
                    saveErrorMessage ?? "An unknown error occurred. Please try again."
                )
            }
        }
    }

    // MARK: - Components

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(
                ReflectionDateFormatter.string(
                    for: draft.dayKey,
                    locale: locale
                )
            )
                .font(AppTheme.Typography.body)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func answerEditor(
        title: String,
        systemImage: String,
        text: Binding<String>,
        accessibilityID: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: systemImage)
                .font(AppTheme.Typography.sectionTitle)
                .foregroundStyle(AppTheme.accent)

            TextEditor(text: text)
                .font(AppTheme.Typography.textField)
                .foregroundStyle(.primary)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 120)
                .accessibilityLabel(Text(title))
                .accessibilityIdentifier(accessibilityID)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.surface)
        .clipShape(
            RoundedRectangle(
                cornerRadius: AppTheme.cardCornerRadius
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: AppTheme.cardCornerRadius
            )
            .stroke(AppTheme.border, lineWidth: 1)
            .allowsHitTesting(false)
        }
    }

    // MARK: - Actions

    private func saveReflection() {
        let writeContext = ModelContext(modelContext.container)
        writeContext.autosaveEnabled = false

        do {
            try DailyReflectionPersistence.save(
                draft,
                in: writeContext
            )

            onSave()
            dismiss()
        } catch {
            saveErrorMessage = error.localizedDescription
        }
    }
}

// MARK: - Previews

#Preview("Create") {
    DailyReflectionFormView(
        draft: DailyReflectionDraft(
            dayKey: MoodDayKey.make(for: .now)
        ),
        onSave: {}
    )
    .modelContainer(
        PreviewContainer.make(
            tasks: [],
            journalEntries: []
        )
    )
    .font(AppTheme.Typography.body)
    .tint(AppTheme.accent)
}

#Preview("Create - Filled") {
    DailyReflectionFormView(
        draft: DailyReflectionDraft(
            dayKey: MoodDayKey.make(for: .now),
            wentWell: "I learned something new about SwiftUI.",
            wasChallenging: "Understanding SwiftData contexts.",
            gratefulFor: "Time spent with my family."
        ),
        onSave: {}
    )
    .modelContainer(
        PreviewContainer.make(
            tasks: [],
            journalEntries: []
        )
    )
    .font(AppTheme.Typography.body)
    .tint(AppTheme.accent)
}

#Preview("Edit") {
    let reflection = DailyReflection(
        dayKey: MoodDayKey.make(for: .now),
        wentWell: "I made progress on Kairo.",
        wasChallenging: "Debugging Swift Testing macros.",
        gratefulFor: "My family and a productive day."
    )

    let container = PreviewContainer.make(
        tasks: [],
        journalEntries: [],
        reflections: [reflection]
    )

    return DailyReflectionFormView(
        draft: DailyReflectionDraft(
            reflection: reflection
        ),
        onSave: {}
    )
    .modelContainer(container)
    .font(AppTheme.Typography.body)
    .tint(AppTheme.accent)
}

#Preview("Dark Mode") {
    DailyReflectionFormView(
        draft: DailyReflectionDraft(
            dayKey: MoodDayKey.make(for: .now)
        ),
        onSave: {}
    )
    .modelContainer(
        PreviewContainer.make(
            tasks: [],
            journalEntries: []
        )
    )
    .font(AppTheme.Typography.body)
    .tint(AppTheme.accent)
    .preferredColorScheme(.dark)
}

#Preview("Large Type") {
    DailyReflectionFormView(
        draft: DailyReflectionDraft(
            dayKey: MoodDayKey.make(for: .now)
        ),
        onSave: {}
    )
    .modelContainer(
        PreviewContainer.make(
            tasks: [],
            journalEntries: []
        )
    )
    .font(AppTheme.Typography.body)
    .tint(AppTheme.accent)
    .dynamicTypeSize(.accessibility3)
}

#Preview("German Date") {
    DailyReflectionFormView(
        draft: DailyReflectionDraft(
            dayKey: "2026-12-07"
        ),
        onSave: {}
    )
    .modelContainer(
        PreviewContainer.make(
            tasks: [],
            journalEntries: []
        )
    )
    .font(AppTheme.Typography.body)
    .tint(AppTheme.accent)
    .environment(
        \.locale,
        Locale(identifier: "de_DE")
    )
}

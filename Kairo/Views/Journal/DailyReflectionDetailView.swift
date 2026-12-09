//
//  DailyReflectionDetailView.swift
//  Kairo
//
//  Created by Andrii Kovner on 03.12.26.
//

import SwiftUI
import SwiftData

struct DailyReflectionDetailView: View {

    // MARK: - Environment

    @Environment(\.modelContext) private var modelContext
    @Environment(\.locale) private var locale

    // MARK: - State

    @State private var reflectionDraft: DailyReflectionDraft?
    @State private var draftToEdit: DailyReflectionDraft?
    @State private var loadErrorMessage: String?
    @State private var isLoading = true

    // MARK: - Properties

    let dayKey: String

    // MARK: - Body

    var body: some View {
        ZStack {
            AppTheme.background
                .ignoresSafeArea()

            AnimatedAppBackground()
                .ignoresSafeArea()
                .accessibilityHidden(true)

            if isLoading {
                ProgressView()
                    .tint(AppTheme.accent)
                    .accessibilityLabel("Loading reflection")
            } else if let reflectionDraft {
                reflectionContent(reflectionDraft)
            } else if let loadErrorMessage {
                ContentUnavailableView {
                    Label(
                        "Couldn't Load Reflection",
                        systemImage: "exclamationmark.triangle"
                    )
                } description: {
                    Text(loadErrorMessage)
                } actions: {
                    Button("Try Again") {
                        loadReflection()
                    }
                    .tint(AppTheme.accent)
                }
            } else {
                ContentUnavailableView(
                    "Reflection Not Available",
                    systemImage: "book.closed",
                    description: Text(
                        "This reflection is no longer available."
                    )
                )
            }
        }
        .navigationTitle("Daily Reflection")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if let reflectionDraft {
                    Button("Edit") {
                        draftToEdit = reflectionDraft
                    }
                    .font(AppTheme.Typography.button)
                    .accessibilityIdentifier("reflection.edit")
                }
            }
        }
        .sheet(
            isPresented: Binding(
                get: {
                    draftToEdit != nil
                },
                set: { isPresented in
                    if !isPresented {
                        draftToEdit = nil
                    }
                }
            ),
            onDismiss: {
                loadReflection()
            }
        ) {
            if let draftToEdit {
                DailyReflectionFormView(
                    draft: draftToEdit,
                    onSave: {}
                )
            }
        }
        .task(id: dayKey) {
            loadReflection()
        }
    }

    // MARK: - Components

    private func reflectionContent(
        _ reflection: DailyReflectionDraft
    ) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(ReflectionDateFormatter.string(
                    for: reflection.dayKey,
                    locale: locale
                )
                )
                .font(AppTheme.Typography.secondary)
                .foregroundStyle(.secondary)

                Text("Your Daily Reflection")
                    .font(AppTheme.Typography.detailTitle)
                    .foregroundStyle(.primary)

                answerCard(
                    title: "What went well today?",
                    systemImage: "sun.max",
                    answer: reflection.wentWell,
                    accessibilityID: "reflection.detail.wentWell"
                )

                answerCard(
                    title: "What was challenging?",
                    systemImage: "mountain.2",
                    answer: reflection.wasChallenging,
                    accessibilityID: "reflection.detail.wasChallenging"
                )

                answerCard(
                    title: "What am I grateful for?",
                    systemImage: "heart",
                    answer: reflection.gratefulFor,
                    accessibilityID: "reflection.detail.gratefulFor"
                )
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
    }

    private func answerCard(
        title: String,
        systemImage: String,
        answer: String,
        accessibilityID: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: systemImage)
                .font(AppTheme.Typography.sectionTitle)
                .foregroundStyle(AppTheme.accent)

            if answer.isEmpty {
                Text("Not answered")
                    .font(AppTheme.Typography.secondary)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier(accessibilityID)
            } else {
                Text(answer)
                    .font(AppTheme.Typography.body)
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .accessibilityIdentifier(accessibilityID)
                    .fixedSize(
                        horizontal: false,
                        vertical: true
                    )
            }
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

    private func loadReflection() {
        isLoading = true
        loadErrorMessage = nil
        reflectionDraft = nil

        defer {
            isLoading = false
        }

        let readContext = ModelContext(modelContext.container)
        readContext.autosaveEnabled = false

        do {
            if let reflection = try DailyReflectionPersistence.fetch(
                dayKey: dayKey,
                in: readContext
            ) {
                reflectionDraft = DailyReflectionDraft(
                    reflection: reflection
                )
            }
        } catch {
            loadErrorMessage = error.localizedDescription
        }
    }
}

// MARK: - Previews

#Preview("Reflection") {
    let reflection = DailyReflection(
        dayKey: "2026-12-03",
        wentWell: "I implemented the Daily Reflection interface.",
        wasChallenging: "Understanding data flow between views.",
        gratefulFor: "My family and the opportunity to learn."
    )

    let container = PreviewContainer.make(
        tasks: [],
        journalEntries: [],
        reflections: [reflection]
    )

    return NavigationStack {
        DailyReflectionDetailView(
            dayKey: reflection.dayKey
        )
    }
    .modelContainer(container)
    .font(AppTheme.Typography.body)
    .tint(AppTheme.accent)
}

#Preview("Partial Reflection") {
    let reflection = DailyReflection(
        dayKey: "2026-12-03",
        gratefulFor: "A peaceful evening."
    )

    let container = PreviewContainer.make(
        tasks: [],
        journalEntries: [],
        reflections: [reflection]
    )

    return NavigationStack {
        DailyReflectionDetailView(
            dayKey: reflection.dayKey
        )
    }
    .modelContainer(container)
    .font(AppTheme.Typography.body)
    .tint(AppTheme.accent)
}

#Preview("Unavailable") {
    NavigationStack {
        DailyReflectionDetailView(
            dayKey: "2026-12-03"
        )
    }
    .modelContainer(
        PreviewContainer.make(
            tasks: [],
            journalEntries: []
        )
    )
    .font(AppTheme.Typography.body)
    .tint(AppTheme.accent)
}

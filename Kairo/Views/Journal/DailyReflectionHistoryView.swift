//
//  DailyReflectionHistoryView.swift
//  Kairo
//
//  Created by Andrii Kovner on 08.12.26.
//

import SwiftUI
import SwiftData

struct DailyReflectionHistoryView: View {

    // MARK: - Environment

    @Environment(\.locale) private var locale

    // MARK: - Data

    @Query(sort: \DailyReflection.dayKey, order: .reverse)
    private var reflections: [DailyReflection]


    // MARK: - Body

    var body: some View {
        ZStack {
            AppTheme.background
                .ignoresSafeArea()

            AnimatedAppBackground()
                .ignoresSafeArea()
                .accessibilityHidden(true)

            if reflections.isEmpty {
                emptyContent
            } else {
                historyContent
            }
        }
        .navigationTitle("Reflection History")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Empty State

    private var emptyContent: some View {
        EmptyStateView(
            systemImageName: "book.closed",
            title: "No Reflections Yet",
            message: "Your daily reflections will appear here."
        )
        .padding(.horizontal, 20)
        .frame(
            maxWidth: .infinity,
            maxHeight: .infinity
        )
    }

    // MARK: - History Content

    private var historyContent: some View {
        List {
            ForEach(reflections) { reflection in
                NavigationLink {
                    DailyReflectionDetailView(
                        dayKey: reflection.dayKey
                    )
                } label: {
                    reflectionRow(reflection)
                }
                .accessibilityIdentifier("reflection.row.\(reflection.dayKey)")
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(
                    EdgeInsets(
                        top: 6,
                        leading: 20,
                        bottom: 6,
                        trailing: 20
                    )
                )
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    // MARK: - Reflection Row

    private func reflectionRow(
        _ reflection: DailyReflection
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(
                ReflectionDateFormatter.string(
                    for: reflection.dayKey,
                    locale: locale
                )
            )
            .font(AppTheme.Typography.cardTitle)
            .foregroundStyle(.primary)

            Text(previewText(for: reflection))
                .font(AppTheme.Typography.body)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .frame(
            maxWidth: .infinity,
            alignment: .leading
        )
        .padding()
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
        }
        .contentShape(Rectangle())
    }

    // MARK: - Helpers

    private func previewText(
        for reflection: DailyReflection
    ) -> String {
        let answers = [reflection.wentWell, reflection.wasChallenging, reflection.gratefulFor]

        return answers
            .map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            .first {
                !$0.isEmpty
            } ?? "No answers"
    }
}

// MARK: - Previews

#Preview("History") {
    NavigationStack {
        DailyReflectionHistoryView()
    }
    .modelContainer(
        PreviewContainer.make(
            tasks: [],
            journalEntries: [],
            reflections: [
                DailyReflection(
                    dayKey: "2026-12-06",
                    gratefulFor: "Time with my family."
                ),
                DailyReflection(
                    dayKey: "2026-12-08",
                    wentWell: "I made progress with Kairo today."
                ),
                DailyReflection(
                    dayKey: "2026-12-07",
                    wasChallenging: "Understanding SwiftData concurrency."
                )
            ]
        )
    )
    .font(AppTheme.Typography.body)
    .tint(AppTheme.accent)
    .environment(\.locale, Locale(identifier: "en_US"))
}

#Preview("Empty") {
    NavigationStack {
        DailyReflectionHistoryView()
    }
    .modelContainer(
        PreviewContainer.make(
            tasks: [],
            journalEntries: [],
            reflections: []
        )
    )
    .font(AppTheme.Typography.body)
    .tint(AppTheme.accent)
}

#Preview("Dark Mode") {
    NavigationStack {
        DailyReflectionHistoryView()
    }
    .modelContainer(
        PreviewContainer.make(
            tasks: [],
            journalEntries: [],
            reflections: [
                DailyReflection(
                    dayKey: "2026-12-08",
                    wentWell: "I learned something new about SwiftUI."
                )
            ]
        )
    )
    .font(AppTheme.Typography.body)
    .tint(AppTheme.accent)
    .preferredColorScheme(.dark)
}

#Preview("Long Text / Large Type") {
    NavigationStack {
        DailyReflectionHistoryView()
    }
    .modelContainer(
        PreviewContainer.make(
            tasks: [],
            journalEntries: [],
            reflections: [
                DailyReflection(
                    dayKey: "2026-12-08",
                    wentWell: """
                        Today I worked on Kairo and learned more about \
                        SwiftUI, SwiftData, navigation, accessibility, \
                        and building a maintainable application \
                        architecture.
                        """
                )
            ]
        )
    )
    .font(AppTheme.Typography.body)
    .tint(AppTheme.accent)
    .dynamicTypeSize(.accessibility3)
}

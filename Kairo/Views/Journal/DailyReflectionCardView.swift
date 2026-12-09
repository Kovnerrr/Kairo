//
//  DailyReflectionCardView.swift
//  Kairo
//
//  Created by Andrii Kovner on 08.12.26.
//

import SwiftUI

// MARK: - Card State

enum DailyReflectionCardState: Equatable {
    case loading
    case absent
    case present
    case error
}

// MARK: - Daily Reflection Card

struct DailyReflectionCardView: View {

    // MARK: - Properties

    let state: DailyReflectionCardState
    let onToday: () -> Void
    let onHistory: () -> Void

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            stateContent
            Divider()
            historyButton
        }
        .frame(
            maxWidth: .infinity,
            alignment: .leading
        )
        .padding(16)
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

    // MARK: - Header

    private var header: some View {
        Label(
            "Daily Reflection",
            systemImage: "sun.max"
        )
        .font(AppTheme.Typography.cardTitle)
        .foregroundStyle(AppTheme.accent)
        .accessibilityAddTraits(.isHeader)
    }

    // MARK: - State Content

    @ViewBuilder
    private var stateContent: some View {
        switch state {
        case .loading:
            loadingContent

        case .absent:
            absentContent

        case .present:
            presentContent

        case .error:
            errorContent
        }
    }

    private var loadingContent: some View {
        HStack(alignment: .center, spacing: 12) {
            ProgressView()
                .tint(AppTheme.accent)
                .accessibilityHidden(true)

            Text("Checking today's reflection...")
                .font(AppTheme.Typography.secondary)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var absentContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Take a moment to reflect on your day.")
                .font(AppTheme.Typography.body)
                .foregroundStyle(.secondary)

            todayButton(
                title: "Start Today's Reflection",
                systemImage: "square.and.pencil"
            )
        }
    }

    private var presentContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(
                "You've reflected today.",
                systemImage: "checkmark.circle.fill"
            )
            .font(AppTheme.Typography.body)
            .foregroundStyle(.secondary)

            todayButton(
                title: "View Today's Reflection",
                systemImage: "book"
            )
        }
    }

    private var errorContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(
                "Couldn't check today's reflection.",
                systemImage: "exclamationmark.triangle"
            )
            .font(AppTheme.Typography.body)
            .foregroundStyle(.secondary)

            todayButton(
                title: "Try Again",
                systemImage: "arrow.clockwise"
            )
        }
    }

    // MARK: - Actions

    private func todayButton(
        title: String,
        systemImage: String
    ) -> some View {
        Button(action: onToday) {
            Label(title, systemImage: systemImage)
                .font(AppTheme.Typography.button)
                .frame(
                    maxWidth: .infinity,
                    minHeight: 44,
                    alignment: .leading
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .foregroundStyle(AppTheme.accent)
        .accessibilityIdentifier("reflection.today")
    }

    private var historyButton: some View {
        Button(action: onHistory) {
            HStack(spacing: 8) {
                Label(
                    "View History",
                    systemImage: "clock.arrow.circlepath"
                )
                .font(AppTheme.Typography.button)

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .foregroundStyle(AppTheme.accent)
        .accessibilityIdentifier("reflection.history")
    }
}

// MARK: - Previews

#Preview("Absent") {
    DailyReflectionCardView(
        state: .absent,
        onToday: {},
        onHistory: {}
    )
    .padding(20)
    .frame(maxHeight: .infinity)
    .background {
        ZStack {
            AppTheme.background
            AnimatedAppBackground()
                .accessibilityHidden(true)
        }
        .ignoresSafeArea()
    }
}

#Preview("Present") {
    DailyReflectionCardView(
        state: .present,
        onToday: {},
        onHistory: {}
    )
    .padding(20)
    .frame(maxHeight: .infinity)
    .background {
        ZStack {
            AppTheme.background
            AnimatedAppBackground()
                .accessibilityHidden(true)
        }
        .ignoresSafeArea()
    }
}

#Preview("Loading") {
    DailyReflectionCardView(
        state: .loading,
        onToday: {},
        onHistory: {}
    )
    .padding(20)
    .frame(maxHeight: .infinity)
    .background {
        ZStack {
            AppTheme.background
            AnimatedAppBackground()
                .accessibilityHidden(true)
        }
        .ignoresSafeArea()
    }
}

#Preview("Error") {
    DailyReflectionCardView(
        state: .error,
        onToday: {},
        onHistory: {}
    )
    .padding(20)
    .frame(maxHeight: .infinity)
    .background {
        ZStack {
            AppTheme.background
            AnimatedAppBackground()
                .accessibilityHidden(true)
        }
        .ignoresSafeArea()
    }
}

#Preview("Dark Mode") {
    DailyReflectionCardView(
        state: .present,
        onToday: {},
        onHistory: {}
    )
    .padding(20)
    .frame(maxHeight: .infinity)
    .background {
        ZStack {
            AppTheme.background
            AnimatedAppBackground()
                .accessibilityHidden(true)
        }
        .ignoresSafeArea()
    }
    .preferredColorScheme(.dark)
}

#Preview("Large Type in List") {
    List {
        DailyReflectionCardView(
            state: .absent,
            onToday: {
                print("Today tapped")
            },
            onHistory: {
                print("History tapped")
            }
        )
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
    .background {
        ZStack {
            AppTheme.background
            AnimatedAppBackground()
                .accessibilityHidden(true)
        }
        .ignoresSafeArea()
    }
    .dynamicTypeSize(.accessibility3)
}

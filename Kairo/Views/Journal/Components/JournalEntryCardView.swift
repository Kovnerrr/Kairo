//
//  JournalEntryCardView.swift
//  Kairo
//
//  Created by Andrii Kovner on 15.09.26.
//

import SwiftUI

struct JournalEntryCardView: View {

    // MARK: - Environment

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    // MARK: - Properties
    
    let entry: JournalEntry
    var showsChevron: Bool = false

    // MARK: - Computed Properties

    private var cover: JournalCover {
        JournalCover(key: entry.coverKey)
    }

    private var coverPhotoData: Data? {
        guard case .photo(let id) = cover else {
            return nil
        }

        return entry.photos.first {
            $0.id == id
        }?.thumbnailData
    }

    // MARK: - Body
    
    var body: some View {
        VStack(
            alignment: .leading,
            spacing: AppTheme.Journal.contentSpacing
        ) {
            if case .photo = cover {
                JournalCoverBanner(
                    cover: cover,
                    photoData: coverPhotoData,
                    height: AppTheme.Journal.coverHeight
                )
            }

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(entry.title)
                    .font(AppTheme.Typography.cardTitle)
                    .foregroundStyle(.primary)
                    .lineLimit(
                        dynamicTypeSize.isAccessibilitySize ? nil : 2
                    )

                Spacer(minLength: 0)

                if showsChevron {
                    Image(systemName: "chevron.forward")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }

            Text(
                entry.entryDate,
                format: .dateTime
                    .day()
                    .month(.abbreviated)
                    .year()
            )
            .font(AppTheme.Typography.secondary)
            .foregroundStyle(.secondary)

            Text(entry.bodyText)
                .font(AppTheme.Typography.body)
                .foregroundStyle(.secondary)
                .lineLimit(
                    dynamicTypeSize.isAccessibilitySize ? nil : 3
                )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppTheme.Journal.cardPadding)
        .background(AppTheme.surface)
        .clipShape(
            RoundedRectangle(
                cornerRadius: AppTheme.Journal.cardCornerRadius
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: AppTheme.Journal.cardCornerRadius
            )
            .strokeBorder(AppTheme.border, lineWidth: 1)
        }
        .contentShape(Rectangle())
    }
}

// MARK: - Previews

#Preview("Photo Cover") {
    JournalEntryCardView(
        entry: SampleData.journalEntryWithPhotoCover,
        showsChevron: true
    )
    .padding()
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(AppTheme.background)
}

#Preview("No Cover") {
    JournalEntryCardView(
        entry: SampleData.journalEntries[2]
    )
    .padding()
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(AppTheme.background)
}

#Preview("Long text / Large type") {
    JournalEntryCardView(
        entry: JournalEntry(
            title: "A long day of learning, small discoveries, and plans for tomorrow",
            bodyText: """
                Today I worked on Kairo and learned more about SwiftUI and SwiftData.
                Some parts took longer than expected, but each small step helped me understand the project better.
                Tomorrow I want to continue calmly, review what I have learned, and make time for a walk.
                """
        )
    )
    .padding()
    .background(AppTheme.background)
    .dynamicTypeSize(.accessibility2)
}

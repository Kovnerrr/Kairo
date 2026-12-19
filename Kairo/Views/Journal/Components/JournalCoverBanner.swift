//
//  JournalCoverBanner.swift
//  Kairo
//
//  Created by Andrii Kovner on 16.12.26.
//

import SwiftUI
import UIKit

struct JournalCoverBanner: View {

    // MARK: - Properties

    let cover: JournalCover
    var photoData: Data? = nil
    var height: CGFloat = 90

    // MARK: - Body

    var body: some View {
        if case .photo = cover,
           let photoData,
           let image = UIImage(data: photoData) {
            banner {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            }
        }
    }

    // MARK: - Components

    private func banner<Content: View>( @ViewBuilder content: () -> Content) -> some View {
        Color.clear
            .frame(height: height)
            .overlay {
                content()
            }
            .clipShape(RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius))
            .accessibilityHidden(true)
    }
}

// MARK: - Previews

#Preview("Photo Cover") {
    let entry = SampleData.journalEntryWithPhotoCover

    JournalCoverBanner(
        cover: JournalCover(key: entry.coverKey),
        photoData: entry.photos.first?.thumbnailData,
        height: AppTheme.Journal.coverHeight
    )
    .padding()
}

#Preview("Invalid Photo") {
    JournalCoverBanner(
        cover: .photo(UUID()),
        photoData: Data([1, 2, 3])
    )
    .padding()
}

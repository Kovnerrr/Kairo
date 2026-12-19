//
//  JournalCoverPickerView.swift
//  Kairo
//
//  Created by Andrii Kovner on 17.12.26.
//

import SwiftUI
import UIKit
import PhotosUI

struct JournalCoverPickerView: View {

    // MARK: - Environment

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    // MARK: - Properties

    @Binding var cover: JournalCover
    @Binding var photos: [JournalPhotoDraft]

    let maxPhotoCount: Int

    // MARK: - State

    @State private var selectedPhoto: PhotosPickerItem?
    @State private var showImportError = false

    // MARK: - Configuration

    private let columns = [
        GridItem(
            .adaptive(minimum: 100),
            spacing: 12
        )
    ]

    // MARK: - Body

    var body: some View {
        ZStack {
            AppTheme.background
                .ignoresSafeArea()

            AnimatedAppBackground()
                .opacity(AppTheme.Journal.backgroundOpacity)
                .ignoresSafeArea()
                .accessibilityHidden(true)

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    previewSection

                    coverActions

                    if selectedPhoto != nil {
                        ProgressView("Importing photo…")
                            .frame(maxWidth: .infinity)
                    }

                    if photos.count >= maxPhotoCount {
                        Text("You can attach up to \(maxPhotoCount) photos.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    if !photos.isEmpty {
                        photosSection
                            .disabled(selectedPhoto != nil)
                    }
                }
                .padding()
            }
        }
        .navigationTitle("Cover")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: selectedPhoto) {
            guard let item = selectedPhoto else { return }

            await importCoverPhoto(item)
        }
        .alert(
            "Couldn't Import Photo",
            isPresented: $showImportError
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Please try another photo.")
        }
    }

    // MARK: - Computed Properties

    private var selectedPhotoData: Data? {
        guard case .photo(let id) = cover else {
            return nil
        }

        return photos.first {
            $0.id == id
        }?.thumbnailData
    }

    private var isNoCoverSelected: Bool {
        !isValidPhoto(selectedPhotoData)
    }

    // MARK: - Preview Section

    private var previewSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Preview")

            if isValidPhoto(selectedPhotoData) {
                JournalCoverBanner(
                    cover: cover,
                    photoData: selectedPhotoData,
                    height: 160
                )
            } else {
                emptyPreview
            }
        }
    }

    private var emptyPreview: some View {
        VStack(spacing: 8) {
            Image(systemName: "photo")
                .font(.title2)

            Text("No Cover")
                .font(.subheadline)
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity)
        .frame(height: 160)
        .background(
            RoundedRectangle(
                cornerRadius: AppTheme.cardCornerRadius
            )
            .fill(.secondary.opacity(0.1))
        )
        .accessibilityElement(children: .combine)
    }

    // MARK: - Cover Actions

    private var coverActions: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 12))
            : AnyLayout(HStackLayout(spacing: 12))

        return layout {
            Button {
                cover = .none
            } label: {
                actionCard(
                    title: "No Cover",
                    systemImage: "nosign",
                    isSelected: isNoCoverSelected
                )
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(
                isNoCoverSelected ? .isSelected : []
            )
            .accessibilityIdentifier("journal.cover.none")

            PhotosPicker(
                selection: $selectedPhoto,
                matching: .images
            ) {
                actionCard(
                    title: "Photo Library",
                    systemImage: "photo.badge.plus",
                    isSelected: false
                )
            }
            .buttonStyle(.plain)
            .disabled(photos.count >= maxPhotoCount)
            .accessibilityHint(
                "Adds a photo to this entry and sets it as the cover."
            )
            .accessibilityIdentifier("journal.cover.library")
        }
        .disabled(selectedPhoto != nil)
    }

    private func actionCard(
        title: LocalizedStringKey,
        systemImage: String,
        isSelected: Bool
    ) -> some View {
        let shape = RoundedRectangle(
            cornerRadius: AppTheme.Journal.cardCornerRadius
        )

        return VStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.title2)
                .foregroundStyle(AppTheme.accent)
                .accessibilityHidden(true)

            Text(title)
                .font(AppTheme.Typography.secondary)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 90)
        .background(AppTheme.surface, in: shape)
        .overlay {
            shape.strokeBorder(
                isSelected ? AppTheme.accent : AppTheme.border,
                lineWidth: isSelected ? 2 : 1
            )
        }
        .overlay(alignment: .topTrailing) {
            if isSelected {
                selectionIndicator
                    .padding(8)
            }
        }
        .contentShape(shape)
    }

    // MARK: - Photos Section

    private var photosSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Entry Photos")

            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(
                    Array(photos.enumerated()),
                    id: \.element.id
                ) { index, photo in
                    coverOption(
                        .photo(photo.id),
                        title: "Photo \(index + 1)",
                        identifier: "photo.\(photo.id.uuidString)",
                        photoData: photo.thumbnailData
                    )
                }
            }
        }
    }

    // MARK: - Photo Import

    @MainActor
    private func importCoverPhoto(
        _ item: PhotosPickerItem
    ) async {
        defer {
            if selectedPhoto == item {
                selectedPhoto = nil
            }
        }

        guard photos.count < maxPhotoCount else {
            return
        }

        do {
            guard let data = try await item.loadTransferable(
                type: Data.self
            ) else {
                if !Task.isCancelled {
                    showImportError = true
                }
                return
            }

            try Task.checkCancellation()

            let processed = try await ImageProcessingService.process(
                data
            )

            try Task.checkCancellation()

            guard selectedPhoto == item,
                  photos.count < maxPhotoCount else {
                return
            }

            let photo = JournalPhotoDraft(
                id: UUID(),
                thumbnailData: processed.thumbnailData,
                source: .imported(
                    imageData: processed.imageData
                )
            )

            photos.append(photo)
            cover = .photo(photo.id)

        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }

            showImportError = true
        }
    }

    // MARK: - Components

    private func isValidPhoto(_ data: Data?) -> Bool {
        guard let data else { return false }

        return UIImage(data: data) != nil
    }

    private func sectionTitle(
        _ title: LocalizedStringKey
    ) -> some View {
        Text(title)
            .font(.headline)
            .accessibilityAddTraits(.isHeader)
    }

    private func coverOption(
        _ option: JournalCover,
        title: String,
        identifier: String,
        photoData: Data? = nil
    ) -> some View {
        let isAvailable = isValidPhoto(photoData)
        let isSelected = isAvailable && cover == option

        return Button {
            cover = option
        } label: {
            VStack(spacing: 8) {
                Group {
                    if isAvailable {
                        JournalCoverBanner(
                            cover: option,
                            photoData: photoData,
                            height: 80
                        )
                    } else {
                        Image(systemName: "photo")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 80)
                            .background(.secondary.opacity(0.1))
                            .clipShape(
                                RoundedRectangle(
                                    cornerRadius: AppTheme.cardCornerRadius
                                )
                            )
                            .accessibilityHidden(true)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if isSelected {
                        selectionIndicator
                            .padding(6)
                    }
                }

                Text(title)
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .disabled(!isAvailable)
        .accessibilityLabel(Text(title))
        .accessibilityAddTraits(
            isSelected ? .isSelected : []
        )
        .accessibilityIdentifier(
            "journal.cover.\(identifier)"
        )
    }

    private var selectionIndicator: some View {
        Image(systemName: "checkmark.circle.fill")
            .font(.system(size: 22))
            .foregroundStyle(.white, Color.accentColor)
            .accessibilityHidden(true)
    }
}

// MARK: - Previews

#Preview("No Cover") {
    @Previewable @State var cover: JournalCover = .none
    @Previewable @State var photos: [JournalPhotoDraft] = []

    NavigationStack {
        JournalCoverPickerView(
            cover: $cover,
            photos: $photos,
            maxPhotoCount: 5
        )
    }
    .tint(AppTheme.accent)
}

#Preview("Photo Selection") {
    @Previewable @State var draft = JournalEntryFormData(
        entry: SampleData.journalEntryWithPhotoCover
    )

    NavigationStack {
        JournalCoverPickerView(
            cover: $draft.cover,
            photos: $draft.photos,
            maxPhotoCount: 5
        )
    }
    .tint(AppTheme.accent)
}

#Preview("Dark Mode") {
    @Previewable @State var draft = JournalEntryFormData(
        entry: SampleData.journalEntryWithPhotoCover
    )

    NavigationStack {
        JournalCoverPickerView(
            cover: $draft.cover,
            photos: $draft.photos,
            maxPhotoCount: 5
        )
    }
    .tint(AppTheme.accent)
    .preferredColorScheme(.dark)
}

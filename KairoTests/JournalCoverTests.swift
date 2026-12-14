//
//  JournalCoverTests.swift
//  Kairo
//
//  Created by Andrii Kovner on 14.12.26.
//

import Foundation
import SwiftData
import Testing

@testable import Kairo

@MainActor
struct JournalCoverTests {

    // MARK: - Preset Round-Trip

    @Test(arguments: SolidPreset.allCases)
    func solidPresetRoundTrip(preset: SolidPreset) {
        let cover = JournalCover.solid(preset)

        #expect(
            cover.key == "solid.\(preset.rawValue)"
        )

        #expect(
            JournalCover(key: cover.key) == cover
        )
    }

    @Test(arguments: GradientPreset.allCases)
    func gradientPresetRoundTrip(preset: GradientPreset) {
        let cover = JournalCover.gradient(preset)

        #expect(
            cover.key == "gradient.\(preset.rawValue)"
        )

        #expect(
            JournalCover(key: cover.key) == cover
        )
    }

    // MARK: - No Cover

    @Test
    func nilKeyRepresentsNoCover() {
        let cover = JournalCover(key: nil)

        #expect(cover == .none)
        #expect(cover.key == nil)
    }

    // MARK: - Photo Cover

    @Test
    func photoCoverRoundTrip() {
        let id = UUID()
        let cover = JournalCover.photo(id)

        #expect(
            cover.key == "photo:\(id.uuidString)"
        )

        #expect(
            JournalCover(key: cover.key) == cover
        )
    }

    // MARK: - Unsupported Keys

    @Test(arguments: [
        "solid.future",
        "gradient.galaxy",
        "photo:invalid-uuid",
        "unsupported.cover",
        ""
    ])
    func unknownKeyIsPreserved(key: String) {
        let cover = JournalCover(key: key)

        #expect(cover == .unknown(key))
        #expect(cover.key == key)
    }

    // MARK: - Persistence

    @Test
    func newEntryHasNoCoverByDefault() {
        let entry = JournalEntry(
            title: "Test entry",
            bodyText: "Test body"
        )

        #expect(entry.coverKey == nil)
    }

    @Test
    func savesAndFetchesCoverKey() throws {
        let configuration = ModelConfiguration(
            isStoredInMemoryOnly: true
        )

        let container = try ModelContainer(
            for: JournalEntry.self,
            JournalPhoto.self,
            JournalFile.self,
            configurations: configuration
        )

        let context = ModelContext(container)

        let cover = JournalCover.gradient(.aurora)

        let entry = JournalEntry(
            title: "Test entry",
            bodyText: "Test body",
            coverKey: cover.key
        )

        context.insert(entry)

        try context.save()

        let readContext = ModelContext(container)

        let descriptor = FetchDescriptor<JournalEntry>()

        let entries = try readContext.fetch(descriptor)

        #expect(entries.count == 1)

        let savedEntry = try #require(entries.first)

        #expect(savedEntry.id == entry.id)

        #expect(
            JournalCover(key: savedEntry.coverKey) == cover
        )
    }

    // MARK: - Draft Photo Covers

    @Test
    func importedPhotoCanBeUsedAsCover() {
        var draft = JournalEntryFormData()

        let photo = makePhotoDraft()

        draft.photos.append(photo)
        draft.cover = .photo(photo.id)

        #expect(
            draft.resolvedCoverKey ==
            JournalCover.photo(photo.id).key
        )
    }

    @Test
    func removingUnselectedPhotoPreservesCover() {
        var draft = JournalEntryFormData()

        let selectedPhoto = makePhotoDraft()
        let otherPhoto = makePhotoDraft()

        draft.photos = [selectedPhoto, otherPhoto]
        draft.cover = .photo(selectedPhoto.id)

        draft.removePhoto(id: otherPhoto.id)

        #expect(draft.photos.count == 1)
        #expect(draft.cover == .photo(selectedPhoto.id))
    }

    @Test
    func removingSelectedPhotoClearsCover() {
        var draft = JournalEntryFormData()

        let photo = makePhotoDraft()

        draft.photos.append(photo)
        draft.cover = .photo(photo.id)

        draft.removePhoto(id: photo.id)

        #expect(draft.photos.isEmpty)
        #expect(draft.cover == .none)
        #expect(draft.resolvedCoverKey == nil)
    }

    @Test
    func reorderingPhotosPreservesCover() {
        var draft = JournalEntryFormData()

        let selectedPhoto = makePhotoDraft()
        let otherPhoto = makePhotoDraft()

        draft.photos = [selectedPhoto, otherPhoto]
        draft.cover = .photo(selectedPhoto.id)

        draft.photos.swapAt(0, 1)

        #expect(draft.cover == .photo(selectedPhoto.id))

        #expect(
            draft.resolvedCoverKey ==
            JournalCover.photo(selectedPhoto.id).key
        )
    }

    @Test
    func clearingCoverDoesNotRemovePhoto() {
        var draft = JournalEntryFormData()

        let photo = makePhotoDraft()

        draft.photos.append(photo)
        draft.cover = .photo(photo.id)

        draft.cover = .none

        #expect(draft.photos.count == 1)
        #expect(draft.photos.first?.id == photo.id)
        #expect(draft.resolvedCoverKey == nil)
    }

    @Test
    func missingPhotoResolvesToNoCover() {
        var draft = JournalEntryFormData()

        draft.cover = .photo(UUID())

        #expect(draft.resolvedCoverKey == nil)
    }

    // MARK: - Draft Isolation

    @Test
    func editingDraftDoesNotChangeOriginalEntry() {
        let entry = JournalEntry(
            title: "Original title",
            bodyText: "Original body",
            coverKey: JournalCover.solid(.sage).key
        )

        var draft = JournalEntryFormData(entry: entry)

        draft.title = "Updated title"
        draft.cover = .gradient(.aurora)

        #expect(entry.title == "Original title")

        #expect(
            entry.coverKey ==
            JournalCover.solid(.sage).key
        )
    }

    @Test
    func unknownCoverSurvivesUnrelatedEdit() throws {
        let entry = JournalEntry(
            title: "Original title",
            bodyText: "Original body",
            coverKey: "gradient.future"
        )

        var draft = JournalEntryFormData(entry: entry)

        draft.title = "Updated title"

        try draft.applyEditableFields(to: entry)

        #expect(entry.title == "Updated title")
        #expect(entry.coverKey == "gradient.future")
    }

    // MARK: - Editing Conflicts

    @Test
    func staleDraftCannotOverwriteSavedCover() throws {
        let configuration = ModelConfiguration(
            isStoredInMemoryOnly: true
        )

        let container = try ModelContainer(
            for: JournalEntry.self,
            JournalPhoto.self,
            JournalFile.self,
            configurations: configuration
        )

        let context = ModelContext(container)

        let fixedDate = Date(
            timeIntervalSince1970: 1_800_000_000
        )

        let entry = JournalEntry(
            title: "Original title",
            bodyText: "Original body",
            entryDate: fixedDate,
            createdAt: fixedDate,
            updatedAt: fixedDate
        )

        let photo = JournalPhoto(
            id: UUID(),
            position: 0,
            imageData: Data([1, 2, 3]),
            thumbnailData: Data([1, 2, 3]),
            entry: entry
        )

        let photoID = photo.id
        let entryID = entry.id

        entry.photos.append(photo)

        context.insert(entry)

        try context.save()

        var firstDraft = JournalEntryFormData(entry: entry)
        var secondDraft = JournalEntryFormData(entry: entry)

        firstDraft.cover = .photo(photoID)
        secondDraft.cover = .gradient(.aurora)
        secondDraft.title = "Stale title"

        try firstDraft.applyEditableFields(
            to: entry,
            now: fixedDate
        )

        try context.save()

        #expect(entry.updatedAt > fixedDate)

        #expect(throws: JournalEntrySaveError.entryChanged) {
            try secondDraft.applyEditableFields(
                to: entry,
                now: fixedDate
            )
        }

        #expect(entry.title == "Original title")

        #expect(
            entry.coverKey ==
            JournalCover.photo(photoID).key
        )

        let readContext = ModelContext(container)

        let descriptor = FetchDescriptor<JournalEntry>()

        let entries = try readContext.fetch(descriptor)

        let savedEntry = try #require(
            entries.first { $0.id == entryID }
        )

        #expect(savedEntry.title == "Original title")
        #expect(savedEntry.createdAt == fixedDate)
        #expect(savedEntry.entryDate == fixedDate)
        #expect(savedEntry.updatedAt > fixedDate)

        #expect(
            savedEntry.coverKey ==
            JournalCover.photo(photoID).key
        )

        #expect(savedEntry.photos.count == 1)
        #expect(savedEntry.photos.first?.id == photoID)
    }

    // MARK: - Helpers

    private func makePhotoDraft(
        id: UUID = UUID()
    ) -> JournalPhotoDraft {
        JournalPhotoDraft(
            id: id,
            thumbnailData: Data([1, 2, 3]),
            source: .imported(
                imageData: Data([1, 2, 3])
            )
        )
    }
}

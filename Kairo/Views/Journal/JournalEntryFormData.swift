//
//  JournalEntryFormData.swift
//  Kairo
//
//  Created by Andrii Kovner on 06.10.26.
//

import Foundation

struct JournalEntryFormData {
    // MARK: - Stored Properties

    var title: String
    var bodyText: String
    var entryDate: Date
    let originalUpdatedAt: Date?
    var cover: JournalCover = .none
    var photos: [JournalPhotoDraft] = []
    var files: [JournalFileDraft] = []

    // MARK: - Computed Properties

    var documentCount: Int {
        files.filter { $0.attachmentKind == .document }.count
    }

    var audioCount: Int {
        files.filter { $0.attachmentKind == .audio }.count
    }

    var isValid: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        photos.count <= JournalAttachmentLimits.maxPhotos &&
        documentCount <= JournalAttachmentLimits.maxDocuments &&
        audioCount <= JournalAttachmentLimits.maxAudioRecordings &&
        Set(photos.map(\.id)).count == photos.count &&
        Set(files.map(\.id)).count == files.count &&
        !files.contains { file in
            if case .imported = file {
                return file.attachmentKind == .unknown
            }
            return false
        }
    }

    var resolvedCoverKey: String? {
        if case .photo(let id) = cover,
           !photos.contains(where: { $0.id == id }) {
            return nil
        }

        return cover.key
    }

    // MARK: - Initialization

    init(title: String = "", bodyText: String = "", entryDate: Date = .now) {
        self.title = title
        self.bodyText = bodyText
        self.entryDate = entryDate
        self.originalUpdatedAt = nil
    }

    init(entry: JournalEntry) {
        self.title = entry.title
        self.bodyText = entry.bodyText
        self.entryDate = entry.entryDate
        self.originalUpdatedAt = entry.updatedAt
        self.cover = JournalCover(key: entry.coverKey)

        // Load existing photos.
        self.photos = entry.photos
            .sorted { $0.position < $1.position }
            .map { photo in
                JournalPhotoDraft(
                    id: photo.id,
                    thumbnailData: photo.thumbnailData,
                    source: .existing
                )
            }

        // Load existing file attachments.
        self.files = entry.files
            .sorted { $0.position < $1.position }
            .map { file in
                JournalFileDraft.existing(
                    id: file.id,
                    displayName: file.displayName,
                    storedFileName: file.storedFileName,
                    contentTypeIdentifier: file.contentTypeIdentifier,
                    fileSize: file.fileSize
                )
            }
    }

    // MARK: - Editing

    mutating func removePhoto(id: UUID) {
        photos.removeAll { $0.id == id }

        if cover == .photo(id) {
            cover = .none
        }
    }

    func applyEditableFields(
        to entry: JournalEntry,
        now: Date = .now
    ) throws {
        guard let originalUpdatedAt,
              entry.updatedAt == originalUpdatedAt else {
            throw JournalEntrySaveError.entryChanged
        }

        let previousUpdatedAt = entry.updatedAt

        entry.title = title.trimmingCharacters(
            in: .whitespacesAndNewlines
        )

        entry.bodyText = bodyText.trimmingCharacters(
            in: .whitespacesAndNewlines
        )

        entry.entryDate = entryDate
        entry.coverKey = resolvedCoverKey

        entry.updatedAt = max(
            now,
            previousUpdatedAt.addingTimeInterval(0.001)
        )
    }
}

// MARK: - Save Errors

enum JournalEntrySaveError: LocalizedError, Equatable {
    case invalidForm
    case entryUnavailable
    case entryChanged
    case attachmentUnavailable

    var errorDescription: String? {
        switch self {
        case .invalidForm:
            "Check the entry text and attachment limits."

        case .entryUnavailable:
            "This journal entry is no longer available."

        case .entryChanged:
            "This entry was changed in another window. Reopen it before saving."

        case .attachmentUnavailable:
            "An attachment is no longer available. Reopen the entry and try again."
        }
    }
}

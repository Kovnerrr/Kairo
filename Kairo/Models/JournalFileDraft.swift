//
//  JournalFileDraft.swift
//  Kairo
//
//  Created by Andrii Kovner on 10.11.26.
//

import Foundation

enum JournalFileDraft: Identifiable, Sendable {

    // MARK: - Cases

    case existing(
        id: UUID,
        displayName: String,
        storedFileName: String,
        contentTypeIdentifier: String,
        fileSize: Int64
    )

    case imported(ImportedJournalFile)

    // MARK: - Computed Properties

    var attachmentKind: JournalAttachmentKind {
        switch self {
        case .existing(_, _, _, let contentTypeIdentifier, _):
            return JournalAttachmentKind(contentTypeIdentifier: contentTypeIdentifier)

        case .imported(let file):
            return JournalAttachmentKind(contentTypeIdentifier: file.contentTypeIdentifier)
        }
    }

    var id: UUID {
        switch self {
        case .existing(let id, _, _, _, _):
            return id

        case .imported(let file):
            return file.id
        }
    }
}

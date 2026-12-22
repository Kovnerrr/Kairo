//
//  JournalAttachmentLimits.swift
//  Kairo
//
//  Created by Andrii Kovner on 22.12.26.
//

import Foundation

nonisolated enum JournalAttachmentLimits {

    // MARK: - Attachment Counts

    static let maxPhotos = 5
    static let maxDocuments = 3
    static let maxAudioRecordings = 1

    // MARK: - File Sizes

    static let maxDocumentBytes: Int64 = 10_000_000
    static let maxAudioBytes: Int64 = 5_000_000

    // MARK: - Audio Duration

    static let minAudioDuration: TimeInterval = 1
    static let maxAudioDuration: TimeInterval = 300
}

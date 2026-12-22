//
//  JournalAttachmentKind.swift
//  Kairo
//
//  Created by Andrii Kovner on 22.12.26.
//

import UniformTypeIdentifiers

nonisolated enum JournalAttachmentKind: Equatable, Sendable {

    // MARK: - Cases

    case document
    case audio
    case unknown

    // MARK: - Initialization

    init(contentTypeIdentifier: String) {

        guard let contentType = UTType(contentTypeIdentifier) else {
            self = .unknown
            return
        }

        if contentType == .pdf || contentType == .plainText {
            self = .document
        } else if contentType == .mpeg4Audio {
            self = .audio
        } else {
            self = .unknown
        }
    }
}

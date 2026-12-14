//
//  JournalEntry.swift
//  Kairo
//
//  Created by Andrii Kovner on 15.09.26.
//

import Foundation
import SwiftData

@Model
final class JournalEntry {
    // MARK: - Stored Properties
    
    @Attribute(.unique) var id: UUID
    
    var title: String
    var bodyText: String
    var entryDate: Date
    var createdAt: Date
    var updatedAt: Date
    var coverKey: String? = nil

    // MARK: - Relationships
    
    @Relationship(deleteRule: .cascade, inverse: \JournalPhoto.entry)
    var photos: [JournalPhoto] = []
    
    @Relationship(deleteRule: .cascade, inverse: \JournalFile.entry)
    var files: [JournalFile] = []
    
    // MARK: - Initialization
    
    init(
        id: UUID = UUID(),
        title: String,
        bodyText: String,
        entryDate: Date = .now,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        coverKey: String? = nil
    ) {
        self.id = id
        self.title = title
        self.bodyText = bodyText
        self.entryDate = entryDate
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.coverKey = coverKey
    }
}

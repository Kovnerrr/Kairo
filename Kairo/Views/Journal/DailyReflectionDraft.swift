//
//  DailyReflectionDraft.swift
//  Kairo
//
//  Created by Andrii Kovner on 01.12.26.
//

import Foundation

struct DailyReflectionDraft: Equatable {

    // MARK: - Identity

    let dayKey: String
    let originalID: UUID?
    let originalUpdatedAt: Date?

    // MARK: - Answers

    var wentWell: String
    var wasChallenging: String
    var gratefulFor: String

    // MARK: - Computed Properties

    var isEditing: Bool {
        originalID != nil
    }

    var trimmedWentWell: String {
        wentWell.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var trimmedWasChallenging: String {
        wasChallenging.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var trimmedGratefulFor: String {
        gratefulFor.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isValid: Bool {
        !trimmedWentWell.isEmpty ||
        !trimmedWasChallenging.isEmpty ||
        !trimmedGratefulFor.isEmpty
    }

    // MARK: - Initialization

    init(
        dayKey: String,
        wentWell: String = "",
        wasChallenging: String = "",
        gratefulFor: String = ""
    ) {
        self.dayKey = dayKey
        self.originalID = nil
        self.originalUpdatedAt = nil
        self.wentWell = wentWell
        self.wasChallenging = wasChallenging
        self.gratefulFor = gratefulFor
    }

    init(reflection: DailyReflection) {
        self.dayKey = reflection.dayKey
        self.originalID = reflection.id
        self.originalUpdatedAt = reflection.updatedAt
        self.wentWell = reflection.wentWell
        self.wasChallenging = reflection.wasChallenging
        self.gratefulFor = reflection.gratefulFor
    }
}

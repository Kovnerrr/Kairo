//
//  DailyReflectionDraftTests.swift
//  Kairo
//
//  Created by Andrii Kovner on 02.12.26.
//

import Foundation
import Testing
@testable import Kairo

@MainActor
struct DailyReflectionDraftTests {
    @Test
    func emptyDraftIsInvalid() {
        let draft = DailyReflectionDraft(
            dayKey: "2026-12-01"
        )

        #expect(!draft.isValid)
        #expect(!draft.isEditing)
        #expect(draft.originalID == nil)
        #expect(draft.originalUpdatedAt == nil)
    }

    @Test
    func whitespaceOnlyDraftIsInvalid() {
        let draft = DailyReflectionDraft(
            dayKey: "2026-12-01",
            wentWell: "   ",
            wasChallenging: "\n\n",
            gratefulFor: "\t "
        )

        #expect(!draft.isValid)
    }

    @Test(arguments: [
        ("Studied Swift", "", ""),
        ("", "Learning SwiftData", ""),
        ("", "", "My family")
    ])
    func singleAnswerIsValid(
        wentWell: String,
        wasChallenging: String,
        gratefulFor: String
    ) {
        let draft = DailyReflectionDraft(
            dayKey: "2026-12-01",
            wentWell: wentWell,
            wasChallenging: wasChallenging,
            gratefulFor: gratefulFor
        )

        #expect(draft.isValid)
    }

    @Test
    func trimsAnswersWithoutChangingOriginalText() {
        let draft = DailyReflectionDraft(
            dayKey: "2026-12-01",
            wentWell: "  Studied Swift  ",
            wasChallenging: "\nLearning\nSwiftData\n",
            gratefulFor: "\tMy family "
        )

        #expect(draft.trimmedWentWell == "Studied Swift")

        #expect(
            draft.trimmedWasChallenging == "Learning\nSwiftData"
        )

        #expect(draft.trimmedGratefulFor == "My family")

        #expect(draft.wentWell == "  Studied Swift  ")
    }

    @Test
    func initializesDraftFromReflection() {
        let timestamp = Date(
            timeIntervalSince1970: 1_700_000_000
        )

        let reflection = DailyReflection(
            dayKey: "2026-12-01",
            wentWell: "Studied Swift",
            wasChallenging: "Learning SwiftData",
            gratefulFor: "My family",
            updatedAt: timestamp
        )

        let draft = DailyReflectionDraft(
            reflection: reflection
        )

        #expect(draft.isEditing)
        #expect(draft.originalID == reflection.id)
        #expect(draft.originalUpdatedAt == timestamp)
        #expect(draft.dayKey == reflection.dayKey)
        #expect(draft.wentWell == reflection.wentWell)

        #expect(
            draft.wasChallenging == reflection.wasChallenging
        )

        #expect(draft.gratefulFor == reflection.gratefulFor)
    }

    @Test
    func editingDraftDoesNotChangeOriginalReflection() {
        let reflection = DailyReflection(
            dayKey: "2026-12-01",
            wentWell: "Original answer"
        )

        var draft = DailyReflectionDraft(
            reflection: reflection
        )

        draft.wentWell = "Changed answer"

        #expect(draft.wentWell == "Changed answer")
        #expect(reflection.wentWell == "Original answer")
    }
}

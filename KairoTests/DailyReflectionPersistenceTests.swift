//
//  DailyReflectionPersistenceTests.swift
//  Kairo
//
//  Created by Andrii Kovner on 02.12.26.
//

import Foundation
import SwiftData
import Testing
@testable import Kairo

@MainActor
struct DailyReflectionPersistenceTests {

    // MARK: - Helpers

    private func makeContainer() throws -> ModelContainer {
        let configuration = ModelConfiguration(
            isStoredInMemoryOnly: true
        )

        return try ModelContainer(
            for: DailyReflection.self,
            configurations: configuration
        )
    }

    // MARK: - Tests

    @Test
    func createsNewReflection() throws {
        let container = try makeContainer()
        let context = ModelContext(container)

        let timestamp = Date(
            timeIntervalSince1970: 1_700_000_000
        )

        let draft = DailyReflectionDraft(
            dayKey: "2026-12-01",
            wentWell: "  Studied Swift  "
        )

        let saved = try DailyReflectionPersistence.save(
            draft,
            in: context,
            now: timestamp
        )

        let readContext = ModelContext(container)

        let fetchedReflection = try DailyReflectionPersistence.fetch(
            dayKey: draft.dayKey,
            in: readContext
        )

        let fetched = try #require(fetchedReflection)

        #expect(fetched.id == saved.id)
        #expect(fetched.dayKey == draft.dayKey)
        #expect(fetched.wentWell == "Studied Swift")
        #expect(fetched.wasChallenging.isEmpty)
        #expect(fetched.gratefulFor.isEmpty)
        #expect(fetched.createdAt == timestamp)
        #expect(fetched.updatedAt == timestamp)
    }

    @Test
    func rejectsInvalidDraft() throws {
        let container = try makeContainer()
        let context = ModelContext(container)

        let draft = DailyReflectionDraft(
            dayKey: "2026-12-01"
        )

        #expect(
            throws: DailyReflectionSaveError.invalidDraft
        ) {
            try DailyReflectionPersistence.save(
                draft,
                in: context
            )
        }

        let reflections = try context.fetch(
            FetchDescriptor<DailyReflection>()
        )

        #expect(reflections.isEmpty)
    }

    @Test
    func rejectsDuplicateCreation() throws {
        let container = try makeContainer()
        let context = ModelContext(container)

        let firstDraft = DailyReflectionDraft(
            dayKey: "2026-12-01",
            wentWell: "First answer"
        )

        let secondDraft = DailyReflectionDraft(
            dayKey: "2026-12-01",
            wentWell: "Second answer"
        )

        try DailyReflectionPersistence.save(
            firstDraft,
            in: context
        )

        #expect(
            throws: DailyReflectionSaveError.reflectionAlreadyExists
        ) {
            try DailyReflectionPersistence.save(
                secondDraft,
                in: context
            )
        }

        let readContext = ModelContext(container)

        let reflections = try readContext.fetch(
            FetchDescriptor<DailyReflection>()
        )

        #expect(reflections.count == 1)

        let saved = try #require(reflections.first)

        #expect(saved.wentWell == "First answer")
    }

    @Test
    func updatesExistingReflection() throws {
        let container = try makeContainer()
        let context = ModelContext(container)

        let createdAt = Date(
            timeIntervalSince1970: 1_700_000_000
        )

        let updatedAt = createdAt.addingTimeInterval(60)

        let originalDraft = DailyReflectionDraft(
            dayKey: "2026-12-01",
            wentWell: "Original answer"
        )

        let original = try DailyReflectionPersistence.save(
            originalDraft,
            in: context,
            now: createdAt
        )

        let originalID = original.id

        var editedDraft = DailyReflectionDraft(
            reflection: original
        )

        editedDraft.wentWell = "  Updated answer  "
        editedDraft.gratefulFor = "My family"

        try DailyReflectionPersistence.save(
            editedDraft,
            in: context,
            now: updatedAt
        )

        let readContext = ModelContext(container)

        let reflections = try readContext.fetch(
            FetchDescriptor<DailyReflection>()
        )

        #expect(reflections.count == 1)

        let saved = try #require(reflections.first)

        #expect(saved.id == originalID)
        #expect(saved.dayKey == originalDraft.dayKey)
        #expect(saved.createdAt == createdAt)
        #expect(saved.updatedAt == updatedAt)
        #expect(saved.wentWell == "Updated answer")
        #expect(saved.gratefulFor == "My family")
    }

    @Test
    func rejectsStaleDraft() throws {
        let container = try makeContainer()
        let context = ModelContext(container)

        let createdAt = Date(
            timeIntervalSince1970: 1_700_000_000
        )

        let updatedAt = createdAt.addingTimeInterval(60)

        let original = try DailyReflectionPersistence.save(
            DailyReflectionDraft(
                dayKey: "2026-12-01",
                wentWell: "Original answer"
            ),
            in: context,
            now: createdAt
        )

        var firstDraft = DailyReflectionDraft(
            reflection: original
        )

        var secondDraft = DailyReflectionDraft(
            reflection: original
        )

        firstDraft.wentWell = "First edit"
        secondDraft.wentWell = "Second edit"

        try DailyReflectionPersistence.save(
            firstDraft,
            in: context,
            now: updatedAt
        )

        #expect(
            throws: DailyReflectionSaveError.reflectionChanged
        ) {
            try DailyReflectionPersistence.save(
                secondDraft,
                in: context,
                now: updatedAt.addingTimeInterval(60)
            )
        }

        let readContext = ModelContext(container)

        let fetchedReflection = try DailyReflectionPersistence.fetch(
            dayKey: "2026-12-01",
            in: readContext
        )

        let saved = try #require(fetchedReflection)

        #expect(saved.wentWell == "First edit")
        #expect(saved.updatedAt == updatedAt)
    }

    @Test
    func rejectsStaleDraftWhenClockDoesNotAdvance() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let dayKey = "2026-12-01"
        let fixedTime = Date(timeIntervalSince1970: 1_700_000_000)

        let original = try DailyReflectionPersistence.save(
            DailyReflectionDraft(dayKey: dayKey, wentWell: "Original answer"),
            in: context,
            now: fixedTime
        )

        var firstDraft = DailyReflectionDraft(reflection: original)
        var secondDraft = DailyReflectionDraft(reflection: original)
        firstDraft.wentWell = "First edit"
        secondDraft.wentWell = "Second edit"

        let firstSave = try DailyReflectionPersistence.save(
            firstDraft,
            in: context,
            now: fixedTime
        )

        #expect(firstSave.updatedAt > fixedTime)

        #expect(throws: DailyReflectionSaveError.reflectionChanged) {
            try DailyReflectionPersistence.save(
                secondDraft,
                in: context,
                now: fixedTime
            )
        }

        let readContext = ModelContext(container)
        let fetched = try DailyReflectionPersistence.fetch(
            dayKey: dayKey,
            in: readContext
        )
        let saved = try #require(fetched)

        #expect(saved.wentWell == "First edit")
    }

    @Test
    func rejectsEditingDeletedReflection() throws {
        let container = try makeContainer()
        let context = ModelContext(container)

        let reflection = try DailyReflectionPersistence.save(
            DailyReflectionDraft(
                dayKey: "2026-12-01",
                wentWell: "Original answer"
            ),
            in: context
        )

        var draft = DailyReflectionDraft(
            reflection: reflection
        )

        draft.wentWell = "Updated answer"

        context.delete(reflection)
        try context.save()

        #expect(
            throws: DailyReflectionSaveError.reflectionUnavailable
        ) {
            try DailyReflectionPersistence.save(
                draft,
                in: context
            )
        }

        let reflections = try context.fetch(
            FetchDescriptor<DailyReflection>()
        )

        #expect(reflections.isEmpty)
    }
}

//
//  DailyReflectionTests.swift
//  Kairo
//
//  Created by Andrii Kovner on 30.11.26.
//

import Foundation
import SwiftData
import Testing
@testable import Kairo

@MainActor
struct DailyReflectionTests {

    // MARK: - Helpers

    private func makeContainer() throws -> ModelContainer {
        let configuration = ModelConfiguration(
            isStoredInMemoryOnly: true
        )

        return try ModelContainer(
            for: DailyReflection.self, configurations: configuration
        )
    }

    // MARK: - Persistence Tests

    @Test
    func newContainerIsEmpty() throws {
        let container = try makeContainer()
        let context = ModelContext(container)

        let descriptor = FetchDescriptor<DailyReflection>()

        let reflections = try context.fetch(descriptor)

        #expect(reflections.isEmpty)
    }

    @Test
    func savesAndFetchesReflection() throws {
        let container = try makeContainer()
        let writeContext = ModelContext(container)

        let id = UUID()
        let createdAt = Date(timeIntervalSince1970: 1_700_000_000)
        let updatedAt = createdAt.addingTimeInterval(60)

        let reflection = DailyReflection(
            id: id,
            dayKey: "2026-11-30",
            wentWell: "Finished my Swift lesson",
            wasChallenging: "Learning SwiftData",
            gratefulFor: "Time with my family",
            createdAt: createdAt,
            updatedAt: updatedAt
        )

        writeContext.insert(reflection)

        try writeContext.save()

        let readContext = ModelContext(container)

        let descriptor = FetchDescriptor<DailyReflection>()
        let reflections = try readContext.fetch(descriptor)

        #expect(reflections.count == 1)

        let savedReflection = try #require(reflections.first)

        #expect(savedReflection.id == id)
        #expect(savedReflection.dayKey == "2026-11-30")
        #expect(savedReflection.wentWell == "Finished my Swift lesson")
        #expect(savedReflection.wasChallenging == "Learning SwiftData")
        #expect(savedReflection.gratefulFor == "Time with my family")
        #expect(savedReflection.createdAt == createdAt)
        #expect(savedReflection.updatedAt == updatedAt)
    }

    @Test
    func fetchesReflectionByDayKey() throws {
        let container = try makeContainer()
        let context = ModelContext(container)

        let yesterday = DailyReflection(
            dayKey: "2026-11-29",
            wentWell: "Went for a walk"
        )

        let today = DailyReflection(
            dayKey: "2026-11-30",
            wentWell: "Studied Swift"
        )

        context.insert(yesterday)
        context.insert(today)

        try context.save()

        let targetDayKey = "2026-11-30"

        let descriptor = FetchDescriptor<DailyReflection>(
            predicate: #Predicate<DailyReflection> { reflection in
                reflection.dayKey == targetDayKey
            }
        )

        let reflections = try context.fetch(descriptor)

        #expect(reflections.count == 1)

        let reflection = try #require(reflections.first)

        #expect(reflection.dayKey == targetDayKey)
        #expect(reflection.wentWell == "Studied Swift")
    }

    @Test
    func sortsReflectionsByDayDescending() throws {
        let container = try makeContainer()
        let context = ModelContext(container)

        context.insert(
            DailyReflection(dayKey: "2026-11-28")
        )

        context.insert(
            DailyReflection(dayKey: "2026-11-30")
        )

        context.insert(
            DailyReflection(dayKey: "2026-11-29")
        )

        try context.save()

        let descriptor = FetchDescriptor<DailyReflection>(
            sortBy: [
                SortDescriptor(
                    \DailyReflection.dayKey,
                    order: .reverse
                )
            ]
        )

        let reflections = try context.fetch(descriptor)

        #expect(
            reflections.map(\.dayKey) == [
                "2026-11-30",
                "2026-11-29",
                "2026-11-28"
            ]
        )
    }

    @Test
    func updatesExistingReflection() throws {
        let container = try makeContainer()
        let writeContext = ModelContext(container)

        let id = UUID()
        let createdAt = Date(timeIntervalSince1970: 1_700_000_000)
        let updatedAt = createdAt.addingTimeInterval(3600)

        let reflection = DailyReflection(
            id: id,
            dayKey: "2026-11-29",
            wentWell: "Original answer",
            createdAt: createdAt,
            updatedAt: createdAt
        )

        writeContext.insert(reflection)
        try writeContext.save()

        reflection.wentWell = "Updated answer"
        reflection.wasChallenging = "Learning new concepts"
        reflection.gratefulFor = "My family"
        reflection.updatedAt = updatedAt

        try writeContext.save()

        let readContext = ModelContext(container)

        let descriptor = FetchDescriptor<DailyReflection>()
        let reflections = try readContext.fetch(descriptor)

        #expect(reflections.count == 1)

        let savedReflection = try #require(reflections.first)

        #expect(savedReflection.id == id)
        #expect(savedReflection.dayKey == "2026-11-29")
        #expect(savedReflection.wentWell == "Updated answer")
        #expect(savedReflection.wasChallenging == "Learning new concepts")
        #expect(savedReflection.gratefulFor == "My family")
        #expect(savedReflection.createdAt == createdAt)
        #expect(savedReflection.updatedAt == updatedAt)
    }
}

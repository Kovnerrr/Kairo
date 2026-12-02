//
//  DailyReflectionPersistence.swift
//  Kairo
//
//  Created by Andrii Kovner on 02.12.26.
//

import Foundation
import SwiftData

@MainActor
enum DailyReflectionPersistence {

    // MARK: - Fetch

    static func fetch(
        dayKey: String,
        in context: ModelContext
    ) throws -> DailyReflection? {
        var descriptor = FetchDescriptor<DailyReflection>(
            predicate: #Predicate<DailyReflection> { reflection in
                reflection.dayKey == dayKey
            }
        )
        descriptor.fetchLimit = 1

        return try context.fetch(descriptor).first
    }

    // MARK: - Save

    @discardableResult
    static func save(
        _ draft: DailyReflectionDraft,
        in context: ModelContext,
        now: Date = .now
    ) throws -> DailyReflection {
        guard draft.isValid else {
            throw DailyReflectionSaveError.invalidDraft
        }

        let existingReflection = try fetch(dayKey: draft.dayKey, in: context)

        if draft.isEditing {
            guard let reflection = existingReflection,
                  reflection.id == draft.originalID else {
                throw DailyReflectionSaveError.reflectionUnavailable
            }

            guard reflection.updatedAt == draft.originalUpdatedAt else {
                throw DailyReflectionSaveError.reflectionChanged
            }

            return try update(reflection, with: draft, in: context, now: now)
        }

        guard existingReflection == nil else {
            throw DailyReflectionSaveError.reflectionAlreadyExists
        }

        return try create(from: draft, in: context, now: now)
    }

    // MARK: - Create

    private static func create(
        from draft: DailyReflectionDraft,
        in context: ModelContext,
        now: Date
    ) throws -> DailyReflection {
        let reflection = DailyReflection(
            dayKey: draft.dayKey,
            wentWell: draft.trimmedWentWell,
            wasChallenging: draft.trimmedWasChallenging,
            gratefulFor: draft.trimmedGratefulFor,
            createdAt: now,
            updatedAt: now
        )

        context.insert(reflection)

        do {
            try context.save()
            return reflection
        } catch {
            context.delete(reflection)
            throw error
        }
    }

    // MARK: - Update

    private static func update(
        _ reflection: DailyReflection,
        with draft: DailyReflectionDraft,
        in context: ModelContext,
        now: Date
    ) throws -> DailyReflection {
        let previousWentWell = reflection.wentWell
        let previousWasChallenging = reflection.wasChallenging
        let previousGratefulFor = reflection.gratefulFor
        let previousUpdatedAt = reflection.updatedAt

        reflection.wentWell = draft.trimmedWentWell
        reflection.wasChallenging = draft.trimmedWasChallenging
        reflection.gratefulFor = draft.trimmedGratefulFor
        reflection.updatedAt = max(now, previousUpdatedAt.addingTimeInterval(0.001))

        do {
            try context.save()
            return reflection
        } catch {
            reflection.wentWell = previousWentWell
            reflection.wasChallenging = previousWasChallenging
            reflection.gratefulFor = previousGratefulFor
            reflection.updatedAt = previousUpdatedAt

            throw error
        }
    }
}

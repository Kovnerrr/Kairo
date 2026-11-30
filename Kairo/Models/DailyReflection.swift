//
//  DailyReflection.swift
//  Kairo
//
//  Created by Andrii Kovner on 27.11.26.
//

import Foundation
import SwiftData

@Model
final class DailyReflection {

    @Attribute(.unique)
    var id: UUID

    @Attribute(.unique)
    var dayKey: String

    var wentWell: String
    var wasChallenging: String
    var gratefulFor: String

    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        dayKey: String,
        wentWell: String = "",
        wasChallenging: String = "",
        gratefulFor: String = "",
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.dayKey = dayKey
        self.wentWell = wentWell
        self.wasChallenging = wasChallenging
        self.gratefulFor = gratefulFor
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

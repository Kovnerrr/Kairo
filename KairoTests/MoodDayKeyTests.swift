//
//  MoodDayKeyTests.swift
//  Kairo
//
//  Created by Andrii Kovner on 27.11.26.
//

import Foundation
import Testing
@testable import Kairo

struct MoodDayKeyTests {

    @Test
    func sameInstantDifferentTimeZones() throws {
        let date = try #require(
            ISO8601DateFormatter().date(
                from: "2026-11-25T23:30:00Z"
            )
        )

        let berlin = try #require(
            TimeZone(identifier: "Europe/Berlin")
        )

        let newYork = try #require(
            TimeZone(identifier: "America/New_York")
        )

        let berlinKey = MoodDayKey.make(
            for: date,
            timeZone: berlin
        )

        let newYorkKey = MoodDayKey.make(
            for: date,
            timeZone: newYork
        )

        #expect(berlinKey == "2026-11-26")
        #expect(newYorkKey == "2026-11-25")
    }

    @Test
    func leapYear() throws {
        let date = try #require(
            ISO8601DateFormatter().date(
                from: "2024-02-29T12:00:00Z"
            )
        )

        let utc = try #require(
            TimeZone(secondsFromGMT: 0)
        )

        let key = MoodDayKey.make(
            for: date,
            timeZone: utc
        )

        #expect(key == "2024-02-29")
    }

    @Test
    func yearBoundary() throws {
        let date = try #require(
            ISO8601DateFormatter().date(
                from: "2026-12-31T23:30:00Z"
            )
        )

        let berlin = try #require(
            TimeZone(identifier: "Europe/Berlin")
        )

        let key = MoodDayKey.make(
            for: date,
            timeZone: berlin
        )

        #expect(key == "2027-01-01")
    }

    @Test
    func daylightSavingTime() throws {
        let berlin = try #require(
            TimeZone(identifier: "Europe/Berlin")
        )

        let before = try #require(
            ISO8601DateFormatter().date(
                from: "2026-03-29T00:30:00Z"
            )
        )

        let after = try #require(
            ISO8601DateFormatter().date(
                from: "2026-03-29T01:30:00Z"
            )
        )

        #expect(
            MoodDayKey.make(
                for: before,
                timeZone: berlin
            ) == "2026-03-29"
        )

        #expect(
            MoodDayKey.make(
                for: after,
                timeZone: berlin
            ) == "2026-03-29"
        )

        let lateEvening = try #require(
            ISO8601DateFormatter().date(
                from: "2026-03-29T22:30:00Z"
            )
        )

        let nextDayKey = MoodDayKey.make(
            for: lateEvening,
            timeZone: berlin
        )

        #expect(nextDayKey == "2026-03-30")
    }
}

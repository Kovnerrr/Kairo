//
//  ReflectionDateFormatterTests.swift
//  Kairo
//
//  Created by Andrii Kovner on 07.12.26.
//

import Foundation
import Testing
@testable import Kairo

@MainActor
struct ReflectionDateFormatterTests {

    // MARK: - Valid Dates

    @Test
    func formatsValidDate() {
        let result = ReflectionDateFormatter.string(
            for: "2026-12-07",
            locale: Locale(identifier: "en_US")
        )

        #expect(result.contains("Monday"))
        #expect(result.contains("December"))
        #expect(result.contains("7"))
        #expect(result.contains("2026"))
    }

    @Test
    func formatsLeapDay() {
        let result = ReflectionDateFormatter.string(
            for: "2024-02-29",
            locale: Locale(identifier: "en_US")
        )

        #expect(result.contains("Thursday"))
        #expect(result.contains("February"))
        #expect(result.contains("29"))
        #expect(result.contains("2024"))
    }

    // MARK: - Invalid Dates

    @Test(arguments: [
        "2023-02-29",
        "2026-04-31",
        "2026-02-30",
        "2026-13-01",
        "2026-00-01",
        "2026-12-00",
        "2026-12-32",
        "0000-01-01",
        "1900-02-29"
    ])
    func returnsOriginalKeyForInvalidDate(
        dayKey: String
    ) {
        let result = ReflectionDateFormatter.string(
            for: dayKey,
            locale: Locale(identifier: "en_US")
        )

        #expect(result == dayKey)
    }

    @Test(arguments: [
        "",
        "2026-1-07",
        "2026-12-7",
        "26-12-07",
        "2026/12/07",
        "2026.12.07",
        " 2026-12-07",
        "2026-12-07 ",
        "2026-AA-07",
        "２０２６-１２-０７"
    ])
    func returnsOriginalKeyForInvalidFormat(
        dayKey: String
    ) {
        let result = ReflectionDateFormatter.string(
            for: dayKey,
            locale: Locale(identifier: "en_US")
        )

        #expect(result == dayKey)
    }

    // MARK: - Localization

    @Test
    func formatsDateUsingGermanLocale() {
        let result = ReflectionDateFormatter.string(
            for: "2026-12-07",
            locale: Locale(identifier: "de_DE")
        )

        #expect(result.contains("Montag"))
        #expect(result.contains("Dezember"))
        #expect(result.contains("7"))
        #expect(result.contains("2026"))
    }

    @Test
    func preservesGregorianYearWithThaiLocale() {
        let result = ReflectionDateFormatter.string(
            for: "2026-12-07",
            locale: Locale(identifier: "th_TH")
        )

        #expect(result != "2026-12-07")
        #expect(result.contains("2026"))
        #expect(!result.contains("2569"))
    }

    // MARK: - Time Zone Independence

    @Test
    func preservesCalendarDaysAcrossTimeZones() throws {
        let berlin = try #require(
            TimeZone(identifier: "Europe/Berlin")
        )

        let losAngeles = try #require(
            TimeZone(identifier: "America/Los_Angeles")
        )

        let instant = Date(
            timeIntervalSince1970: 1_796_601_600
        )

        let berlinDayKey = MoodDayKey.make(
            for: instant,
            timeZone: berlin
        )

        let losAngelesDayKey = MoodDayKey.make(
            for: instant,
            timeZone: losAngeles
        )

        #expect(berlinDayKey == "2026-12-07")
        #expect(losAngelesDayKey == "2026-12-06")

        let locale = Locale(identifier: "en_US")

        let berlinResult = ReflectionDateFormatter.string(
            for: berlinDayKey,
            locale: locale
        )

        let losAngelesResult = ReflectionDateFormatter.string(
            for: losAngelesDayKey,
            locale: locale
        )

        #expect(berlinResult.contains("Monday"))
        #expect(berlinResult.contains("December 7"))

        #expect(losAngelesResult.contains("Sunday"))
        #expect(losAngelesResult.contains("December 6"))
    }
}

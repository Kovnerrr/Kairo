//
//  ReflectionDateFormatter.swift
//  Kairo
//
//  Created by Andrii Kovner on 07.12.26.
//

import Foundation

enum ReflectionDateFormatter {

    // MARK: - Formatting

    static func string(for dayKey: String, locale: Locale = .current) -> String {
        guard let date = date(from: dayKey) else {
            return dayKey
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt

        let style = Date.FormatStyle(
            date: .complete,
            time: .omitted,
            locale: locale,
            calendar: calendar,
            timeZone: .gmt
        )
        return date.formatted(style)
    }

    // MARK: - Parsing

    private static func date(
        from dayKey: String
    ) -> Date? {
        let bytes = Array(dayKey.utf8)

        guard bytes.count == 10,
              bytes[4] == 45,
              bytes[7] == 45 else {
            return nil
        }

        let digitPositions = [
            0, 1, 2, 3,
            5, 6,
            8, 9
        ]

        guard digitPositions.allSatisfy({
            (48...57).contains(bytes[$0])
        }) else {
            return nil
        }

        let components = dayKey.split(separator: "-")

        guard components.count == 3,
              let year = Int(components[0]),
              let month = Int(components[1]),
              let day = Int(components[2]),
              (1...9999).contains(year),
              (1...12).contains(month),
              (1...31).contains(day) else {
            return nil
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt

        let dateComponents = DateComponents(
            year: year,
            month: month,
            day: day
        )

        guard let date = calendar.date(
            from: dateComponents
        ) else {
            return nil
        }

        // Reject dates normalized by the calendar.
        let resolvedComponents = calendar.dateComponents(
            [.year, .month, .day],
            from: date
        )

        guard resolvedComponents.year == year,
              resolvedComponents.month == month,
              resolvedComponents.day == day else {
            return nil
        }

        return date
    }
}

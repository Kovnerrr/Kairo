//
//  JournalCover.swift
//  Kairo
//
//  Created by Andrii Kovner on 14.12.26.
//

import Foundation

// MARK: - Solid Presets

enum SolidPreset: String, CaseIterable {
    case sage = "sage"
    case lavender = "lavender"
    case sand = "sand"
    case ocean = "ocean"
    case rose = "rose"
    case slate = "slate"
}

// MARK: - Gradient Presets

enum GradientPreset: String, CaseIterable {
    case dawn = "dawn"
    case dusk = "dusk"
    case ocean = "ocean"
    case forest = "forest"
    case sunset = "sunset"
    case aurora = "aurora"
}

// MARK: - Journal Cover

enum JournalCover: Equatable {
    case none
    case solid(SolidPreset)
    case gradient(GradientPreset)
    case photo(UUID)
    case unknown(String)

    // MARK: - Initialization

    init(key: String?) {
        guard let key else {
            self = .none
            return
        }

        if key.hasPrefix("solid.") {
            let rawValue = String(
                key.dropFirst("solid.".count)
            )

            if let preset = SolidPreset(rawValue: rawValue) {
                self = .solid(preset)
                return
            }
        }

        if key.hasPrefix("gradient.") {
            let rawValue = String(
                key.dropFirst("gradient.".count)
            )

            if let preset = GradientPreset(rawValue: rawValue) {
                self = .gradient(preset)
                return
            }
        }

        if key.hasPrefix("photo:") {
            let rawValue = String(
                key.dropFirst("photo:".count)
            )

            if let id = UUID(uuidString: rawValue) {
                self = .photo(id)
                return
            }
        }

        // Preserve unsupported or malformed cover keys.
        self = .unknown(key)
    }

    // MARK: - Persistence

    var key: String? {
        switch self {
        case .none:
            return nil

        case .solid(let preset):
            return "solid.\(preset.rawValue)"

        case .gradient(let preset):
            return "gradient.\(preset.rawValue)"

        case .photo(let id):
            return "photo:\(id.uuidString)"

        case .unknown(let rawValue):
            return rawValue
        }
    }
}

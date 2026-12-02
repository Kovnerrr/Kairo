//
//  DailyReflectionSaveError.swift
//  Kairo
//
//  Created by Andrii Kovner on 02.12.26.
//

import Foundation

enum DailyReflectionSaveError: LocalizedError, Equatable {

    case invalidDraft
    case reflectionAlreadyExists
    case reflectionUnavailable
    case reflectionChanged

    var errorDescription: String? {
        switch self {
        case .invalidDraft:
            "Write at least one answer before saving."

        case .reflectionAlreadyExists:
            "A reflection already exists for this day. Reopen it before editing."

        case .reflectionUnavailable:
            "This reflection is no longer available."

        case .reflectionChanged:
            "This reflection has changed. Reopen it before saving."
        }
    }
}

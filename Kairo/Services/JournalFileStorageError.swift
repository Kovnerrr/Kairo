//
//  JournalFileStorageError.swift
//  Kairo
//
//  Created by Andrii Kovner on 05.11.26.
//

import Foundation

enum JournalFileStorageError: LocalizedError, Equatable {

    // MARK: - Cases

    case unsupportedType
    case fileTooLarge
    case emptyFile
    case invalidPDF
    case invalidTextEncoding
    case accessDenied
    case fileUnavailable
    case sessionUnavailable
    case invalidStoredFileName

    // Audio recording errors
    case invalidAudio
    case audioFileTooLarge
    case invalidAudioDuration
    case recordingAlreadyActive
    case recordingUnavailable

    // MARK: - Error Description

    var errorDescription: String? {
        switch self {
        case .unsupportedType:
            "This attachment type is not supported."

        case .fileTooLarge:
            "The file must be 10 MB or smaller."

        case .emptyFile:
            "The selected file is empty."

        case .invalidPDF:
            "The PDF file could not be opened."

        case .invalidTextEncoding:
            "Only UTF-8 text files are supported."

        case .accessDenied:
            "Kairo could not access the selected file."

        case .fileUnavailable:
            "The selected file is unavailable."

        case .sessionUnavailable:
            "The attachment session is no longer available."

        case .invalidStoredFileName:
            "The stored attachment filename is invalid."

        case .invalidAudio:
            "The audio recording could not be opened or has an unsupported format."

        case .audioFileTooLarge:
            "The audio recording must be 5 MB or smaller."

        case .invalidAudioDuration:
            "The audio recording must be between 1 second and 5 minutes long."

        case .recordingAlreadyActive:
            "An audio recording is already active or being finalized."

        case .recordingUnavailable:
            "The audio recording is no longer available."
        }
    }
}

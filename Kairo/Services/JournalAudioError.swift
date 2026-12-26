//
//  JournalAudioError.swift
//  Kairo
//
//  Created by Andrii Kovner on 22.12.26.
//

import Foundation

nonisolated enum JournalAudioError: LocalizedError, Equatable {

    // MARK: - Permission Errors

    case microphonePermissionDenied

    // MARK: - Recording Errors

    case recordingAlreadyActive
    case recordingFailed
    case invalidRecordingDuration
    case recordingResultPending

    // MARK: - Playback Errors

    case playbackFileUnavailable
    case playbackPreparationFailed
    case playbackFailed
    case invalidPlaybackDuration

    // MARK: - Audio Session Errors

    case audioSessionConfigurationFailed
    case audioSessionDeactivationFailed

    // MARK: - Storage Errors

    case recordingFinalizationFailed
    case recordingCancellationFailed

    // MARK: - LocalizedError

    var errorDescription: String? {
        switch self {

        case .microphonePermissionDenied:
            "Microphone access is required to record voice notes."

        case .recordingAlreadyActive:
            "An audio operation is already in progress."

        case .recordingFailed:
            "The audio recording could not be completed."

        case .invalidRecordingDuration:
            "The audio recording must be between 1 second and 5 minutes long."

        case .recordingResultPending:
            "The previous recording has not been processed yet."

        case .playbackFileUnavailable:
            "The audio attachment is unavailable."

        case .playbackPreparationFailed:
            "The audio recording could not be prepared for playback."

        case .playbackFailed:
            "The audio recording could not be played."

        case .invalidPlaybackDuration:
            "The audio recording has an invalid duration."

        case .audioSessionConfigurationFailed:
            "The audio session could not be configured."

        case .audioSessionDeactivationFailed:
            "The audio session could not be deactivated."

        case .recordingFinalizationFailed:
            "The audio recording could not be finalized."

        case .recordingCancellationFailed:
            "The audio recording could not be discarded."
        }
    }
}

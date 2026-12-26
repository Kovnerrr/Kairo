//
//  JournalAudioController.swift
//  Kairo
//
//  Created by Andrii Kovner on 22.12.26.
//

import Foundation
import AVFoundation
import AudioToolbox
import Observation
import UIKit


@MainActor
@Observable
final class JournalAudioController: NSObject {

    // MARK: - State

    enum State: Equatable {

        // MARK: - Idle

        case idle

        // MARK: - Recording

        case requestingPermission
        case preparing
        case recording
        case finalizing

        // MARK: - Playback

        case preparingPlayback
        case playing
        case paused
    }

    // MARK: - Observable Properties

    private(set) var state: State = .idle

    private(set) var elapsedTime: TimeInterval = 0

    private(set) var audioLevel: Float = 0

    private(set) var error: JournalAudioError?

    private(set) var completedRecording: ImportedJournalFile?

    // MARK: - Observable Playback Properties

    private(set) var playbackFileID: UUID?

    private(set) var playbackPosition: TimeInterval = 0

    private(set) var playbackDuration: TimeInterval = 0

    // MARK: - Audio Resources

    @ObservationIgnored
    private let audioSession = AVAudioSession.sharedInstance()

    @ObservationIgnored
    private var recorder: AVAudioRecorder?

    @ObservationIgnored
    private var player: (any JournalAudioPlaying)?

    @ObservationIgnored
    private var isAudioSessionActive = false

    @ObservationIgnored
    private var audioSessionObservers: [NSObjectProtocol] = []

    @ObservationIgnored
    private var backgroundTaskID: UIBackgroundTaskIdentifier = .invalid

    @ObservationIgnored
    private var backgroundTaskToken: UUID?

    private var isShuttingDown = false

    // MARK: - Recording Context

    @ObservationIgnored
    private var storage: JournalFileStorage?

    @ObservationIgnored
    private var sessionID: UUID?

    @ObservationIgnored
    private var recordingID: UUID?

    @ObservationIgnored
    private var operationID: UUID?

    @ObservationIgnored
    private var isCancellationRequested = false

    @ObservationIgnored
    private var completedRecordingStorage: JournalFileStorage?

    // MARK: - Tasks

    @ObservationIgnored
    private var meteringTask: Task<Void, Never>?

    @ObservationIgnored
    private var finalizationTask: Task<Void, Never>?

    @ObservationIgnored
    private var preparationTask: Task<Void, Never>?

    @ObservationIgnored
    private var cleanupTask: Task<Void, Never>?

    @ObservationIgnored
    private var shutdownTask: Task<Void, Never>?

    // MARK: - Playback Tasks

    @ObservationIgnored
    private var playbackPreparationTasks: [UUID: Task<Void, Never>] = [:]

    @ObservationIgnored
    private var playbackProgressTask: Task<Void, Never>?

    private var isPermissionRequestInProgress = false

    // MARK: - Dependencies

    @ObservationIgnored
    private let permissionProvider:
        (@MainActor () async -> Bool)?

    @ObservationIgnored
    private let recordingStarter:
        (@MainActor (URL) async throws -> Void)?

    @ObservationIgnored
    private let playerFactory:
        (@MainActor (Data) throws -> any JournalAudioPlaying)?

    @ObservationIgnored
    private let playbackDataProvider:
        (@MainActor (JournalFileDraft, JournalFileStorage) async throws -> Data)?

    @ObservationIgnored
    private let playbackSessionActivator:
        (@MainActor () throws -> Void)?

    @ObservationIgnored
    private let audioSessionDeactivator:
        (@MainActor () throws -> Void)?

    // MARK: - Initialization

    init(
        permissionProvider:
            (@MainActor () async -> Bool)? = nil,

        recordingStarter:
            (@MainActor (URL) async throws -> Void)? = nil,

        playerFactory:
            (@MainActor (Data) throws -> any JournalAudioPlaying)? = nil,

        playbackDataProvider:
            (@MainActor (JournalFileDraft, JournalFileStorage) async throws -> Data)? = nil,

        playbackSessionActivator:
            (@MainActor () throws -> Void)? = nil,

        audioSessionDeactivator:
            (@MainActor () throws -> Void)? = nil
    ) {

        self.permissionProvider = permissionProvider

        self.recordingStarter = recordingStarter

        self.playerFactory = playerFactory

        self.playbackDataProvider = playbackDataProvider

        self.playbackSessionActivator = playbackSessionActivator

        self.audioSessionDeactivator = audioSessionDeactivator

        super.init()
    }

    // MARK: - Computed Properties

    var isRecording: Bool {
        state == .recording
    }

    var isBusy: Bool {
        state != .idle
    }

    var canStartRecording: Bool {
        state == .idle &&
        completedRecording == nil &&
        !isPermissionRequestInProgress &&
        !isShuttingDown
    }

    // MARK: - Playback Computed Properties

    var isPlaying: Bool {
        state == .playing
    }

    var isPaused: Bool {
        state == .paused
    }

    var isPlaybackActive: Bool {

        switch state {

        case .preparingPlayback, .playing, .paused:
            return true

        case .idle,
             .requestingPermission,
             .preparing,
             .recording,
             .finalizing:
            return false
        }
    }

    var playbackProgress: Double {

        guard playbackDuration.isFinite,
              playbackDuration > 0,
              playbackPosition.isFinite else {
            return 0
        }

        return min(
            max(playbackPosition / playbackDuration, 0),
            1
        )
    }

    // MARK: - Recording

    func startRecording(
        sessionID: UUID,
        storage: JournalFileStorage
    ) async {

        guard !Task.isCancelled else {
            return
        }

        guard state == .idle, !isPermissionRequestInProgress, !isShuttingDown else {
            error = .recordingAlreadyActive
            return
        }

        guard completedRecording == nil else {
            error = .recordingResultPending
            return
        }

        error = nil
        elapsedTime = 0
        audioLevel = 0
        isCancellationRequested = false

        let operation = beginOperation()

        state = .requestingPermission
        registerAudioSessionObservers(operation: operation)

        isPermissionRequestInProgress = true

        let granted = await requestMicrophonePermission()

        isPermissionRequestInProgress = false

        guard isCurrentOperation(operation) else {
            return
        }

        guard !Task.isCancelled else {
            invalidateOperation()
            state = .idle
            return
        }

        guard granted else {
            error = .microphonePermissionDenied
            invalidateOperation()
            state = .idle
            return
        }

        state = .preparing

        self.storage = storage
        self.sessionID = sessionID

        let task = Task { [weak self] in

            guard let self else {
                return
            }

            await self.prepareRecording(
                sessionID: sessionID,
                storage: storage,
                operation: operation
            )
        }

        preparationTask = task

        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private func prepareRecording(
        sessionID: UUID,
        storage: JournalFileStorage,
        operation: UUID
    ) async {

        defer {
            if isCurrentOperation(operation) {
                preparationTask = nil
            }
        }

        do {

            try Task.checkCancellation()

            let reservation = try await storage.beginAudioRecording(
                sessionID: sessionID
            )

            // Discard a reservation returned by an outdated operation.
            guard isCurrentOperation(operation) else {

                try? await storage.cancelAudioRecording(
                    sessionID: sessionID,
                    recordingID: reservation.recordingID
                )

                return
            }

            recordingID = reservation.recordingID

            try Task.checkCancellation()

            guard !isCancellationRequested else {
                throw CancellationError()
            }

            if let recordingStarter {

                try await recordingStarter(reservation.url)

                try Task.checkCancellation()

                guard isCurrentOperation(operation),
                      !isCancellationRequested else {
                    throw CancellationError()
                }

            } else {

                try activateRecordingSession()

                let newRecorder = try makeRecorder(
                    at: reservation.url
                )

                recorder = newRecorder

                guard newRecorder.prepareToRecord() else {
                    throw JournalAudioError.recordingFailed
                }

                guard newRecorder.record(
                    forDuration: JournalAttachmentLimits.maxAudioDuration
                ) else {
                    throw JournalAudioError.recordingFailed
                }
            }

            state = .recording

            if recorder != nil {
                startMetering(operation: operation)
            }

        } catch {

            guard isCurrentOperation(operation) else {
                return
            }

            await handleRecordingStartFailure(
                error,
                operation: operation
            )
        }
    }

    // MARK: - Recording Metering

    private func startMetering(operation: UUID) {

        stopMetering()

        meteringTask = Task { [weak self] in

            while !Task.isCancelled {

                guard self?.updateMeters(
                    operation: operation
                ) == true else {
                    return
                }

                do {

                    try await Task.sleep(
                        for: .milliseconds(100)
                    )

                } catch {
                    return
                }
            }
        }
    }

    private func updateMeters(
        operation: UUID
    ) -> Bool {

        guard isCurrentOperation(operation),
              state == .recording,
              let recorder else {
            return false
        }

        recorder.updateMeters()

        elapsedTime = min(
            recorder.currentTime,
            JournalAttachmentLimits.maxAudioDuration
        )

        let power = recorder.averagePower(
            forChannel: 0
        )

        // Convert decibels into a normalized audio level.
        audioLevel = min(
            max(pow(10, power / 20), 0),
            1
        )

        return true
    }

    private func stopMetering() {

        meteringTask?.cancel()
        meteringTask = nil

        audioLevel = 0
    }

    // MARK: - Recording Finalization

    func stopRecording() async {

        if state == .finalizing {

            let task = finalizationTask ?? cleanupTask

            await task?.value

            return
        }

        guard state == .recording,
              let operation = operationID else {
            return
        }

        beginFinalization(operation: operation)

        await finalizationTask?.value
    }

    private func beginFinalization(operation: UUID) {

        guard isCurrentOperation(operation),
              state == .recording,
              let storage,
              let sessionID,
              let recordingID else {
            return
        }

        // Prevent duplicate finalization before stopping the recorder.
        state = .finalizing

        stopMetering()

        recorder?.delegate = nil
        recorder?.stop()
        recorder = nil

        deactivateAudioSession()

        finalizationTask = Task { [weak self] in

            do {

                let recording = try await storage.finishAudioRecording(
                    sessionID: sessionID,
                    recordingID: recordingID
                )

                guard let self else {

                    try? await storage.discardCompletedRecording(
                        recording
                    )

                    return
                }

                if Task.isCancelled ||
                    self.isCancellationRequested ||
                    !self.isCurrentOperation(operation) {

                    do {

                        try await storage.discardCompletedRecording(
                            recording
                        )

                    } catch {

                        if self.isCurrentOperation(operation) {
                            self.error = .recordingCancellationFailed
                        }
                    }

                } else {

                    self.completedRecording = recording
                    self.completedRecordingStorage = storage
                }

            } catch {

                guard let self,
                      self.isCurrentOperation(operation) else {
                    return
                }

                if !Task.isCancelled &&
                    !self.isCancellationRequested {

                    if let storageError = error as? JournalFileStorageError,
                       storageError == .invalidAudioDuration {
                        self.error = .invalidRecordingDuration
                    } else {
                        self.error = .recordingFinalizationFailed
                    }
                }
            }

            guard let self,
                  self.isCurrentOperation(operation) else {
                return
            }

            self.completeRecordingOperation()
        }
    }

    // MARK: - Recording Cancellation

    func cancelRecording() async {

        switch state {

        case .preparingPlayback, .playing, .paused:

            // Recording cancellation must not affect playback.
            return

        case .idle:

            await discardPendingRecording()

        case .requestingPermission:

            invalidateOperation()

            resetRecordingContext()

            state = .idle

        case .preparing:

            isCancellationRequested = true

            let task = preparationTask

            task?.cancel()

            await task?.value

        case .recording:

            guard let operation = operationID else {
                return
            }

            isCancellationRequested = true

            await handleRecordingStartFailure(
                CancellationError(),
                operation: operation
            )

        case .finalizing:

            isCancellationRequested = true

            if let task = finalizationTask {

                task.cancel()

                await task.value

            } else {

                await cleanupTask?.value
            }
        }
    }

    private func discardPendingRecording() async {

        guard let recording = completedRecording,
              let storage = completedRecordingStorage else {
            return
        }

        state = .finalizing

        let task = Task { [weak self] in

            do {

                try await storage.discardCompletedRecording(
                    recording
                )

                self?.completedRecording = nil
                self?.completedRecordingStorage = nil

            } catch {

                self?.error = .recordingCancellationFailed
            }

            self?.cleanupTask = nil
            self?.isCancellationRequested = false
            self?.state = .idle
        }

        cleanupTask = task

        await task.value
    }

    // MARK: - Microphone Permission

    private func requestMicrophonePermission() async -> Bool {

        if let permissionProvider {
            return await permissionProvider()
        }

        switch AVAudioApplication.shared.recordPermission {

        case .granted:
            return true

        case .denied:
            return false

        case .undetermined:
            return await AVAudioApplication.requestRecordPermission()

        @unknown default:
            return false
        }
    }

    // MARK: - Audio Session

    private func activateRecordingSession() throws {

        do {

            try audioSession.setCategory(
                .record,
                mode: .default,
                options: []
            )

            try audioSession.setActive(true)

            isAudioSessionActive = true

        } catch {
            throw JournalAudioError.audioSessionConfigurationFailed
        }
    }

    private func deactivateAudioSession() {

        guard isAudioSessionActive else {
            return
        }

        do {

            if let audioSessionDeactivator {

                try audioSessionDeactivator()

            } else {

                try audioSession.setActive(
                    false,
                    options: .notifyOthersOnDeactivation
                )
            }

            isAudioSessionActive = false

        } catch {

            if self.error == nil {
                self.error = .audioSessionDeactivationFailed
            }
        }
    }

    // MARK: - Audio Session Observers

    private func registerAudioSessionObservers(
        operation: UUID
    ) {

        guard audioSessionObservers.isEmpty else {
            return
        }

        let notificationCenter = NotificationCenter.default

        let interruptionObserver = notificationCenter.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: audioSession,
            queue: .main
        ) { [weak self] notification in

            guard let typeValue = notification.userInfo?[
                AVAudioSessionInterruptionTypeKey
            ] as? UInt,
                  let type = AVAudioSession.InterruptionType(
                    rawValue: typeValue
                  ),
                  type == .began else {
                return
            }

            Task { @MainActor [weak self] in

                guard let self,
                      self.isCurrentOperation(operation) else {
                    return
                }

                await self.handleAudioInterruption()
            }
        }

        let routeChangeObserver = notificationCenter.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: audioSession,
            queue: .main
        ) { [weak self] notification in

            guard let reasonValue = notification.userInfo?[
                AVAudioSessionRouteChangeReasonKey
            ] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(
                    rawValue: reasonValue
                  ),
                  reason == .oldDeviceUnavailable,
                  let previousRoute = notification.userInfo?[
                    AVAudioSessionRouteChangePreviousRouteKey
                  ] as? AVAudioSessionRouteDescription else {
                return
            }

            let previousInputIDs = Set(
                previousRoute.inputs.map(\.uid)
            )

            let previousOutputIDs = Set(
                previousRoute.outputs.map(\.uid)
            )

            Task { @MainActor [weak self] in

                guard let self,
                      self.isCurrentOperation(operation),
                      !self.isShuttingDown else {
                    return
                }

                switch self.state {

                case .recording:

                    let currentInputIDs = Set(
                        self.audioSession.currentRoute.inputs.map(\.uid)
                    )

                    guard !previousInputIDs
                        .subtracting(currentInputIDs)
                        .isEmpty else {
                        return
                    }

                    await self.handleExternalStop()

                case .playing, .preparingPlayback:

                    let currentOutputIDs = Set(
                        self.audioSession.currentRoute.outputs.map(\.uid)
                    )

                    guard !previousOutputIDs
                        .subtracting(currentOutputIDs)
                        .isEmpty else {
                        return
                    }

                    await self.handleAudioInterruption()

                default:

                    break
                }
            }
        }

        let backgroundObserver = notificationCenter.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in

            Task { @MainActor [weak self] in

                guard let self,
                      self.isCurrentOperation(operation) else {
                    return
                }

                await self.handleApplicationBackground()
            }
        }

        audioSessionObservers = [
            interruptionObserver,
            routeChangeObserver,
            backgroundObserver
        ]
    }

    private func removeAudioSessionObservers() {

        let notificationCenter = NotificationCenter.default

        for observer in audioSessionObservers {
            notificationCenter.removeObserver(observer)
        }

        audioSessionObservers.removeAll()
    }

    // MARK: - External Audio Events

    private func handleAudioInterruption() async {

        guard !isShuttingDown else {
            return
        }

        switch state {

        case .playing:

            pausePlayback()

        case .paused:

            break

        case .preparingPlayback:

            stopPlayback()

        default:

            await handleExternalStop()
        }
    }

    private func handleExternalStop() async {

        guard !isShuttingDown else {
            return
        }

        switch state {

        case .requestingPermission, .preparing:

            await cancelRecording()

        case .recording:

            await stopRecording()

        case .finalizing:

            let task = finalizationTask ?? cleanupTask

            await task?.value

        case .preparingPlayback, .playing, .paused:

            stopPlayback()

        case .idle:

            break
        }
    }

    // MARK: - Background Execution

    private func handleApplicationBackground() async {

        guard state != .idle,
              !isShuttingDown else {
            return
        }

        // Playback does not continue in the background.
        if isPlaybackActive {

            stopPlayback()

            return
        }

        let token = beginBackgroundTask()

        defer {
            if let token {
                endBackgroundTask(token: token)
            }
        }

        await handleExternalStop()
    }

    private func beginBackgroundTask() -> UUID? {

        guard backgroundTaskID == .invalid else {
            return nil
        }

        let token = UUID()
        let operation = operationID

        backgroundTaskToken = token

        let taskID = UIApplication.shared.beginBackgroundTask(
            withName: "Kairo Voice Journal Finalization"
        ) { [weak self] in

            guard let self,
                  self.backgroundTaskToken == token else {
                return
            }

            // Cancel only the operation that owns this task.
            if self.operationID == operation {
                self.finalizationTask?.cancel()
                self.preparationTask?.cancel()
            }

            self.endBackgroundTask(token: token)
        }

        guard taskID != .invalid else {
            backgroundTaskToken = nil
            return nil
        }

        backgroundTaskID = taskID

        return token
    }

    private func endBackgroundTask(token: UUID) {

        guard backgroundTaskToken == token,
              backgroundTaskID != .invalid else {
            return
        }

        let taskID = backgroundTaskID

        backgroundTaskID = .invalid
        backgroundTaskToken = nil

        UIApplication.shared.endBackgroundTask(taskID)
    }

    // MARK: - Audio Playback

    func play(
        _ file: JournalFileDraft,
        storage: JournalFileStorage
    ) async {

        guard !Task.isCancelled,
              !isShuttingDown else {
            return
        }

        // Recording and playback must never run simultaneously.
        guard state == .idle || isPlaybackActive else {
            error = .recordingAlreadyActive
            return
        }

        guard file.attachmentKind == .audio else {
            error = .playbackFileUnavailable
            return
        }

        // Stop the previous playback before switching sources.
        stopPlayback()

        error = nil

        let operation = beginOperation()

        playbackFileID = file.id

        state = .preparingPlayback

        registerAudioSessionObservers(
            operation: operation
        )

        let task = Task { [weak self] in

            guard let self else {
                return
            }

            await self.preparePlayback(
                file,
                storage: storage,
                operation: operation
            )
        }

        playbackPreparationTasks[operation] = task

        await withTaskCancellationHandler {

            await task.value

        } onCancel: {

            task.cancel()
        }
    }

    private func preparePlayback(
        _ file: JournalFileDraft,
        storage: JournalFileStorage,
        operation: UUID
    ) async {

        defer {
            playbackPreparationTasks.removeValue(forKey: operation)
        }

        do {

            try Task.checkCancellation()

            let data: Data

            if let playbackDataProvider {

                data = try await playbackDataProvider(
                    file,
                    storage
                )

            } else {

                data = try await storage.playbackData(
                    for: file
                )
            }

            guard isCurrentOperation(operation),
                  state == .preparingPlayback else {
                return
            }

            try Task.checkCancellation()

            guard !isShuttingDown else {
                throw CancellationError()
            }

            let newPlayer = try makePlayer(
                data: data
            )

            player = newPlayer

            try activatePlaybackSession()

            guard newPlayer.prepareToPlay() else {
                throw JournalAudioError.playbackPreparationFailed
            }

            guard newPlayer.play() else {
                throw JournalAudioError.playbackFailed
            }

            playbackDuration = newPlayer.duration

            playbackPosition = newPlayer.currentTime

            state = .playing

            startPlaybackProgress(operation: operation)

        } catch {

            guard isCurrentOperation(operation) else {
                return
            }

            if !Task.isCancelled,
               !(error is CancellationError) {

                self.error = error as? JournalAudioError
                    ?? .playbackFileUnavailable
            }

            stopPlayback()
        }
    }

    // MARK: - Playback Controls

    func pausePlayback() {

        guard state == .playing,
              let player else {
            return
        }

        player.pause()

        playbackPosition = player.currentTime

        stopPlaybackProgress()

        state = .paused

        deactivateAudioSession()
    }

    func resumePlayback() {

        guard state == .paused,
              !isShuttingDown,
              let player,
              let operation = operationID else {
            return
        }

        error = nil

        do {

            try activatePlaybackSession()

            guard player.play() else {
                throw JournalAudioError.playbackFailed
            }

            playbackPosition = player.currentTime

            state = .playing

            startPlaybackProgress(operation: operation)

        } catch {

            self.error = error as? JournalAudioError
                ?? .playbackFailed

            stopPlayback()
        }
    }

    // MARK: - Playback Progress

    private func startPlaybackProgress(operation: UUID) {

        stopPlaybackProgress()

        playbackProgressTask = Task { [weak self] in

            while !Task.isCancelled {

                guard self?.updatePlaybackProgress(
                    operation: operation
                ) == true else {
                    return
                }

                do {

                    try await Task.sleep(
                        for: .milliseconds(200)
                    )

                } catch {
                    return
                }
            }
        }
    }

    private func updatePlaybackProgress(
        operation: UUID
    ) -> Bool {

        guard isCurrentOperation(operation),
              state == .playing,
              let player else {
            return false
        }

        let position = player.currentTime

        guard position.isFinite else {
            error = .playbackFailed

            stopPlayback()

            return false
        }

        playbackPosition = min(
            max(position, 0),
            playbackDuration
        )

        return true
    }

    private func stopPlaybackProgress() {

        playbackProgressTask?.cancel()
        playbackProgressTask = nil
    }

    // MARK: - Playback Seeking

    func seek(to time: TimeInterval) {

        guard state == .playing || state == .paused,
              let player,
              time.isFinite,
              playbackDuration.isFinite,
              playbackDuration > 0 else {
            return
        }

        let targetPosition = min(
            max(time, 0),
            playbackDuration
        )

        // Seeking to the end completes playback.
        guard targetPosition < playbackDuration else {

            stopPlayback()

            return
        }

        player.currentTime = targetPosition

        playbackPosition = player.currentTime
    }

    // MARK: - Playback Session

    private func activatePlaybackSession() throws {

        do {

            if let playbackSessionActivator {

                try playbackSessionActivator()

            } else {

                try audioSession.setCategory(
                    .playback,
                    mode: .default,
                    options: []
                )

                try audioSession.setActive(true)
            }

            isAudioSessionActive = true

        } catch {
            throw JournalAudioError.audioSessionConfigurationFailed
        }
    }

    // MARK: - Player Configuration

    private func makePlayer(
        data: Data
    ) throws -> any JournalAudioPlaying {

        guard !data.isEmpty,
              Int64(data.count)
                <= JournalAttachmentLimits.maxAudioBytes else {
            throw JournalAudioError.playbackFileUnavailable
        }

        let newPlayer: any JournalAudioPlaying

        do {

            if let playerFactory {

                newPlayer = try playerFactory(data)

            } else {

                newPlayer = try AVAudioPlayer(
                    data: data
                )
            }

        } catch {
            throw JournalAudioError.playbackPreparationFailed
        }

        guard newPlayer.duration.isFinite,
              newPlayer.duration > 0 else {
            throw JournalAudioError.invalidPlaybackDuration
        }

        newPlayer.delegate = self

        newPlayer.numberOfLoops = 0

        return newPlayer
    }

    // MARK: - Playback Cleanup

    private func resetPlaybackContext() {

        stopPlaybackProgress()

        player?.delegate = nil
        player?.stop()
        player = nil

        playbackFileID = nil
        playbackPosition = 0
        playbackDuration = 0
    }

    func stopPlayback() {

        guard isPlaybackActive else {
            return
        }

        let operation = operationID

        // Reject any late playback preparation result.
        invalidateOperation()

        if let operation {
            playbackPreparationTasks[operation]?.cancel()
        }

        resetPlaybackContext()

        deactivateAudioSession()

        state = .idle
    }

    // MARK: - Recorder Configuration

    private func makeRecorder(
        at url: URL
    ) throws -> AVAudioRecorder {

        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 44_100.0,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 64_000
        ]

        let recorder: AVAudioRecorder

        do {

            recorder = try AVAudioRecorder(
                url: url,
                settings: settings
            )

        } catch {
            throw JournalAudioError.recordingFailed
        }

        recorder.delegate = self
        recorder.isMeteringEnabled = true

        return recorder
    }

    // MARK: - Operation Lifecycle

    private func beginOperation() -> UUID {

        let id = UUID()

        operationID = id

        return id
    }

    private func isCurrentOperation(_ id: UUID) -> Bool {
        operationID == id
    }

    private func invalidateOperation() {
        operationID = nil
        removeAudioSessionObservers()
    }

    // MARK: - Recording Cleanup

    private func handleRecordingStartFailure(
        _ underlyingError: Error,
        operation: UUID
    ) async {

        guard isCurrentOperation(operation) else {
            return
        }

        if let task = cleanupTask {

            await task.value

            return
        }

        if !(underlyingError is CancellationError) {

            error = underlyingError as? JournalAudioError
                ?? .recordingFailed
        }

        // Keep the controller busy while releasing resources.
        state = .finalizing

        stopMetering()

        recorder?.delegate = nil
        recorder?.stop()
        recorder = nil

        deactivateAudioSession()

        let storage = self.storage
        let sessionID = self.sessionID
        let recordingID = self.recordingID

        // Mandatory cleanup must not be cancelled.
        let task = Task { [weak self] in

            if let storage,
               let sessionID,
               let recordingID {

                do {

                    try await storage.cancelAudioRecording(
                        sessionID: sessionID,
                        recordingID: recordingID
                    )

                } catch {

                    if self?.error == nil {

                        self?.error = .recordingCancellationFailed
                    }
                }
            }

            guard let self,
                  self.isCurrentOperation(operation) else {
                return
            }

            self.completeRecordingOperation()
        }

        cleanupTask = task

        await task.value
    }

    private func completeRecordingOperation() {

        stopMetering()

        preparationTask = nil

        finalizationTask = nil

        cleanupTask = nil

        deactivateAudioSession()

        resetRecordingContext()

        invalidateOperation()

        state = .idle
    }

    private func resetRecordingContext() {

        recorder = nil

        storage = nil
        sessionID = nil
        recordingID = nil

        elapsedTime = 0
        audioLevel = 0

        isCancellationRequested = false
    }

    // MARK: - Controller Shutdown

    func shutdown() async {

        if let shutdownTask {

            await shutdownTask.value

            return
        }

        guard !isShuttingDown else {
            return
        }

        isShuttingDown = true
        isCancellationRequested = true

        preparationTask?.cancel()

        stopPlayback()

        // Cancel and retain all unfinished playback preparations.
        let pendingPlaybackTasks = Array(
            playbackPreparationTasks.values
        )

        for task in pendingPlaybackTasks {
            task.cancel()
        }

        removeAudioSessionObservers()

        let task = Task { [weak self] in

            guard let self else {
                return
            }

            // Stop recording before waiting for pending playback tasks.
            await self.cancelRecording()

            // Wait until all playback preparations release their resources.
            for pendingTask in pendingPlaybackTasks {
                await pendingTask.value
            }

            // Discard a recording not transferred to the form.
            await self.discardPendingRecording()

            self.stopMetering()
            self.deactivateAudioSession()

            if let token = self.backgroundTaskToken {
                self.endBackgroundTask(token: token)
            }
        }

        shutdownTask = task

        await task.value

        shutdownTask = nil
    }

    // MARK: - Completed Recording

    func takeCompletedRecording() -> ImportedJournalFile? {

        guard state == .idle else {
            return nil
        }

        let recording = completedRecording

        completedRecording = nil
        completedRecordingStorage = nil

        return recording
    }

    // MARK: - Error Management

    func clearError() {
        error = nil
    }
}

// MARK: - AVAudioRecorderDelegate

extension JournalAudioController: AVAudioRecorderDelegate {

    nonisolated func audioRecorderDidFinishRecording(
        _ recorder: AVAudioRecorder,
        successfully flag: Bool
    ) {

        let recorderID = ObjectIdentifier(recorder)

        Task { @MainActor [weak self] in

            guard let self,
                  self.state == .recording,
                  let currentRecorder = self.recorder,
                  ObjectIdentifier(currentRecorder) == recorderID,
                  let operation = self.operationID else {
                return
            }

            if flag {

                self.beginFinalization(
                    operation: operation
                )

            } else {

                await self.handleRecordingStartFailure(
                    JournalAudioError.recordingFailed,
                    operation: operation
                )
            }
        }
    }

    nonisolated func audioRecorderEncodeErrorDidOccur(
        _ recorder: AVAudioRecorder,
        error: Error?
    ) {

        let recorderID = ObjectIdentifier(recorder)

        Task { @MainActor [weak self] in

            guard let self,
                  self.state == .recording,
                  let currentRecorder = self.recorder,
                  ObjectIdentifier(currentRecorder) == recorderID,
                  let operation = self.operationID else {
                return
            }

            await self.handleRecordingStartFailure(
                JournalAudioError.recordingFailed,
                operation: operation
            )
        }
    }
}

// MARK: - AVAudioPlayerDelegate

extension JournalAudioController: AVAudioPlayerDelegate {

    nonisolated func audioPlayerDidFinishPlaying(
        _ player: AVAudioPlayer,
        successfully flag: Bool
    ) {

        Task { @MainActor [weak self, weak player] in

            guard let self,
                  let player,
                  !self.isShuttingDown,
                  self.state == .playing,
                  let currentPlayer = self.player,
                  currentPlayer === player else {
                return
            }

            // Ignore a delayed completion if playback has resumed.
            guard !currentPlayer.isPlaying else {
                return
            }

            if !flag {
                self.error = .playbackFailed
            }

            self.stopPlayback()
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(
        _ player: AVAudioPlayer,
        error: Error?
    ) {

        Task { @MainActor [weak self, weak player] in

            guard let self,
                  let player,
                  !self.isShuttingDown,
                  self.isPlaybackActive,
                  let currentPlayer = self.player,
                  currentPlayer === player else {
                return
            }

            self.error = .playbackFailed

            self.stopPlayback()
        }
    }
}

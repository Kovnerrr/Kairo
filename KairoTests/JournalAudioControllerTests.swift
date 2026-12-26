//
//  JournalAudioControllerTests.swift
//  Kairo
//
//  Created by Andrii Kovner on 26.12.26.
//

import Foundation
import AVFoundation
import Testing
@testable import Kairo

// MARK: - Async Test Synchronization

@MainActor
final class AudioTestGate {

    private var isOpen = false

    private var continuations: [
        CheckedContinuation<Void, Never>
    ] = []

    func wait() async {

        guard !isOpen else {
            return
        }

        await withCheckedContinuation { continuation in
            continuations.append(continuation)
        }
    }

    func open() {

        guard !isOpen else {
            return
        }

        isOpen = true

        let waiting = continuations

        continuations.removeAll()

        for continuation in waiting {
            continuation.resume()
        }
    }
}

// MARK: - Mock Audio Player

@MainActor
final class MockAudioPlayer: JournalAudioPlaying {

    // MARK: - Playback Properties

    var duration: TimeInterval = 120

    var currentTime: TimeInterval = 0

    private(set) var isPlaying = false

    weak var delegate: (any AVAudioPlayerDelegate)?

    var numberOfLoops = 0

    // MARK: - Configurable Results

    var prepareResult = true

    var playResult = true

    // MARK: - Call Tracking

    private(set) var prepareCallCount = 0

    private(set) var playCallCount = 0

    private(set) var pauseCallCount = 0

    private(set) var stopCallCount = 0

    // MARK: - Playback Controls

    func prepareToPlay() -> Bool {

        prepareCallCount += 1

        return prepareResult
    }

    func play() -> Bool {

        playCallCount += 1

        isPlaying = playResult

        return playResult
    }

    func pause() {

        pauseCallCount += 1

        isPlaying = false
    }

    func stop() {

        stopCallCount += 1

        isPlaying = false

        currentTime = 0
    }
}

// MARK: - Journal Audio Controller Tests

@MainActor
struct JournalAudioControllerTests {

    // MARK: - Initial State

    @Test
    func initialStateIsIdle() {

        let controller = JournalAudioController()

        #expect(controller.state == .idle)
        #expect(controller.canStartRecording)
        #expect(!controller.isRecording)
        #expect(!controller.isBusy)
        #expect(controller.elapsedTime == 0)
        #expect(controller.audioLevel == 0)
        #expect(controller.error == nil)
        #expect(controller.completedRecording == nil)
    }

    // MARK: - Microphone Permission

    @Test
    func deniedPermissionDoesNotStartRecording() async {

        var didStart = false

        let controller = JournalAudioController(
            permissionProvider: {
                false
            },
            recordingStarter: { _ in
                didStart = true
            }
        )

        await controller.startRecording(
            sessionID: UUID(),
            storage: JournalFileStorage()
        )

        #expect(controller.state == .idle)
        #expect(!didStart)

        #expect(
            controller.error == .microphonePermissionDenied
        )

        #expect(controller.completedRecording == nil)
        #expect(controller.canStartRecording)

        await controller.shutdown()
    }

    @Test
    func cancelDuringPermissionIgnoresLateResult() async {

        let permissionRequested = AudioTestGate()
        let permissionResult = AudioTestGate()

        var didStart = false

        let controller = JournalAudioController(
            permissionProvider: {

                permissionRequested.open()

                await permissionResult.wait()

                return true
            },
            recordingStarter: { _ in
                didStart = true
            }
        )

        let startTask = Task { @MainActor in

            await controller.startRecording(
                sessionID: UUID(),
                storage: JournalFileStorage()
            )
        }

        await permissionRequested.wait()

        #expect(controller.state == .requestingPermission)

        await controller.cancelRecording()

        #expect(controller.state == .idle)
        #expect(!controller.canStartRecording)

        permissionResult.open()

        await startTask.value

        #expect(controller.state == .idle)
        #expect(controller.canStartRecording)
        #expect(!didStart)
        #expect(controller.error == nil)
        #expect(controller.completedRecording == nil)

        await controller.shutdown()
    }

    @Test
    func duplicateStartIsRejected() async {

        let permissionRequested = AudioTestGate()
        let permissionResult = AudioTestGate()

        var permissionRequests = 0

        let controller = JournalAudioController(
            permissionProvider: {

                permissionRequests += 1

                if permissionRequests == 1 {

                    permissionRequested.open()

                    await permissionResult.wait()
                }

                return false
            }
        )

        let storage = JournalFileStorage()
        let sessionID = UUID()

        let firstStart = Task { @MainActor in

            await controller.startRecording(
                sessionID: sessionID,
                storage: storage
            )
        }

        await permissionRequested.wait()

        await controller.startRecording(
            sessionID: sessionID,
            storage: storage
        )

        #expect(permissionRequests == 1)
        #expect(controller.state == .requestingPermission)
        #expect(controller.error == .recordingAlreadyActive)

        await controller.cancelRecording()

        permissionResult.open()

        await firstStart.value

        #expect(controller.state == .idle)

        await controller.shutdown()
    }

    // MARK: - Preparation Cancellation

    @Test
    func cancelDuringPreparationWaitsForCleanup() async throws {

        let helpers = JournalFileStorageTests()
        let fixture = try helpers.makeFixture()

        defer {
            helpers.removeFixture(fixture)
        }

        let storage = fixture.storage
        let sessionID = try await storage.createSession()

        let preparationStarted = AudioTestGate()
        let releasePreparation = AudioTestGate()

        var recordingURL: URL?

        let controller = JournalAudioController(
            permissionProvider: {
                true
            },
            recordingStarter: { url in

                recordingURL = url

                try Data([1, 2, 3]).write(to: url)

                preparationStarted.open()

                await releasePreparation.wait()
            }
        )

        let startTask = Task { @MainActor in

            await controller.startRecording(
                sessionID: sessionID,
                storage: storage
            )

            preparationStarted.open()
        }

        await preparationStarted.wait()

        #expect(controller.state == .preparing)

        var cancellationReturned = false

        let cancelTask = Task.immediate { @MainActor in

            await controller.cancelRecording()

            cancellationReturned = true
        }

        #expect(!cancellationReturned)

        releasePreparation.open()

        await cancelTask.value

        #expect(cancellationReturned)
        #expect(controller.state == .idle)
        #expect(controller.completedRecording == nil)
        #expect(controller.error == nil)

        await startTask.value

        let url = try #require(recordingURL)

        #expect(
            !FileManager.default.fileExists(
                atPath: url.path
            )
        )

        // Verify that the reservation was released.
        let next = try await storage.beginAudioRecording(
            sessionID: sessionID
        )

        try await storage.cancelAudioRecording(
            sessionID: sessionID,
            recordingID: next.recordingID
        )

        await controller.shutdown()
        await storage.closeSession(id: sessionID)
    }

    @Test
    func repeatedCancellationWaitsForCleanup() async throws {

        let helpers = JournalFileStorageTests()
        let fixture = try helpers.makeFixture()

        defer {
            helpers.removeFixture(fixture)
        }

        let storage = fixture.storage
        let sessionID = try await storage.createSession()

        var recordingURL: URL?

        let controller = JournalAudioController(
            permissionProvider: {
                true
            },
            recordingStarter: { url in

                recordingURL = url

                try Data([1, 2, 3]).write(to: url)
            }
        )

        await controller.startRecording(
            sessionID: sessionID,
            storage: storage
        )

        #expect(controller.state == .recording)

        let url = try #require(recordingURL)

        var firstReturned = false
        var secondReturned = false

        let first = Task.immediate { @MainActor in

            await controller.cancelRecording()

            firstReturned = true

            #expect(controller.state == .idle)
        }

        #expect(controller.state == .finalizing)
        #expect(!firstReturned)

        let second = Task.immediate { @MainActor in

            await controller.cancelRecording()

            secondReturned = true

            #expect(controller.state == .idle)
        }

        #expect(!secondReturned)

        await first.value
        await second.value

        #expect(firstReturned)
        #expect(secondReturned)
        #expect(controller.state == .idle)
        #expect(controller.error == nil)

        #expect(
            !FileManager.default.fileExists(
                atPath: url.path
            )
        )

        await controller.shutdown()
        await storage.closeSession(id: sessionID)
    }

    // MARK: - Recording Ownership

    @Test
    func completedRecordingCanOnlyBeTakenOnce() async throws {

        let helpers = JournalFileStorageTests()
        let fixture = try helpers.makeFixture()

        defer {
            helpers.removeFixture(fixture)
        }

        let storage = fixture.storage
        let sessionID = try await storage.createSession()

        let controller = JournalAudioController(
            permissionProvider: {
                true
            },
            recordingStarter: { url in

                try helpers.writeAudio(
                    to: url,
                    duration: 2
                )
            }
        )

        await controller.startRecording(
            sessionID: sessionID,
            storage: storage
        )

        #expect(controller.state == .recording)

        await controller.stopRecording()

        #expect(controller.state == .idle)
        #expect(controller.error == nil)
        #expect(!controller.canStartRecording)

        let pending = try #require(
            controller.completedRecording
        )

        let first = try #require(
            controller.takeCompletedRecording()
        )

        #expect(first.id == pending.id)
        #expect(first.formSessionID == sessionID)
        #expect(first.fileSize > 0)

        let second = controller.takeCompletedRecording()

        #expect(second == nil)
        #expect(controller.completedRecording == nil)
        #expect(controller.canStartRecording)

        await controller.shutdown()

        // Ownership has already moved to the caller.
        #expect(
            FileManager.default.fileExists(
                atPath: first.temporaryURL.path
            )
        )

        await storage.closeSession(id: sessionID)
    }

    // MARK: - Shutdown

    @Test
    func shutdownPreventsNewRecording() async {

        var permissionRequests = 0

        let controller = JournalAudioController(
            permissionProvider: {

                permissionRequests += 1

                return false
            }
        )

        await controller.shutdown()
        await controller.shutdown()

        #expect(controller.state == .idle)
        #expect(!controller.canStartRecording)

        await controller.startRecording(
            sessionID: UUID(),
            storage: JournalFileStorage()
        )

        #expect(permissionRequests == 0)
        #expect(controller.state == .idle)
        #expect(!controller.isRecording)
        #expect(controller.completedRecording == nil)
        #expect(!controller.canStartRecording)
    }
}

// MARK: - Playback Tests

extension JournalAudioControllerTests {

    // MARK: - Playback Fixtures

    private func makeAudioDraft(
        id: UUID = UUID()
    ) -> JournalFileDraft {

        .existing(
            id: id,
            displayName: "Voice Recording.m4a",
            storedFileName: "\(UUID().uuidString).m4a",
            contentTypeIdentifier: "public.mpeg-4-audio",
            fileSize: 1024
        )
    }

    private func makePlaybackController(
        player: MockAudioPlayer
    ) -> JournalAudioController {

        JournalAudioController(
            playerFactory: { _ in
                player
            },
            playbackDataProvider: { _, _ in
                Data([1, 2, 3])
            },
            playbackSessionActivator: {},
            audioSessionDeactivator: {}
        )
    }

    // MARK: - Initial Playback State

    @Test
    func initialPlaybackStateIsEmpty() {

        let controller = JournalAudioController()

        #expect(controller.state == .idle)
        #expect(controller.playbackFileID == nil)
        #expect(controller.playbackPosition == 0)
        #expect(controller.playbackDuration == 0)
        #expect(controller.playbackProgress == 0)

        #expect(!controller.isPlaying)
        #expect(!controller.isPaused)
        #expect(!controller.isPlaybackActive)
    }

    // MARK: - Playback Controls

    @Test
    func playbackCanPauseAndResume() async {

        let player = MockAudioPlayer()

        let controller = makePlaybackController(
            player: player
        )

        let file = makeAudioDraft()

        await controller.play(
            file,
            storage: JournalFileStorage()
        )

        #expect(controller.state == .playing)
        #expect(controller.isPlaying)
        #expect(controller.isPlaybackActive)
        #expect(controller.playbackFileID == file.id)
        #expect(controller.playbackDuration == 120)
        #expect(player.prepareCallCount == 1)
        #expect(player.playCallCount == 1)

        player.currentTime = 30

        controller.pausePlayback()

        #expect(controller.state == .paused)
        #expect(controller.isPaused)
        #expect(!controller.isPlaying)
        #expect(controller.playbackPosition == 30)
        #expect(controller.playbackProgress == 0.25)
        #expect(player.pauseCallCount == 1)

        controller.resumePlayback()

        #expect(controller.state == .playing)
        #expect(controller.playbackPosition == 30)
        #expect(player.playCallCount == 2)
        #expect(player.prepareCallCount == 1)
        #expect(controller.error == nil)

        await controller.shutdown()
    }

    @Test
    func stopPlaybackResetsProgress() async {

        let player = MockAudioPlayer()

        let controller = makePlaybackController(
            player: player
        )

        await controller.play(
            makeAudioDraft(),
            storage: JournalFileStorage()
        )

        controller.seek(to: 45)

        #expect(controller.playbackPosition == 45)

        controller.stopPlayback()

        #expect(controller.state == .idle)
        #expect(controller.playbackFileID == nil)
        #expect(controller.playbackPosition == 0)
        #expect(controller.playbackDuration == 0)
        #expect(controller.playbackProgress == 0)
        #expect(!controller.isPlaybackActive)
        #expect(!player.isPlaying)
        #expect(player.stopCallCount == 1)

        controller.stopPlayback()

        #expect(player.stopCallCount == 1)

        await controller.shutdown()
    }

    // MARK: - Playback Seeking

    @Test
    func seekClampsToValidRange() async {

        let player = MockAudioPlayer()

        let controller = makePlaybackController(
            player: player
        )

        await controller.play(
            makeAudioDraft(),
            storage: JournalFileStorage()
        )

        controller.seek(to: 60)

        #expect(controller.playbackPosition == 60)
        #expect(controller.playbackProgress == 0.5)
        #expect(player.currentTime == 60)

        controller.seek(to: -10)

        #expect(controller.playbackPosition == 0)
        #expect(player.currentTime == 0)

        controller.pausePlayback()

        controller.seek(to: 90)

        #expect(controller.state == .paused)
        #expect(controller.playbackPosition == 90)
        #expect(controller.playbackProgress == 0.75)
        #expect(player.currentTime == 90)

        controller.seek(to: 500)

        #expect(controller.state == .idle)
        #expect(controller.playbackPosition == 0)
        #expect(controller.playbackDuration == 0)

        await controller.shutdown()
    }

    @Test
    func invalidSeekValuesAreIgnored() async {

        let player = MockAudioPlayer()

        let controller = makePlaybackController(
            player: player
        )

        await controller.play(
            makeAudioDraft(),
            storage: JournalFileStorage()
        )

        controller.seek(to: 30)

        controller.seek(to: .nan)
        controller.seek(to: .infinity)
        controller.seek(to: -.infinity)

        #expect(controller.state == .playing)
        #expect(controller.playbackPosition == 30)
        #expect(player.currentTime == 30)
        #expect(controller.error == nil)

        await controller.shutdown()
    }

    // MARK: - Recording and Playback Exclusion

    @Test
    func playbackPreventsRecording() async {

        let player = MockAudioPlayer()

        var permissionRequests = 0

        let controller = JournalAudioController(
            permissionProvider: {

                permissionRequests += 1

                return true
            },
            playerFactory: { _ in
                player
            },
            playbackDataProvider: { _, _ in
                Data([1, 2, 3])
            },
            playbackSessionActivator: {},
            audioSessionDeactivator: {}
        )

        let storage = JournalFileStorage()

        await controller.play(
            makeAudioDraft(),
            storage: storage
        )

        await controller.startRecording(
            sessionID: UUID(),
            storage: storage
        )

        #expect(controller.state == .playing)
        #expect(!controller.canStartRecording)
        #expect(permissionRequests == 0)
        #expect(player.isPlaying)
        #expect(controller.error == .recordingAlreadyActive)

        await controller.shutdown()
    }

    @Test
    func recordingPreventsPlayback() async throws {

        let helpers = JournalFileStorageTests()

        let fixture = try helpers.makeFixture()

        defer {
            helpers.removeFixture(fixture)
        }

        let storage = fixture.storage

        let sessionID = try await storage.createSession()

        let player = MockAudioPlayer()

        var playbackLoads = 0

        let controller = JournalAudioController(
            permissionProvider: {
                true
            },
            recordingStarter: { url in
                try Data([1, 2, 3]).write(to: url)
            },
            playerFactory: { _ in
                player
            },
            playbackDataProvider: { _, _ in

                playbackLoads += 1

                return Data([1, 2, 3])
            },
            playbackSessionActivator: {},
            audioSessionDeactivator: {}
        )

        await controller.startRecording(
            sessionID: sessionID,
            storage: storage
        )

        #expect(controller.state == .recording)

        await controller.play(
            makeAudioDraft(),
            storage: storage
        )

        #expect(controller.state == .recording)
        #expect(playbackLoads == 0)
        #expect(player.playCallCount == 0)
        #expect(controller.error == .recordingAlreadyActive)

        await controller.shutdown()

        await storage.closeSession(id: sessionID)
    }

    // MARK: - Concurrent Playback Preparation

    @Test
    func switchingPlaybackRejectsStaleResult() async {

        let firstFile = makeAudioDraft()
        let secondFile = makeAudioDraft()

        let firstLoadStarted = AudioTestGate()
        let releaseFirstLoad = AudioTestGate()

        let player = MockAudioPlayer()

        var playerCreations = 0

        let controller = JournalAudioController(
            playerFactory: { _ in

                playerCreations += 1

                return player
            },
            playbackDataProvider: { file, _ in

                if file.id == firstFile.id {

                    firstLoadStarted.open()

                    await releaseFirstLoad.wait()
                }

                return Data([1, 2, 3])
            },
            playbackSessionActivator: {},
            audioSessionDeactivator: {}
        )

        let storage = JournalFileStorage()

        let firstTask = Task { @MainActor in

            await controller.play(
                firstFile,
                storage: storage
            )
        }

        await firstLoadStarted.wait()

        #expect(controller.state == .preparingPlayback)
        #expect(controller.playbackFileID == firstFile.id)

        await controller.play(
            secondFile,
            storage: storage
        )

        #expect(controller.state == .playing)
        #expect(controller.playbackFileID == secondFile.id)

        releaseFirstLoad.open()

        await firstTask.value

        #expect(controller.state == .playing)
        #expect(controller.playbackFileID == secondFile.id)
        #expect(playerCreations == 1)
        #expect(player.playCallCount == 1)
        #expect(controller.error == nil)

        await controller.shutdown()
    }

    // MARK: - Playback Failure

    @Test
    func playbackFailureReleasesResources() async {

        let player = MockAudioPlayer()

        player.playResult = false

        var sessionActivations = 0
        var sessionDeactivations = 0

        let controller = JournalAudioController(
            playerFactory: { _ in
                player
            },
            playbackDataProvider: { _, _ in
                Data([1, 2, 3])
            },
            playbackSessionActivator: {
                sessionActivations += 1
            },
            audioSessionDeactivator: {
                sessionDeactivations += 1
            }
        )

        await controller.play(
            makeAudioDraft(),
            storage: JournalFileStorage()
        )

        #expect(controller.state == .idle)
        #expect(controller.error == .playbackFailed)
        #expect(controller.playbackFileID == nil)
        #expect(controller.playbackDuration == 0)
        #expect(!controller.isPlaybackActive)
        #expect(sessionActivations == 1)
        #expect(sessionDeactivations == 1)
        #expect(player.stopCallCount == 1)

        await controller.shutdown()
    }

    // MARK: - Recording Ownership

    @Test
    func playbackDoesNotConsumeCompletedRecording() async throws {

        let helpers = JournalFileStorageTests()

        let fixture = try helpers.makeFixture()

        defer {
            helpers.removeFixture(fixture)
        }

        let storage = fixture.storage

        let sessionID = try await storage.createSession()

        let player = MockAudioPlayer()

        let controller = JournalAudioController(
            permissionProvider: {
                true
            },
            recordingStarter: { url in

                try helpers.writeAudio(
                    to: url,
                    duration: 2
                )
            },
            playerFactory: { _ in
                player
            },
            playbackSessionActivator: {},
            audioSessionDeactivator: {}
        )

        await controller.startRecording(
            sessionID: sessionID,
            storage: storage
        )

        await controller.stopRecording()

        let recording = try #require(
            controller.completedRecording
        )

        await controller.play(
            .imported(recording),
            storage: storage
        )

        #expect(controller.state == .playing)

        await controller.cancelRecording()

        #expect(controller.state == .playing)

        controller.stopPlayback()

        #expect(controller.state == .idle)
        #expect(controller.completedRecording?.id == recording.id)

        let transferred = try #require(
            controller.takeCompletedRecording()
        )

        #expect(transferred.id == recording.id)

        await controller.shutdown()

        #expect(
            FileManager.default.fileExists(
                atPath: transferred.temporaryURL.path
            )
        )

        await storage.closeSession(id: sessionID)
    }

    // MARK: - Playback Shutdown

    @Test
    func shutdownStopsPlayback() async {

        let player = MockAudioPlayer()

        let controller = makePlaybackController(
            player: player
        )

        let storage = JournalFileStorage()

        await controller.play(
            makeAudioDraft(),
            storage: storage
        )

        await controller.shutdown()

        #expect(controller.state == .idle)
        #expect(!controller.isPlaybackActive)
        #expect(!player.isPlaying)
        #expect(!controller.canStartRecording)
        #expect(controller.playbackFileID == nil)
        #expect(controller.playbackPosition == 0)
        #expect(controller.playbackDuration == 0)
        #expect(player.stopCallCount == 1)

        await controller.play(
            makeAudioDraft(),
            storage: storage
        )

        #expect(controller.state == .idle)
        #expect(player.playCallCount == 1)
    }

    @Test
    func shutdownWaitsForCancelledPlaybackPreparation() async {

        let loadStarted = AudioTestGate()
        let releaseLoad = AudioTestGate()

        let player = MockAudioPlayer()

        var shutdownReturned = false
        var playbackLoadFinished = false

        let controller = JournalAudioController(
            playerFactory: { _ in
                player
            },
            playbackDataProvider: { _, _ in

                loadStarted.open()

                await releaseLoad.wait()

                playbackLoadFinished = true

                return Data([1, 2, 3])
            },
            playbackSessionActivator: {},
            audioSessionDeactivator: {}
        )

        let playTask = Task { @MainActor in

            await controller.play(
                makeAudioDraft(),
                storage: JournalFileStorage()
            )
        }

        await loadStarted.wait()

        #expect(controller.state == .preparingPlayback)

        controller.stopPlayback()

        #expect(controller.state == .idle)

        let shutdownTask = Task.immediate { @MainActor in

            await controller.shutdown()

            // Shutdown must wait for the pending playback load.
            #expect(playbackLoadFinished)

            shutdownReturned = true
        }

        #expect(!shutdownReturned)

        releaseLoad.open()

        await shutdownTask.value

        await playTask.value

        #expect(shutdownReturned)
        #expect(controller.state == .idle)
        #expect(player.playCallCount == 0)
        #expect(!controller.isPlaybackActive)
        #expect(!controller.canStartRecording)
    }
}

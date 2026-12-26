//
//  JournalFileStorageTests.swift
//  Kairo
//
//  Created by Andrii Kovner on 22.12.26.
//

import Foundation
import AVFoundation
import AudioToolbox
import UniformTypeIdentifiers
import Testing
@testable import Kairo

@MainActor
struct JournalFileStorageTests {

    // MARK: - Recovery

    @Test
    func recoveryPreservesReferencedDocumentsAndRemovesOrphans() async throws {

        let fixture = try makeFixture()

        defer {
            removeFixture(fixture)
        }

        // Prepare isolated storage directories.
        try await fixture.storage.prepareDirectories()

        // Create referenced and orphaned documents.
        let referencedName = UUID().uuidString + ".txt"
        let orphanedName = UUID().uuidString + ".txt"

        let referencedURL = fixture.documentsDirectory
            .appendingPathComponent(referencedName)

        let orphanedURL = fixture.documentsDirectory
            .appendingPathComponent(orphanedName)

        let referencedData = Data("Referenced document".utf8)
        let orphanedData = Data("Orphaned document".utf8)

        try referencedData.write(to: referencedURL)
        try orphanedData.write(to: orphanedURL)

        // Recover storage using the referenced filename.
        try await fixture.storage.recoverAtLaunch(
            referencedFileNames: [referencedName]
        )

        // Verify that referenced data remains unchanged.
        #expect(
            FileManager.default.fileExists(
                atPath: referencedURL.path
            )
        )

        #expect(
            try Data(contentsOf: referencedURL) == referencedData
        )

        // Verify that the orphaned document was removed.
        #expect(
            !FileManager.default.fileExists(
                atPath: orphanedURL.path
            )
        )
    }

    @Test
    func recoveryPreservesUnrelatedFiles() async throws {

        let fixture = try makeFixture()

        defer {
            removeFixture(fixture)
        }

        try await fixture.storage.prepareDirectories()

        // Create files outside Kairo's managed naming format.
        let unrelatedURL = fixture.documentsDirectory
            .appendingPathComponent("notes.txt")

        let unsupportedURL = fixture.documentsDirectory
            .appendingPathComponent(
                UUID().uuidString + ".bin"
            )

        let unrelatedData = Data("Unrelated document".utf8)
        let unsupportedData = Data([1, 2, 3])

        try unrelatedData.write(to: unrelatedURL)
        try unsupportedData.write(to: unsupportedURL)

        // Recover storage without referenced documents.
        try await fixture.storage.recoverAtLaunch(
            referencedFileNames: []
        )

        // Unmanaged files must remain untouched.
        #expect(
            try Data(contentsOf: unrelatedURL) == unrelatedData
        )

        #expect(
            try Data(contentsOf: unsupportedURL) == unsupportedData
        )
    }

    @Test
    func recoveryRejectsInvalidReferencesBeforeDeletingFiles() async throws {

        let fixture = try makeFixture()

        defer {
            removeFixture(fixture)
        }

        try await fixture.storage.prepareDirectories()

        // Create a valid document that would normally be removed.
        let storedFileName = UUID().uuidString + ".txt"

        let documentURL = fixture.documentsDirectory
            .appendingPathComponent(storedFileName)

        let originalData = Data("Protected document".utf8)

        try originalData.write(to: documentURL)

        // Invalid metadata must prevent destructive recovery.
        await #expect(
            throws: JournalFileStorageError.invalidStoredFileName
        ) {
            try await fixture.storage.recoverAtLaunch(
                referencedFileNames: ["../invalid.txt"]
            )
        }

        // Verify that recovery did not delete or modify the document.
        #expect(
            try Data(contentsOf: documentURL) == originalData
        )
    }

    // MARK: - Audio Storage

    @Test
    func recordingCanBeFinalizedAndStored() async throws {

        let fixture = try makeFixture()

        defer {
            removeFixture(fixture)
        }

        let session = try await fixture.storage.createSession()

        let recording = try await fixture.storage.beginAudioRecording(
            sessionID: session
        )

        // Generate a valid AAC recording.
        try writeAudio(
            to: recording.url,
            duration: 2
        )

        // Finalize the staged recording.
        let imported = try await fixture.storage.finishAudioRecording(
            sessionID: session,
            recordingID: recording.recordingID
        )

        #expect(imported.id == recording.recordingID)

        #expect(
            imported.contentTypeIdentifier == UTType.mpeg4Audio.identifier
        )

        #expect(imported.fileSize > 0)

        // Prepare the permanent audio attachment.
        let prepared = try await fixture.storage.preparePermanentCopy(
            from: imported
        )

        let resolved = try await fixture.storage.fileURL(
            storedFileName: prepared.storedFileName
        )

        #expect(resolved == prepared.permanentURL)

        #expect(
            resolved.deletingLastPathComponent().standardizedFileURL.path
            == fixture.audioDirectory.standardizedFileURL.path
        )

        // Verify that the permanent copy matches the original.
        let permanentData = try Data(contentsOf: resolved)
        let originalData = try Data(contentsOf: recording.url)

        #expect(permanentData == originalData)

        // Closing the session must not delete permanent audio.
        try await fixture.storage.removeSession(id: session)

        #expect(
            !FileManager.default.fileExists(atPath: recording.url.path)
        )

        #expect(
            FileManager.default.fileExists(atPath: resolved.path)
        )

        // Verify permanent attachment removal.
        try await fixture.storage.removePermanentFile(
            storedFileName: prepared.storedFileName
        )

        #expect(
            !FileManager.default.fileExists(atPath: resolved.path)
        )
    }

    @Test
    func invalidRecordingIsDiscarded() async throws {

        let fixture = try makeFixture()

        defer {
            removeFixture(fixture)
        }

        let session = try await fixture.storage.createSession()

        let recording = try await fixture.storage.beginAudioRecording(
            sessionID: session
        )

        // Write invalid audio content.
        try Data("Not audio".utf8).write(to: recording.url)

        await #expect(
            throws: JournalFileStorageError.invalidAudio
        ) {
            _ = try await fixture.storage.finishAudioRecording(
                sessionID: session,
                recordingID: recording.recordingID
            )
        }

        #expect(
            !FileManager.default.fileExists(atPath: recording.url.path)
        )

        // A failed recording must not block future recordings.
        let next = try await fixture.storage.beginAudioRecording(
            sessionID: session
        )

        try await fixture.storage.cancelAudioRecording(
            sessionID: session,
            recordingID: next.recordingID
        )
    }

    @Test(arguments: [0.25, 301.0])
    func recordingOutsideDurationLimitsIsRejected(
        duration: Double
    ) async throws {

        let fixture = try makeFixture()

        defer {
            removeFixture(fixture)
        }

        let session = try await fixture.storage.createSession()

        let recording = try await fixture.storage.beginAudioRecording(
            sessionID: session
        )

        try writeAudio(
            to: recording.url,
            duration: duration
        )

        await #expect(
            throws: JournalFileStorageError.invalidAudioDuration
        ) {
            _ = try await fixture.storage.finishAudioRecording(
                sessionID: session,
                recordingID: recording.recordingID
            )
        }

        #expect(
            !FileManager.default.fileExists(atPath: recording.url.path)
        )
    }

    @Test
    func oversizedRecordingIsRejected() async throws {

        let fixture = try makeFixture()

        defer {
            removeFixture(fixture)
        }

        let session = try await fixture.storage.createSession()

        let recording = try await fixture.storage.beginAudioRecording(
            sessionID: session
        )

        // Exceed the maximum allowed size by one byte.
        let data = Data(
            count: Int(JournalAttachmentLimits.maxAudioBytes) + 1
        )

        try data.write(to: recording.url)

        await #expect(
            throws: JournalFileStorageError.audioFileTooLarge
        ) {
            _ = try await fixture.storage.finishAudioRecording(
                sessionID: session,
                recordingID: recording.recordingID
            )
        }

        #expect(
            !FileManager.default.fileExists(atPath: recording.url.path)
        )
    }

    @Test
    func activeRecordingProtectsClosingSession() async throws {

        let fixture = try makeFixture()

        defer {
            removeFixture(fixture)
        }

        let session = try await fixture.storage.createSession()

        let recording = try await fixture.storage.beginAudioRecording(
            sessionID: session
        )

        try Data([1]).write(to: recording.url)

        // Prevent simultaneous recordings in the same session.
        await #expect(
            throws: JournalFileStorageError.recordingAlreadyActive
        ) {
            _ = try await fixture.storage.beginAudioRecording(
                sessionID: session
            )
        }

        // Closing an active session must not delete the recording.
        try await fixture.storage.removeSession(id: session)

        #expect(
            FileManager.default.fileExists(atPath: recording.url.path)
        )

        // Cancelling the recording releases the session.
        try await fixture.storage.cancelAudioRecording(
            sessionID: session,
            recordingID: recording.recordingID
        )

        #expect(
            !FileManager.default.fileExists(
                atPath: recording.url.deletingLastPathComponent().path
            )
        )
    }

    @Test
    func finishingClosedSessionDiscardsRecording() async throws {

        let fixture = try makeFixture()

        defer {
            removeFixture(fixture)
        }

        let session = try await fixture.storage.createSession()

        let recording = try await fixture.storage.beginAudioRecording(
            sessionID: session
        )

        try writeAudio(
            to: recording.url,
            duration: 2
        )

        try await fixture.storage.removeSession(id: session)

        await #expect(
            throws: JournalFileStorageError.sessionUnavailable
        ) {
            _ = try await fixture.storage.finishAudioRecording(
                sessionID: session,
                recordingID: recording.recordingID
            )
        }

        #expect(
            !FileManager.default.fileExists(
                atPath: recording.url.deletingLastPathComponent().path
            )
        )
    }

    // MARK: - Completed Recording Cleanup

    @Test
    func discardCompletedRecordingRemovesOnlyAudio() async throws {

        let fixture = try makeFixture()

        defer {
            removeFixture(fixture)
        }

        let storage = fixture.storage
        let sessionID = try await storage.createSession()

        let documentURL = fixture.rootDirectory
            .appendingPathComponent("Keep.txt")

        let documentData = Data("Keep this document.".utf8)

        try documentData.write(to: documentURL)

        let document = try await storage.importFile(
            from: .appOwned(documentURL),
            sessionID: sessionID
        )

        let recording = try await storage.beginAudioRecording(
            sessionID: sessionID
        )

        try writeAudio(
            to: recording.url,
            duration: 2
        )

        let audio = try await storage.finishAudioRecording(
            sessionID: sessionID,
            recordingID: recording.recordingID
        )

        #expect(
            FileManager.default.fileExists(
                atPath: audio.temporaryURL.path
            )
        )

        try await storage.discardCompletedRecording(audio)

        #expect(
            !FileManager.default.fileExists(
                atPath: audio.temporaryURL.path
            )
        )

        let preservedDocument = try Data(
            contentsOf: document.temporaryURL
        )

        #expect(preservedDocument == documentData)

        // Repeated cleanup must remain safe.
        try await storage.discardCompletedRecording(audio)

        await storage.closeSession(id: sessionID)
    }

    @Test
    func discardRecordingDuringDocumentImportIsSafe() async throws {

        let fixture = try makeFixture()

        defer {
            removeFixture(fixture)
        }

        let storage = fixture.storage
        let sessionID = try await storage.createSession()

        let recording = try await storage.beginAudioRecording(
            sessionID: sessionID
        )

        try writeAudio(
            to: recording.url,
            duration: 2
        )

        let audio = try await storage.finishAudioRecording(
            sessionID: sessionID,
            recordingID: recording.recordingID
        )

        let documentURL = fixture.rootDirectory
            .appendingPathComponent("Concurrent.txt")

        let expectedData = Data("Concurrent import.".utf8)

        try expectedData.write(to: documentURL)

        let importRegistered = AudioTestGate()
        let continueImport = AudioTestGate()

        let importTask = Task { @MainActor in

            do {

                return try await storage.importFile(
                    from: .appOwned(documentURL),
                    sessionID: sessionID,
                    afterRegistration: {

                        await importRegistered.open()
                        await continueImport.wait()
                    }
                )

            } catch {

                importRegistered.open()
                throw error
            }
        }

        // The document import is registered but suspended.
        await importRegistered.wait()

        do {

            try await storage.discardCompletedRecording(audio)

        } catch {

            continueImport.open()

            _ = await importTask.result

            throw error
        }

        #expect(
            !FileManager.default.fileExists(
                atPath: audio.temporaryURL.path
            )
        )

        continueImport.open()

        let document = try await importTask.value

        let actualData = try Data(
            contentsOf: document.temporaryURL
        )

        #expect(actualData == expectedData)
        #expect(document.formSessionID == sessionID)

        await storage.closeSession(id: sessionID)
    }

    // MARK: - Audio Playback Storage

    @Test
    func stagedAudioCanBeLoadedForPlayback() async throws {

        let fixture = try makeFixture()

        defer {
            removeFixture(fixture)
        }

        let storage = fixture.storage
        let sessionID = try await storage.createSession()

        let recording = try await storage.beginAudioRecording(
            sessionID: sessionID
        )

        try writeAudio(
            to: recording.url,
            duration: 2
        )

        let imported = try await storage.finishAudioRecording(
            sessionID: sessionID,
            recordingID: recording.recordingID
        )

        let expectedData = try Data(
            contentsOf: imported.temporaryURL
        )

        let playbackData = try await storage.playbackData(
            for: .imported(imported)
        )

        // Playback must preserve the original audio bytes.
        #expect(!playbackData.isEmpty)
        #expect(playbackData == expectedData)
        #expect(Int64(playbackData.count) == imported.fileSize)

        // Loading audio must not consume the staged recording.
        #expect(
            FileManager.default.fileExists(
                atPath: imported.temporaryURL.path
            )
        )

        await storage.closeSession(id: sessionID)
    }

    @Test
    func permanentAudioCanBeLoadedForPlayback() async throws {

        let fixture = try makeFixture()

        defer {
            removeFixture(fixture)
        }

        let storage = fixture.storage
        let sessionID = try await storage.createSession()

        let recording = try await storage.beginAudioRecording(
            sessionID: sessionID
        )

        try writeAudio(
            to: recording.url,
            duration: 2
        )

        let imported = try await storage.finishAudioRecording(
            sessionID: sessionID,
            recordingID: recording.recordingID
        )

        let expectedData = try Data(
            contentsOf: imported.temporaryURL
        )

        let prepared = try await storage.preparePermanentCopy(
            from: imported
        )

        // Permanent playback must not depend on the staging session.
        await storage.closeSession(id: sessionID)

        let draft = JournalFileDraft.existing(
            id: imported.id,
            displayName: imported.displayName,
            storedFileName: prepared.storedFileName,
            contentTypeIdentifier: imported.contentTypeIdentifier,
            fileSize: imported.fileSize
        )

        let playbackData = try await storage.playbackData(
            for: draft
        )

        #expect(!playbackData.isEmpty)
        #expect(playbackData == expectedData)

        #expect(
            !FileManager.default.fileExists(
                atPath: imported.temporaryURL.path
            )
        )

        #expect(
            FileManager.default.fileExists(
                atPath: prepared.permanentURL.path
            )
        )
    }

    @Test
    func playbackRejectsNonAudioAttachments() async throws {

        let fixture = try makeFixture()

        defer {
            removeFixture(fixture)
        }

        let storage = fixture.storage
        let sessionID = try await storage.createSession()

        let documentURL = fixture.rootDirectory
            .appendingPathComponent("Document.txt")

        let expectedData = Data("Journal document".utf8)

        try expectedData.write(to: documentURL)

        let imported = try await storage.importFile(
            from: .appOwned(documentURL),
            sessionID: sessionID
        )

        // Imported documents cannot be played as audio.
        await #expect(
            throws: JournalFileStorageError.unsupportedType
        ) {
            _ = try await storage.playbackData(
                for: .imported(imported)
            )
        }

        let prepared = try await storage.preparePermanentCopy(
            from: imported
        )

        let draft = JournalFileDraft.existing(
            id: imported.id,
            displayName: imported.displayName,
            storedFileName: prepared.storedFileName,
            contentTypeIdentifier: imported.contentTypeIdentifier,
            fileSize: imported.fileSize
        )

        // Permanent documents must also be rejected.
        await #expect(
            throws: JournalFileStorageError.unsupportedType
        ) {
            _ = try await storage.playbackData(
                for: draft
            )
        }

        // Rejected playback must not modify either file.
        #expect(
            try Data(contentsOf: imported.temporaryURL)
            == expectedData
        )

        #expect(
            try Data(contentsOf: prepared.permanentURL)
            == expectedData
        )

        await storage.closeSession(id: sessionID)
    }

    @Test
    func playbackRejectsMismatchedStagingURL() async throws {

        let fixture = try makeFixture()

        defer {
            removeFixture(fixture)
        }

        let storage = fixture.storage
        let sessionID = try await storage.createSession()

        let recording = try await storage.beginAudioRecording(
            sessionID: sessionID
        )

        try writeAudio(
            to: recording.url,
            duration: 2
        )

        let imported = try await storage.finishAudioRecording(
            sessionID: sessionID,
            recordingID: recording.recordingID
        )

        let externalURL = fixture.rootDirectory
            .appendingPathComponent(UUID().uuidString + ".m4a")

        try FileManager.default.copyItem(
            at: imported.temporaryURL,
            to: externalURL
        )

        let forged = ImportedJournalFile(
            id: imported.id,
            displayName: imported.displayName,
            temporaryURL: externalURL,
            contentTypeIdentifier: imported.contentTypeIdentifier,
            fileSize: imported.fileSize,
            formSessionID: sessionID
        )

        // Valid audio outside the expected staging path must be rejected.
        await #expect(
            throws: JournalFileStorageError.fileUnavailable
        ) {
            _ = try await storage.playbackData(
                for: .imported(forged)
            )
        }

        #expect(
            FileManager.default.fileExists(
                atPath: externalURL.path
            )
        )

        #expect(
            FileManager.default.fileExists(
                atPath: imported.temporaryURL.path
            )
        )

        await storage.closeSession(id: sessionID)
    }

    @Test
    func playbackRejectsClosedSession() async throws {

        let fixture = try makeFixture()

        defer {
            removeFixture(fixture)
        }

        let storage = fixture.storage
        let sessionID = try await storage.createSession()

        let recording = try await storage.beginAudioRecording(
            sessionID: sessionID
        )

        try writeAudio(
            to: recording.url,
            duration: 2
        )

        let imported = try await storage.finishAudioRecording(
            sessionID: sessionID,
            recordingID: recording.recordingID
        )

        await storage.closeSession(id: sessionID)

        // Closed sessions must not provide staged audio.
        await #expect(
            throws: JournalFileStorageError.sessionUnavailable
        ) {
            _ = try await storage.playbackData(
                for: .imported(imported)
            )
        }

        #expect(
            !FileManager.default.fileExists(
                atPath: imported.temporaryURL.path
            )
        )
    }

    @Test
    func playbackRejectsInvalidAudioData() async throws {

        let fixture = try makeFixture()

        defer {
            removeFixture(fixture)
        }

        let storage = fixture.storage

        try await storage.prepareDirectories()

        let storedFileName = UUID().uuidString + ".m4a"

        let audioURL = fixture.audioDirectory
            .appendingPathComponent(storedFileName)

        let invalidData = Data("Invalid audio content".utf8)

        try invalidData.write(to: audioURL)

        let draft = JournalFileDraft.existing(
            id: UUID(),
            displayName: "Invalid Recording.m4a",
            storedFileName: storedFileName,
            contentTypeIdentifier: UTType.mpeg4Audio.identifier,
            fileSize: Int64(invalidData.count)
        )

        // A valid extension and metadata do not guarantee valid audio.
        await #expect(
            throws: JournalFileStorageError.invalidAudio
        ) {
            _ = try await storage.playbackData(
                for: draft
            )
        }

        // Failed playback must not delete permanent attachments.
        #expect(
            try Data(contentsOf: audioURL) == invalidData
        )
    }

    // MARK: - Audio Recovery

    @Test
    func recoverySeparatesAudioAndDocumentDirectories() async throws {

        let fixture = try makeFixture()

        defer {
            removeFixture(fixture)
        }

        try await fixture.storage.prepareDirectories()

        let referenced = fixture.audioDirectory
            .appendingPathComponent(UUID().uuidString + ".m4a")

        let orphan = fixture.audioDirectory
            .appendingPathComponent(UUID().uuidString + ".m4a")

        let unknown = fixture.audioDirectory
            .appendingPathComponent(UUID().uuidString + ".bin")

        let misplaced = fixture.documentsDirectory
            .appendingPathComponent(UUID().uuidString + ".m4a")

        let document = fixture.documentsDirectory
            .appendingPathComponent(UUID().uuidString + ".txt")

        let data = Data([1, 2, 3])

        // Create isolated recovery fixtures.
        for url in [
            referenced,
            orphan,
            unknown,
            misplaced,
            document
        ] {
            try data.write(to: url)
        }

        try await fixture.storage.recoverAtLaunch(
            referencedFileNames: [
                referenced.lastPathComponent,
                unknown.lastPathComponent
            ]
        )

        // Referenced, unknown and misplaced files must remain untouched.
        for url in [referenced, unknown, misplaced] {
            #expect(
                try Data(contentsOf: url) == data
            )
        }

        // Managed orphaned files must be removed.
        for url in [orphan, document] {
            #expect(
                !FileManager.default.fileExists(atPath: url.path)
            )
        }
    }

    @Test
    func invalidReferenceProtectsAudioFromRecovery() async throws {

        let fixture = try makeFixture()

        defer {
            removeFixture(fixture)
        }

        try await fixture.storage.prepareDirectories()

        let url = fixture.audioDirectory
            .appendingPathComponent(UUID().uuidString + ".m4a")

        let data = Data([1, 2, 3])

        try data.write(to: url)

        // Invalid metadata must prevent destructive recovery.
        await #expect(
            throws: JournalFileStorageError.invalidStoredFileName
        ) {
            try await fixture.storage.recoverAtLaunch(
                referencedFileNames: ["../invalid.m4a"]
            )
        }

        #expect(
            try Data(contentsOf: url) == data
        )
    }

    // MARK: - Attachment Classification

    @Test
    func attachmentKindsAreClassifiedCorrectly() {

        #expect(
            JournalAttachmentKind(
                contentTypeIdentifier: UTType.pdf.identifier
            ) == .document
        )

        #expect(
            JournalAttachmentKind(
                contentTypeIdentifier: UTType.plainText.identifier
            ) == .document
        )

        #expect(
            JournalAttachmentKind(
                contentTypeIdentifier: UTType.mpeg4Audio.identifier
            ) == .audio
        )

        #expect(
            JournalAttachmentKind(
                contentTypeIdentifier: UTType.png.identifier
            ) == .unknown
        )
    }

    // MARK: - Test Fixture

    struct Fixture {
        let rootDirectory: URL
        let documentsDirectory: URL
        let audioDirectory: URL
        let storage: JournalFileStorage
    }

    // MARK: - Helpers

    func makeFixture() throws -> Fixture {

        let rootDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "KairoStorageTests-\(UUID().uuidString)",
                isDirectory: true
            )

        let storageRoot = rootDirectory
            .appendingPathComponent(
                "Storage",
                isDirectory: true
            )

        let temporaryRoot = rootDirectory
            .appendingPathComponent(
                "Temporary",
                isDirectory: true
            )

        try FileManager.default.createDirectory(
            at: rootDirectory,
            withIntermediateDirectories: true
        )

        let storage = JournalFileStorage(
            storageRoot: storageRoot,
            temporaryRoot: temporaryRoot
        )

        let documentsDirectory = storageRoot
            .appendingPathComponent(
                "JournalFiles/Documents",
                isDirectory: true
            )

        let audioDirectory = storageRoot
            .appendingPathComponent(
                "JournalFiles/Audio",
                isDirectory: true
            )

        return Fixture(
            rootDirectory: rootDirectory,
            documentsDirectory: documentsDirectory,
            audioDirectory: audioDirectory,
            storage: storage
        )
    }

    func writeAudio(
        to url: URL,
        duration: TimeInterval
    ) throws {

        let sampleRate = 44_100.0

        // Create a mono PCM processing format.
        let format = try #require(
            AVAudioFormat(
                standardFormatWithSampleRate: sampleRate,
                channels: 1
            )
        )

        // Configure AAC encoding.
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 64_000
        ]

        let file = try AVAudioFile(
            forWriting: url,
            settings: settings
        )

        // Allocate a reusable PCM buffer.
        let buffer = try #require(
            AVAudioPCMBuffer(
                pcmFormat: format,
                frameCapacity: 4096
            )
        )

        let samples = try #require(
            buffer.floatChannelData?[0]
        )

        var remaining = Int(duration * sampleRate)

        // Generate silence in small chunks.
        while remaining > 0 {

            let count = min(
                remaining,
                Int(buffer.frameCapacity)
            )

            buffer.frameLength = AVAudioFrameCount(count)

            for index in 0..<count {
                samples[index] = 0
            }

            try file.write(from: buffer)

            remaining -= count
        }
    }

    func removeFixture(_ fixture: Fixture) {

        do {
            try FileManager.default.removeItem(
                at: fixture.rootDirectory
            )
        } catch {
            Issue.record(
                "Could not remove test fixture: \(error)"
            )
        }
    }
}

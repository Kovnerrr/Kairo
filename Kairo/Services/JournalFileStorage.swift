//
//  JournalFileStorage.swift
//  Kairo
//
//  Created by Andrii Kovner on 04.11.26.
//

import Foundation
import AVFoundation
import AudioToolbox
import CoreGraphics
import UniformTypeIdentifiers
import Dispatch
import OSLog

actor JournalFileStorage {
    
    // MARK: - Properties
    
    private let fileManager: FileManager
    private let documentsDirectory: URL
    private let audioDirectory: URL
    private let stagingDirectory: URL
    enum ImportSource: Sendable {
        case filesPicker(URL)
        case appOwned(URL)
    }

    private struct SessionState: Sendable {
        var activeImports = 0
        var activeRecordingID: UUID? = nil
        var finalizingRecordingID: UUID? = nil
        var preparingFileIDs: Set<UUID> = []
        var isClosing = false
    }

    private var sessions: [UUID: SessionState] = [:]

    private let ioQueue = DispatchQueue(
        label: "Kairo.JournalFileStorage.import",
        qos: .utility
    )

    private let logger = Logger(
        subsystem: "Kairo",
        category: "JournalFileStorage"
    )
    
    // MARK: - Initialization

    init(
        fileManager: FileManager = .default,
        storageRoot: URL? = nil,
        temporaryRoot: URL? = nil
    ) {
        self.fileManager = fileManager

        // Keep UI test documents and staging isolated from normal storage.
        #if DEBUG
        let testRoot = UITestConfiguration.rootDirectory(
            fileManager: fileManager
        )
        #else
        let testRoot: URL? = nil
        #endif

        let applicationSupport = storageRoot
        ?? testRoot?.appending(
            path: "Storage",
            directoryHint: .isDirectory
        )
        ?? fileManager.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        )[0]

        let temporaryDirectory = temporaryRoot
        ?? testRoot?.appending(
            path: "Temporary",
            directoryHint: .isDirectory
        )
        ?? fileManager.temporaryDirectory

        self.documentsDirectory = applicationSupport
            .appending(
                path: "JournalFiles/Documents",
                directoryHint: .isDirectory
            )

        self.audioDirectory = applicationSupport
            .appending(
                path: "JournalFiles/Audio",
                directoryHint: .isDirectory
            )

        self.stagingDirectory = temporaryDirectory
            .appending(
                path: "KairoJournalFileStaging",
                directoryHint: .isDirectory
            )
    }

    // MARK: - Directory Management
    
    func prepareDirectories() throws {
        try fileManager.createDirectory(
            at: documentsDirectory,
            withIntermediateDirectories: true
        )

        try fileManager.createDirectory(
            at: audioDirectory,
            withIntermediateDirectories: true
        )

        try fileManager.createDirectory(
            at: stagingDirectory,
            withIntermediateDirectories: true
        )
    }

    // MARK: - Form Sessions

    func createSession() throws -> UUID {
        try prepareDirectories()

        let id = UUID()

        try fileManager.createDirectory(
            at: sessionDirectory(for: id),
            withIntermediateDirectories: false
        )

        sessions[id] = SessionState()
        return id
    }

    func removeSession(id: UUID) throws {
        guard sessions[id] != nil else {
            return
        }

        sessions[id]?.isClosing = true
        try removeClosedSessionIfIdle(id)
    }
    
    func closeSession(id: UUID) {
        do {
            try removeSession(id: id)
        } catch {
            logger.error(
                "Could not close a journal file session: \((error as NSError).code)"
            )
        }
    }

    private func sessionDirectory(for id: UUID) -> URL {
        stagingDirectory.appending(
            path: id.uuidString,
            directoryHint: .isDirectory
        )
    }

    // MARK: - Import Lifecycle

    private func beginImport(sessionID: UUID) throws {
        guard sessions[sessionID]?.isClosing == false else {
            throw JournalFileStorageError.sessionUnavailable
        }

        sessions[sessionID]?.activeImports += 1
    }

    private func finishImport(sessionID: UUID) {
        sessions[sessionID]?.activeImports -= 1

        do {
            try removeClosedSessionIfIdle(sessionID)
        } catch {
            logger.error(
                "Could not remove a closed import session: \((error as NSError).code)"
            )
        }
    }

    private func removeClosedSessionIfIdle(_ id: UUID) throws {
        guard let state = sessions[id],
              state.isClosing,
              state.activeImports == 0,
              state.activeRecordingID == nil else {
            return
        }

        try removeIfPresent(sessionDirectory(for: id), using: fileManager)
        sessions[id] = nil
    }

    // MARK: - Audio Recording Lifecycle

    func beginAudioRecording(
        sessionID: UUID
    ) throws -> (recordingID: UUID, url: URL) {

        guard let state = sessions[sessionID],
              !state.isClosing else {
            throw JournalFileStorageError.sessionUnavailable
        }

        guard state.activeRecordingID == nil,
              state.finalizingRecordingID == nil else {
            throw JournalFileStorageError.recordingAlreadyActive
        }

        let recordingID = UUID()

        let url = recordingURL(
            sessionID: sessionID,
            recordingID: recordingID
        )

        guard !fileManager.fileExists(atPath: url.path) else {
            throw CocoaError(.fileWriteFileExists)
        }

        sessions[sessionID]?.activeRecordingID = recordingID

        return (recordingID, url)
    }

    func finishAudioRecording(
        sessionID: UUID,
        recordingID: UUID
    ) async throws -> ImportedJournalFile {

        guard sessions[sessionID]?.activeRecordingID == recordingID else {
            throw JournalFileStorageError.recordingUnavailable
        }

        let url = recordingURL(
            sessionID: sessionID,
            recordingID: recordingID
        )

        // Protect the session during asynchronous audio validation.
        sessions[sessionID]?.activeImports += 1
        sessions[sessionID]?.activeRecordingID = nil
        sessions[sessionID]?.finalizingRecordingID = recordingID

        defer {
            sessions[sessionID]?.finalizingRecordingID = nil
            finishImport(sessionID: sessionID)
        }

        do {
            try Task.checkCancellation()

            guard sessions[sessionID]?.isClosing == false else {
                throw JournalFileStorageError.sessionUnavailable
            }

            // Perform audio validation on the background queue.
            let size: Int64 = try await withCheckedThrowingContinuation {
                continuation in

                ioQueue.async {
                    continuation.resume(
                        with: Result {
                            try self.validateAudioFile(at: url)
                        }
                    )
                }
            }

            // Verify cancellation and session state after validation.
            try Task.checkCancellation()

            guard sessions[sessionID]?.isClosing == false else {
                throw JournalFileStorageError.sessionUnavailable
            }

            // Return the validated recording as a staged attachment.
            return ImportedJournalFile(
                id: recordingID,
                displayName: "Voice Recording.m4a",
                temporaryURL: url,
                contentTypeIdentifier: UTType.mpeg4Audio.identifier,
                fileSize: size,
                formSessionID: sessionID
            )

        } catch {
            // Remove an invalid or cancelled recording.
            discardCopy(
                at: url,
                using: fileManager
            )

            throw error
        }
    }

    func cancelAudioRecording(
        sessionID: UUID,
        recordingID: UUID
    ) throws {

        guard sessions[sessionID]?.activeRecordingID == recordingID else {
            throw JournalFileStorageError.recordingUnavailable
        }

        let url = recordingURL(
            sessionID: sessionID,
            recordingID: recordingID
        )

        // Release the recording state even if file removal fails.
        sessions[sessionID]?.activeRecordingID = nil

        do {
            try removeIfPresent(
                url,
                using: fileManager
            )
        } catch {
            if sessions[sessionID]?.isClosing == true {
                closeSession(id: sessionID)
            }

            throw error
        }

        try removeClosedSessionIfIdle(sessionID)
    }

    /// Discard a completed recording that has not been handed to the form.
    func discardCompletedRecording(
        _ recording: ImportedJournalFile
    ) throws {
        let sessionID = recording.formSessionID

        guard let state = sessions[sessionID] else {
            return
        }

        let url = recordingURL(
            sessionID: sessionID,
            recordingID: recording.id
        )

        guard recording.contentTypeIdentifier
                == UTType.mpeg4Audio.identifier,
              recording.temporaryURL.standardizedFileURL
                == url.standardizedFileURL,
              state.activeRecordingID != recording.id,
              state.finalizingRecordingID != recording.id,
              !state.preparingFileIDs.contains(recording.id) else {
            throw JournalFileStorageError.fileUnavailable
        }

        try removeIfPresent(
            url,
            using: fileManager
        )
    }

    private func recordingURL(
        sessionID: UUID,
        recordingID: UUID
    ) -> URL {

        sessionDirectory(for: sessionID)
            .appending(
                path: recordingID.uuidString,
                directoryHint: .notDirectory
            )
            .appendingPathExtension("m4a")
    }

    // MARK: - Audio Playback

    func playbackData(
        for file: JournalFileDraft
    ) async throws -> Data {

        try Task.checkCancellation()

        switch file {

        case .existing(
            _,
            _,
            let storedFileName,
            let contentTypeIdentifier,
            _
        ):

            let kind = JournalAttachmentKind(
                contentTypeIdentifier: contentTypeIdentifier
            )

            guard kind == .audio else {
                throw JournalFileStorageError.unsupportedType
            }

            // Resolve the permanent URL using existing validation.
            let url = try validatedPermanentFileURL(
                storedFileName: storedFileName
            )

            guard url.pathExtension == "m4a" else {
                throw JournalFileStorageError.unsupportedType
            }

            return try await loadPlaybackData(
                from: url
            )

        case .imported(let recording):

            let sessionID = recording.formSessionID

            guard let state = sessions[sessionID],
                  !state.isClosing else {
                throw JournalFileStorageError.sessionUnavailable
            }

            let kind = JournalAttachmentKind(
                contentTypeIdentifier: recording.contentTypeIdentifier
            )

            guard kind == .audio else {
                throw JournalFileStorageError.unsupportedType
            }

            // Reconstruct the expected URL instead of trusting
            // a caller-provided temporary file path.
            let expectedURL = recordingURL(
                sessionID: sessionID,
                recordingID: recording.id
            )

            guard recording.temporaryURL.standardizedFileURL
                    == expectedURL.standardizedFileURL,
                  state.activeRecordingID != recording.id,
                  state.finalizingRecordingID != recording.id else {
                throw JournalFileStorageError.fileUnavailable
            }

            // Keep the staging session alive during file reading.
            try beginImport(sessionID: sessionID)

            defer {
                finishImport(sessionID: sessionID)
            }

            let data = try await loadPlaybackData(
                from: expectedURL
            )

            try Task.checkCancellation()

            guard sessions[sessionID]?.isClosing == false else {
                throw JournalFileStorageError.sessionUnavailable
            }

            return data
        }
    }

    private func loadPlaybackData(
        from url: URL
    ) async throws -> Data {

        try Task.checkCancellation()

        let data: Data = try await withCheckedThrowingContinuation {
            continuation in

            ioQueue.async {

                continuation.resume(
                    with: Result {

                        // Reuse the existing AAC and M4A validation.
                        let validatedSize = try self.validateAudioFile(
                            at: url
                        )

                        let data = try Data(
                            contentsOf: url
                        )

                        guard Int64(data.count) == validatedSize,
                              Int64(data.count)
                                <= JournalAttachmentLimits.maxAudioBytes else {
                            throw JournalFileStorageError.invalidAudio
                        }

                        return data
                    }
                )
            }
        }

        try Task.checkCancellation()

        return data
    }

    // MARK: - File Cleanup

    private nonisolated func removeIfPresent(
        _ url: URL,
        using manager: FileManager
    ) throws {
        do {
            try manager.removeItem(at: url)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            return
        }
    }

    private nonisolated func discardCopy(
        at url: URL,
        using manager: FileManager
    ) {
        do {
            try removeIfPresent(url, using: manager)
        } catch {
            logger.error(
                "Could not discard a staged file: \((error as NSError).code)"
            )
        }
    }
    
    // MARK: - File Validation
    
    private nonisolated func validateFileSize(
        at url: URL,
        maximumSize: Int64 = JournalAttachmentLimits.maxDocumentBytes
    ) throws -> Int64 {
        let values = try url.resourceValues(
            forKeys: [
                .isRegularFileKey,
                .isSymbolicLinkKey,
                .fileSizeKey
            ]
        )

        guard values.isRegularFile == true,
              values.isSymbolicLink != true else {
            throw JournalFileStorageError.fileUnavailable
        }

        guard let size = values.fileSize else {
            throw JournalFileStorageError.fileUnavailable
        }

        let fileSize = Int64(size)

        guard fileSize > 0 else {
            throw JournalFileStorageError.emptyFile
        }

        guard fileSize <= maximumSize else {
            throw JournalFileStorageError.fileTooLarge
        }

        return fileSize
    }

    private nonisolated func validateDocument(
        at url: URL,
        contentType: UTType
    ) throws {
        
        if contentType == .pdf {
            guard let document = CGPDFDocument(
                url as CFURL
            ),
                  document.isEncrypted == false,
                  document.numberOfPages > 0 else {
                throw JournalFileStorageError.invalidPDF
            }
            
        } else if contentType == .plainText {
            let data = try Data(contentsOf: url)
            
            guard String(
                data: data, encoding: .utf8
            ) != nil else {
                throw JournalFileStorageError.invalidTextEncoding
            }
            
        } else {
            throw JournalFileStorageError.unsupportedType
        }
    }

    private nonisolated func validateAudioFile(
        at url: URL
    ) throws -> Int64 {

        guard url.pathExtension.lowercased() == "m4a" else {
            throw JournalFileStorageError.invalidAudio
        }

        // Validate the file size using audio-specific limits.
        let fileSize: Int64

        do {
            fileSize = try validateFileSize(
                at: url,
                maximumSize: JournalAttachmentLimits.maxAudioBytes
            )
        } catch JournalFileStorageError.fileTooLarge {
            throw JournalFileStorageError.audioFileTooLarge
        }

        // Inspect the actual container and encoded audio format.
        var audioFileID: AudioFileID?

        let status = AudioFileOpenURL(
            url as CFURL,
            .readPermission,
            0,
            &audioFileID
        )

        guard status == noErr,
              let audioFileID else {
            throw JournalFileStorageError.invalidAudio
        }

        defer {
            AudioFileClose(audioFileID)
        }

        var fileType: AudioFileTypeID = 0

        var propertySize = UInt32(
            MemoryLayout<AudioFileTypeID>.size
        )

        guard AudioFileGetProperty(
            audioFileID,
            kAudioFilePropertyFileFormat,
            &propertySize,
            &fileType
        ) == noErr,
              fileType == kAudioFileM4AType else {
            throw JournalFileStorageError.invalidAudio
        }

        // Open the audio file for reading.
        let audioFile: AVAudioFile

        do {
            audioFile = try AVAudioFile(forReading: url)
        } catch {
            throw JournalFileStorageError.invalidAudio
        }

        // Verify the encoded audio format.
        let format = audioFile.fileFormat

        guard format.streamDescription.pointee.mFormatID
                == kAudioFormatMPEG4AAC,
              format.sampleRate.isFinite,
              format.sampleRate > 0,
              format.channelCount > 0,
              audioFile.length > 0 else {
            throw JournalFileStorageError.invalidAudio
        }

        // Calculate the recording duration in seconds.
        let duration = Double(audioFile.length) / format.sampleRate

        guard duration.isFinite,
              duration >= JournalAttachmentLimits.minAudioDuration,
              duration <= JournalAttachmentLimits.maxAudioDuration else {
            throw JournalFileStorageError.invalidAudioDuration
        }

        // Verify that at least one audio frame can be decoded.
        guard let buffer = AVAudioPCMBuffer(
            pcmFormat: audioFile.processingFormat,
            frameCapacity: 1024
        ) else {
            throw JournalFileStorageError.invalidAudio
        }

        do {
            try audioFile.read(into: buffer)
        } catch {
            throw JournalFileStorageError.invalidAudio
        }

        guard buffer.frameLength > 0 else {
            throw JournalFileStorageError.invalidAudio
        }

        return fileSize
    }

    private nonisolated func validateAttachment(
        at url: URL,
        contentType: UTType
    ) throws -> Int64 {

        if contentType == .mpeg4Audio {
            return try validateAudioFile(at: url)
        }

        let size = try validateFileSize(at: url)

        try validateDocument(
            at: url,
            contentType: contentType
        )

        return size
    }

    // MARK: - File Import
    
    func importFile(
        from source: ImportSource,
        sessionID: UUID,
        afterRegistration:
            (@Sendable () async -> Void)? = nil
    ) async throws -> ImportedJournalFile {

        try Task.checkCancellation()

        try beginImport(sessionID: sessionID)

        defer {
            finishImport(sessionID: sessionID)
        }

        if let afterRegistration {

            await afterRegistration()

            try Task.checkCancellation()

            guard sessions[sessionID]?.isClosing == false else {
                throw JournalFileStorageError.sessionUnavailable
            }
        }

        let directory = sessionDirectory(for: sessionID)
        
        let file: ImportedJournalFile = try await withCheckedThrowingContinuation {
            continuation in
            ioQueue.async {
                continuation.resume(with: Result {
                    try self.copyToStaging(
                        from: source,
                        directory: directory,
                        sessionID: sessionID
                    )
                })
            }
        }
        
        do {
            try Task.checkCancellation()
            
            guard sessions[sessionID]?.isClosing == false else {
                throw JournalFileStorageError.sessionUnavailable
            }
            return file
        } catch {
            discardCopy(at: file.temporaryURL, using: fileManager)
            throw error
        }
    }
    
    // MARK: - Permanent File Storage
    
    func preparePermanentCopies(
        from drafts: [JournalFileDraft]
    ) async throws -> [PreparedJournalFile] {
        var preparedFiles: [PreparedJournalFile] = []

        do {
            for draft in drafts {
                guard case let .imported(importedFile) = draft else {
                    continue
                }

                try Task.checkCancellation()

                let prepared = try await preparePermanentCopy(
                    from: importedFile
                )

                preparedFiles.append(prepared)
            }

            try Task.checkCancellation()
            return preparedFiles

        } catch {
            removePermanentFiles(
                storedFileNames: preparedFiles.map(\.storedFileName)
            )

            throw error
        }
    }

    func preparePermanentCopy(
        from importedFile: ImportedJournalFile
    ) async throws -> PreparedJournalFile {

        try Task.checkCancellation()

        let sessionID = importedFile.formSessionID
        let fileID = importedFile.id

        guard let state = sessions[sessionID],
              !state.preparingFileIDs.contains(fileID) else {
            throw JournalFileStorageError.fileUnavailable
        }

        try beginImport(sessionID: sessionID)

        sessions[sessionID]?.preparingFileIDs.insert(fileID)

        defer {
            sessions[sessionID]?.preparingFileIDs.remove(fileID)
            finishImport(sessionID: sessionID)
        }

        // Verify that the file belongs to this session.
        let sessionURL = sessionDirectory(
            for: importedFile.formSessionID
        )

        let sourceURL = importedFile.temporaryURL.standardizedFileURL
        let ext = sourceURL.pathExtension.lowercased()

        guard sourceURL.deletingLastPathComponent().standardizedFileURL
                == sessionURL.standardizedFileURL,
              sourceURL.deletingPathExtension().lastPathComponent
                == importedFile.id.uuidString,
              ["pdf", "txt", "m4a"].contains(ext),
              sessions[importedFile.formSessionID]?.activeRecordingID
                  != importedFile.id,
              sessions[importedFile.formSessionID]?.finalizingRecordingID
                  != importedFile.id else {
            throw JournalFileStorageError.fileUnavailable
        }

        // Prepare the permanent storage directory.
        try prepareDirectories()

        let directory = ext == "m4a"
            ? audioDirectory
            : documentsDirectory

        // Perform blocking file operations on a background queue.
        let prepared: PreparedJournalFile =
            try await withCheckedThrowingContinuation { continuation in

                ioQueue.async {
                    continuation.resume(
                        with: Result {
                            try self.copyToPermanentStorage(
                                importedFile: importedFile,
                                directory: directory
                            )
                        }
                    )
                }
            }

        // Check cancellation and session state after copying.
        do {
            try Task.checkCancellation()

            guard sessions[importedFile.formSessionID]?.isClosing == false else {
                throw JournalFileStorageError.sessionUnavailable
            }

            return prepared

        } catch {
            // Discard the permanent copy if the result is no longer needed.
            discardCopy(
                at: prepared.permanentURL,
                using: fileManager
            )

            throw error
        }
    }

    func removePermanentFile(
        storedFileName: String
    ) throws {

        let url = try validatedPermanentFileURL(
            storedFileName: storedFileName
        )

        try removeIfPresent(
            url,
            using: fileManager
        )
    }
    
    func removePermanentFiles(
        storedFileNames: [String]
    ) {
        for storedFileName in storedFileNames {
            do {
                try removePermanentFile(
                    storedFileName: storedFileName
                )
            } catch {
                logger.error(
                    "Could not remove a journal attachment: \((error as NSError).code)"
                )
            }
        }
    }

    func fileURL(
        storedFileName: String
    ) throws -> URL {

        try validatedPermanentFileURL(
            storedFileName: storedFileName
        )
    }

    // MARK: - Permanent File URL Validation

    private func validatedStoredExtension(
        _ storedFileName: String
    ) throws -> String {

        let name = storedFileName as NSString
        let ext = name.pathExtension

        guard storedFileName == name.lastPathComponent,
              let id = UUID(uuidString: name.deletingPathExtension),
              !ext.isEmpty,
              ext.utf8.count <= 16,
              ext.utf8.allSatisfy({
                  (97...122).contains($0) ||
                  (48...57).contains($0)
              }),
              storedFileName == id.uuidString + "." + ext else {
            throw JournalFileStorageError.invalidStoredFileName
        }

        return ext
    }

    private func validatedPermanentFileURL(
        storedFileName: String
    ) throws -> URL {

        let ext = try validatedStoredExtension(storedFileName)

        let directory: URL

        switch ext {
        case "pdf", "txt":
            directory = documentsDirectory

        case "m4a":
            directory = audioDirectory

        default:
            throw JournalFileStorageError.unsupportedType
        }

        return directory.appending(
            path: storedFileName,
            directoryHint: .notDirectory
        )
    }

    // MARK: - Launch Recovery

    /// Call once at launch, before any form can import or save attachments.
    func recoverAtLaunch(
        referencedFileNames: Set<String>
    ) throws {

        guard sessions.isEmpty else {
            throw JournalFileStorageError.sessionUnavailable
        }

        // Validate every reference before performing destructive cleanup.
        for name in referencedFileNames {
            _ = try validatedStoredExtension(name)
        }

        try prepareDirectories()

        // Recover permanent document attachments.
        try recoverPermanentDirectory(
            documentsDirectory,
            allowedExtensions: ["pdf", "txt"],
            referencedFileNames: referencedFileNames
        )

        // Recover permanent audio attachments.
        try recoverPermanentDirectory(
            audioDirectory,
            allowedExtensions: ["m4a"],
            referencedFileNames: referencedFileNames
        )

        // Remove abandoned staging sessions.
        let sessionURLs = try fileManager.contentsOfDirectory(
            at: stagingDirectory,
            includingPropertiesForKeys: [
                .isDirectoryKey,
                .isSymbolicLinkKey
            ]
        )

        for url in sessionURLs {
            let name = url.lastPathComponent

            guard let id = UUID(uuidString: name),
                  name == id.uuidString else {
                continue
            }

            let values = try url.resourceValues(
                forKeys: [
                    .isDirectoryKey,
                    .isSymbolicLinkKey
                ]
            )

            guard values.isDirectory == true,
                  values.isSymbolicLink != true else {
                continue
            }

            try removeIfPresent(
                url,
                using: fileManager
            )
        }
    }

    private func recoverPermanentDirectory(
        _ directory: URL,
        allowedExtensions: Set<String>,
        referencedFileNames: Set<String>
    ) throws {

        let urls = try fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [
                .isRegularFileKey,
                .isSymbolicLinkKey
            ]
        )

        for url in urls {
            let name = url.lastPathComponent

            // Preserve referenced and unsupported files.
            guard !referencedFileNames.contains(name),
                  let ext = try? validatedStoredExtension(name),
                  allowedExtensions.contains(ext) else {
                continue
            }

            let values = try url.resourceValues(
                forKeys: [
                    .isRegularFileKey,
                    .isSymbolicLinkKey
                ]
            )

            // Never follow symbolic links during recovery.
            guard values.isRegularFile == true,
                  values.isSymbolicLink != true else {
                continue
            }

            try removeIfPresent(
                url,
                using: fileManager
            )
        }
    }

    // MARK: - Blocking File Operations

    private nonisolated func copyToPermanentStorage(
        importedFile: ImportedJournalFile,
        directory: URL
    ) throws -> PreparedJournalFile {

        // Use a file manager local to the background operation.
        let manager = FileManager()

        let source = importedFile.temporaryURL
        let ext = source.pathExtension.lowercased()

        // Determine the supported attachment type.
        let contentType: UTType

        switch ext {
        case "pdf":
            contentType = .pdf

        case "txt":
            contentType = .plainText

        case "m4a":
            contentType = .mpeg4Audio

        default:
            throw JournalFileStorageError.unsupportedType
        }

        // Verify that the declared type matches the extension.
        guard importedFile.contentTypeIdentifier
                == contentType.identifier else {
            throw JournalFileStorageError.unsupportedType
        }

        // Generate a unique permanent filename.
        let storedFileName = UUID().uuidString + "." + ext

        let destination = directory.appending(
            path: storedFileName,
            directoryHint: .notDirectory
        )

        var copyStarted = false

        do {
            // Validate the staged attachment.
            _ = try validateAttachment(
                at: source,
                contentType: contentType
            )

            // Prevent overwriting an existing attachment.
            guard !manager.fileExists(atPath: destination.path) else {
                throw CocoaError(.fileWriteFileExists)
            }

            // Copy the attachment.
            copyStarted = true

            try manager.copyItem(
                at: source,
                to: destination
            )

            // Validate the permanent copy.
            let size = try validateAttachment(
                at: destination,
                contentType: contentType
            )

            // Return the prepared attachment metadata.
            return PreparedJournalFile(
                id: importedFile.id,
                displayName: importedFile.displayName,
                storedFileName: storedFileName,
                contentTypeIdentifier: contentType.identifier,
                fileSize: size,
                permanentURL: destination
            )

        } catch {
            // Remove any partial copy after a failed operation.
            if copyStarted {
                discardCopy(
                    at: destination,
                    using: manager
                )
            }

            throw error
        }
    }

    private nonisolated func copyToStaging(
        from source: ImportSource,
        directory: URL,
        sessionID: UUID
    ) throws -> ImportedJournalFile {
        let workerFileManager = FileManager()
        let url: URL
        let hasSecurityScope: Bool

        switch source {
        case .filesPicker(let pickedURL):
            guard pickedURL.startAccessingSecurityScopedResource() else {
                throw JournalFileStorageError.accessDenied
            }

            url = pickedURL
            hasSecurityScope = true

        case .appOwned(let localURL):
            url = localURL
            hasSecurityScope = false
        }

        defer {
            if hasSecurityScope {
                url.stopAccessingSecurityScopedResource()
            }
        }

        let ext = url.pathExtension.lowercased()
        let type: UTType

        switch ext {
        case "pdf":
            type = .pdf
        case "txt":
            type = .plainText
        default:
            throw JournalFileStorageError.unsupportedType
        }

        let id = UUID()
        let destination = directory
            .appending(path: id.uuidString, directoryHint: .notDirectory)
            .appendingPathExtension(ext)

        var coordinationError: NSError?
        var copyResult: Result<Void, Error>?
        var copyStarted = false

        do {
            NSFileCoordinator().coordinate(
                readingItemAt: url,
                options: [],
                error: &coordinationError
            ) { readableURL in
                copyResult = Result {
                    _ = try validateFileSize(at: readableURL)

                    guard !workerFileManager.fileExists(
                        atPath: destination.path
                    ) else {
                        throw CocoaError(.fileWriteFileExists)
                    }

                    copyStarted = true

                    try workerFileManager.copyItem(
                        at: readableURL,
                        to: destination
                    )
                }
            }

            if let coordinationError {
                throw coordinationError
            }

            guard let copyResult else {
                throw JournalFileStorageError.fileUnavailable
            }

            try copyResult.get()

            let size = try validateFileSize(at: destination)
            try validateDocument(at: destination, contentType: type)

            return ImportedJournalFile(
                id: id,
                displayName: url.lastPathComponent,
                temporaryURL: destination,
                contentTypeIdentifier: type.identifier,
                fileSize: size,
                formSessionID: sessionID
            )
        } catch {
            if copyStarted {
                discardCopy(at: destination, using: workerFileManager)
            }

            throw error
        }
    }
}

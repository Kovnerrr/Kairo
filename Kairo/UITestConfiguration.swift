//
//  UITestConfiguration.swift
//  Kairo
//
//  Created by Andrii Kovner on 09.12.26.
//

#if DEBUG

import Foundation

// MARK: - UI Test Configuration

enum UITestConfiguration {

    // MARK: - Launch Arguments

    nonisolated private static let launchArgument = "-ui-testing"

    // MARK: - Configuration

    nonisolated static func rootDirectory(
        fileManager: FileManager = .default
    ) -> URL? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let argumentsIndex = arguments.firstIndex(
            of: launchArgument
        ) else {
            return nil
        }

        let identifierIndex = argumentsIndex + 1
        guard arguments.indices.contains(identifierIndex),
              let identifier = UUID(
                uuidString: arguments[identifierIndex]
              ) else {
            fatalError("Invalid UI test launch identifier.")
        }
        guard let applicationSupport = fileManager.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first else {
            fatalError("Application Support directory is unavailable.")
        }

        return applicationSupport.appending(
            path: "KairoUITests",
            directoryHint: .isDirectory
        )
        .appending(
            path: identifier.uuidString,
            directoryHint: .isDirectory
        )
    }
}

#endif

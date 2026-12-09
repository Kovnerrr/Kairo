//
//  DailyReflectionUITests.swift
//  Kairo
//
//  Created by Andrii Kovner on 09.12.26.
//

import XCTest

final class DailyReflectionUITests: XCTestCase {

    // MARK: - Setup

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - Tests

    @MainActor
    func testReflectionLifecycle() throws {
        let app = launchApp()

        // Open the Journal tab.
        let journalTab = app.tabBars.buttons["Journal"]

        XCTAssertTrue(
            journalTab.waitForExistence(timeout: 10)
        )

        journalTab.tap()

        // Start today's reflection.
        let todayButton = app.buttons["reflection.today"]

        XCTAssertTrue(
            todayButton.waitForExistence(timeout: 5)
        )

        XCTAssertEqual(
            todayButton.label,
            "Start Today's Reflection"
        )

        todayButton.tap()

        // Verify that an empty reflection cannot be saved.
        let saveButton = app.buttons["reflection.save"]

        XCTAssertTrue(
            saveButton.waitForExistence(timeout: 5)
        )

        XCTAssertFalse(saveButton.isEnabled)

        // Verify whitespace-only validation.
        let answerEditor = app.textViews[
            "reflection.answer.wentWell"
        ]

        XCTAssertTrue(answerEditor.exists)

        answerEditor.tap()
        answerEditor.typeText("   ")

        XCTAssertFalse(saveButton.isEnabled)

        // Enter a valid answer.
        answerEditor.typeText("I made progress with SwiftUI.")

        XCTAssertTrue(saveButton.isEnabled)

        saveButton.tap()

        // Verify that today's reflection now exists.
        XCTAssertTrue(
            todayButton.waitForExistence(timeout: 5)
        )

        XCTAssertEqual(
            todayButton.label,
            "View Today's Reflection"
        )

        // Open reflection history.
        let historyButton = app.buttons["reflection.history"]

        XCTAssertTrue(
            historyButton.waitForExistence(timeout: 5)
        )

        historyButton.tap()

        // Verify that the saved reflection appears in history.
        let reflectionRows = app.buttons.matching(
            NSPredicate(
                format: "identifier BEGINSWITH %@",
                "reflection.row."
            )
        )

        let reflectionRow = reflectionRows.firstMatch

        XCTAssertTrue(
            reflectionRow.waitForExistence(timeout: 5)
        )

        XCTAssertEqual(reflectionRows.count, 1)

        reflectionRow.tap()

        // Verify the saved answer in the detail view.
        let savedAnswer = app.staticTexts[
            "reflection.detail.wentWell"
        ]

        XCTAssertTrue(
            savedAnswer.waitForExistence(timeout: 5)
        )

        XCTAssertEqual(
            savedAnswer.label,
            "I made progress with SwiftUI."
        )

        // Edit the existing reflection.
        let editButton = app.buttons["reflection.edit"]

        XCTAssertTrue(editButton.exists)

        editButton.tap()

        XCTAssertTrue(
            answerEditor.waitForExistence(timeout: 5)
        )

        replaceText(
            in: answerEditor,
            with: "I made progress with SwiftUI. I also learned SwiftData."
        )

        XCTAssertTrue(saveButton.isEnabled)

        saveButton.tap()

        let updatedAnswer = "I made progress with SwiftUI. I also learned SwiftData."

        // Verify that the detail view displays the updated answer.
        XCTAssertTrue(
            savedAnswer.waitForExistence(timeout: 5)
        )

        XCTAssertEqual(
            savedAnswer.label,
            updatedAnswer
        )

        // Return to history and verify that the row is updated.
        app.navigationBars.buttons.firstMatch.tap()

        XCTAssertTrue(
            reflectionRow.waitForExistence(timeout: 5)
        )

        XCTAssertEqual(reflectionRows.count, 1)

        XCTAssertTrue(
            reflectionRow.label.contains(updatedAnswer)
        )

        reflectionRow.tap()

        // Verify that cancelling an edit does not persist changes.
        XCTAssertTrue(
            editButton.waitForExistence(timeout: 5)
        )

        editButton.tap()

        XCTAssertTrue(
            answerEditor.waitForExistence(timeout: 5)
        )

        replaceText(
            in: answerEditor,
            with: "Unsaved changes."
        )

        let cancelButton = app.buttons["reflection.cancel"]

        XCTAssertTrue(cancelButton.exists)

        cancelButton.tap()

        // Verify that the original saved answer is unchanged.
        XCTAssertTrue(
            savedAnswer.waitForExistence(timeout: 5)
        )

        XCTAssertEqual(
            savedAnswer.label,
            updatedAnswer
        )
    }

    @MainActor
    func testReflectionPersistsAfterRelaunch() throws {
        let testID = UUID()

        let app = launchApp(testID: testID)

        // Open the Journal tab.
        let journalTab = app.tabBars.buttons["Journal"]

        XCTAssertTrue(
            journalTab.waitForExistence(timeout: 10)
        )

        journalTab.tap()

        // Create today's reflection.
        let todayButton = app.buttons["reflection.today"]

        XCTAssertTrue(
            todayButton.waitForExistence(timeout: 5)
        )

        XCTAssertEqual(
            todayButton.label,
            "Start Today's Reflection"
        )

        todayButton.tap()

        let answerEditor = app.textViews[
            "reflection.answer.wentWell"
        ]

        XCTAssertTrue(
            answerEditor.waitForExistence(timeout: 5)
        )

        answerEditor.tap()
        answerEditor.typeText("Reflection persistence test.")

        let saveButton = app.buttons["reflection.save"]

        XCTAssertTrue(saveButton.isEnabled)

        saveButton.tap()

        XCTAssertTrue(
            todayButton.waitForExistence(timeout: 5)
        )

        XCTAssertEqual(
            todayButton.label,
            "View Today's Reflection"
        )

        // Terminate and relaunch using the same test storage.
        app.terminate()

        let relaunchedApp = launchApp(testID: testID)

        // Return to the Journal tab.
        let relaunchedJournalTab = relaunchedApp.tabBars.buttons[
            "Journal"
        ]

        XCTAssertTrue(
            relaunchedJournalTab.waitForExistence(timeout: 10)
        )

        relaunchedJournalTab.tap()

        // Verify that today's reflection still exists.
        let relaunchedTodayButton = relaunchedApp.buttons[
            "reflection.today"
        ]

        XCTAssertTrue(
            relaunchedTodayButton.waitForExistence(timeout: 5)
        )

        XCTAssertEqual(
            relaunchedTodayButton.label,
            "View Today's Reflection"
        )

        relaunchedTodayButton.tap()

        // Verify that the saved answer survived the relaunch.
        let savedAnswer = relaunchedApp.staticTexts[
            "reflection.detail.wentWell"
        ]

        XCTAssertTrue(
            savedAnswer.waitForExistence(timeout: 5)
        )

        XCTAssertEqual(
            savedAnswer.label,
            "Reflection persistence test."
        )

        // Return to Journal.
        relaunchedApp.navigationBars.buttons.firstMatch.tap()

        // Verify that history contains exactly one reflection.
        let historyButton = relaunchedApp.buttons[
            "reflection.history"
        ]

        XCTAssertTrue(
            historyButton.waitForExistence(timeout: 5)
        )

        historyButton.tap()

        let reflectionRows = relaunchedApp.buttons.matching(
            NSPredicate(
                format: "identifier BEGINSWITH %@",
                "reflection.row."
            )
        )

        XCTAssertTrue(
            reflectionRows.firstMatch.waitForExistence(timeout: 5)
        )

        XCTAssertEqual(reflectionRows.count, 1)

        // Return to Journal.
        relaunchedApp.navigationBars.buttons.firstMatch.tap()

        // Verify that the regular journal entry form still works.
        let addEntryButton = relaunchedApp.buttons[
            "Add journal entry"
        ]

        XCTAssertTrue(
            addEntryButton.waitForExistence(timeout: 5)
        )

        addEntryButton.tap()

        XCTAssertTrue(
            relaunchedApp.navigationBars["New Entry"]
                .waitForExistence(timeout: 5)
        )

        relaunchedApp.buttons["Cancel"].tap()

        // Verify that Photos does not display the reflection card.
        let photosButton = relaunchedApp.buttons["Photos"]

        XCTAssertTrue(
            photosButton.waitForExistence(timeout: 5)
        )

        photosButton.tap()

        XCTAssertFalse(relaunchedTodayButton.exists)

        // Verify that the reflection card returns in Entries.
        let entriesButton = relaunchedApp.buttons["Entries"]

        XCTAssertTrue(entriesButton.exists)

        entriesButton.tap()

        XCTAssertTrue(
            relaunchedTodayButton.waitForExistence(timeout: 5)
        )
    }


    // MARK: - Helpers
    @MainActor
    private func replaceText(
        in element: XCUIElement,
        with text: String
    ) {
        element.tap()

        if let currentText = element.value as? String,
           !currentText.isEmpty {

            element.press(forDuration: 1.2)

            let selectAll = XCUIApplication()
                .menuItems["Select All"]

            XCTAssertTrue(
                selectAll.waitForExistence(timeout: 5)
            )

            selectAll.tap()
        }

        element.typeText(text)
    }

    @MainActor
    private func launchApp(
        testID: UUID = UUID()
    ) -> XCUIApplication {
        let app = XCUIApplication()

        app.launchArguments += [
            "-ui-testing",
            testID.uuidString
        ]

        app.launch()

        return app
    }
}

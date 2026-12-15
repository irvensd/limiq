import XCTest

@MainActor final class CommandUITests: XCTestCase {
    private let app = XCUIApplication()
    private var titleField: XCUIElement { app.descendants(matching: .any)["taskTitle"].firstMatch }

    override func setUp() async throws {
        continueAfterFailure = false
        app.launchEnvironment["COMMAND_UI_STORE"] = UUID().uuidString
        if name.contains("Onboarding") { app.launchEnvironment["COMMAND_ONBOARDING"] = "1" }
        app.launch()
    }

    private func create(_ title: String) {
        let add = app.buttons["newTask"]
        XCTAssertTrue(add.waitForExistence(timeout: 8))
        add.tap()
        XCTAssertTrue(titleField.waitForExistence(timeout: 5))
        titleField.tap()
        titleField.typeText(title)
        app.buttons["save"].tap()
        XCTAssertTrue(app.buttons["openTask \(title)"].waitForExistence(timeout: 5))
    }

    private func relaunch() {
        app.terminate()
        app.launch()
    }

    func testCreateEditAndPersist() {
        create("Draft talk")
        app.buttons["openTask Draft talk"].tap()
        XCTAssertTrue(titleField.waitForExistence(timeout: 5))
        titleField.tap(withNumberOfTaps: 3, numberOfTouches: 1)
        titleField.typeText("Rehearse keynote")
        app.buttons["save"].tap()
        relaunch()
        XCTAssertTrue(app.buttons["openTask Rehearse keynote"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["openTask Draft talk"].exists)
    }

    func testCompleteAndReopenAfterRelaunch() {
        create("Review budget")
        app.buttons["Complete Review budget"].tap()
        XCTAssertTrue(app.buttons["openTask Review budget"].waitForNonExistence(timeout: 5))
        relaunch()
        let all = app.buttons["viewAllTasks"]
        XCTAssertTrue(all.waitForExistence(timeout: 8))
        all.tap()
        app.segmentedControls.buttons["Completed"].tap()
        let reopen = app.buttons["Reopen Review budget"]
        XCTAssertTrue(reopen.waitForExistence(timeout: 5))
        reopen.tap()
        app.segmentedControls.buttons["Open"].tap()
        XCTAssertTrue(app.buttons["Complete Review budget"].waitForExistence(timeout: 5))
    }

    func testCapturePersistsAcrossRelaunch() {
        app.tabBars.buttons["Capture"].tap()
        let field = app.textFields["captureText"]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.tap()
        field.typeText("Hold the retreat idea")
        app.buttons["captureSend"].tap()
        XCTAssertTrue(app.staticTexts["Hold the retreat idea"].waitForExistence(timeout: 5))
        relaunch()
        app.tabBars.buttons["Capture"].tap()
        XCTAssertTrue(app.staticTexts["Hold the retreat idea"].waitForExistence(timeout: 8))
    }

    func testDailyPlanSchedulesAndSurvivesRelaunch() {
        create("Ship notes")
        let plan = app.buttons["planMyDay"]
        XCTAssertTrue(plan.waitForExistence(timeout: 5))
        plan.tap()
        let suggest = app.buttons["suggest Ship notes"]
        XCTAssertTrue(suggest.waitForExistence(timeout: 5))
        suggest.tap()
        app.buttons["savePlan"].tap()
        relaunch()
        app.buttons["planMyDay"].tap()
        let reschedule = app.buttons["reschedule Ship notes"]
        if !reschedule.waitForExistence(timeout: 3) { app.swipeUp() }
        XCTAssertTrue(reschedule.waitForExistence(timeout: 5))
        reschedule.tap()
        relaunch()
        app.buttons["planMyDay"].tap()
        XCTAssertTrue(app.staticTexts["Choose the commitments for today."].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Ship notes"].exists)
    }

    func testOnboardingSkipThenTodayPersists() {
        let skip = app.buttons["onboardingSkip"]
        XCTAssertTrue(skip.waitForExistence(timeout: 8))
        skip.tap()
        XCTAssertTrue(app.buttons["newTask"].waitForExistence(timeout: 8))
        relaunch()
        XCTAssertTrue(app.buttons["newTask"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["onboardingSkip"].exists)
    }

    func testCreateAreaProjectAndTaskPersists() {
        app.tabBars.buttons["Areas"].tap()
        let career = app.staticTexts["Career"].firstMatch
        XCTAssertTrue(career.waitForExistence(timeout: 5))
        career.tap()
        app.buttons["Add project"].tap()
        let project = app.textFields["projectTitle"]
        XCTAssertTrue(project.waitForExistence(timeout: 5))
        project.tap()
        project.typeText("Client launch")
        app.buttons["save"].tap()
        app.buttons["Add task"].tap()
        XCTAssertTrue(titleField.waitForExistence(timeout: 5))
        titleField.tap()
        titleField.typeText("Write the brief")
        app.buttons["save"].tap()
        relaunch()
        XCTAssertTrue(app.buttons["openTask Write the brief"].waitForExistence(timeout: 8))
    }

    func testCaptureConvertsToTaskAndPersists() {
        app.tabBars.buttons["Capture"].tap()
        let field = app.textFields["captureText"]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.tap()
        field.typeText("Call the printer")
        app.buttons["captureSend"].tap()
        app.buttons["Organize"].firstMatch.tap()
        app.buttons["Convert to task"].tap()
        relaunch()
        XCTAssertTrue(app.buttons["openTask Call the printer"].waitForExistence(timeout: 8))
    }

    func testSettingsCalendarAndDemonstrationData() {
        create("My real task")
        app.buttons["settings"].tap()
        XCTAssertTrue(app.buttons["calendarConnect"].waitForExistence(timeout: 5))
        let load = app.buttons["loadExamples"]
        if !load.waitForExistence(timeout: 2) { app.swipeUp() }
        XCTAssertTrue(load.waitForExistence(timeout: 5))
        load.tap()
        app.buttons["Load"].tap()
        app.buttons["Done"].tap()
        XCTAssertTrue(app.staticTexts["Send the client proposal"].waitForExistence(timeout: 8))
        app.buttons["settings"].tap()
        let remove = app.buttons["Remove demonstration data"]
        if !remove.waitForExistence(timeout: 2) { app.swipeUp() }
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        remove.tap()
        let confirm = app.sheets.buttons["Remove demonstration data"]
        if confirm.waitForExistence(timeout: 2) { confirm.tap() }
        else { app.alerts.buttons["Remove demonstration data"].tap() }
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["openTask My real task"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["Send the client proposal"].exists)
    }
}

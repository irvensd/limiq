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

    private func openProjects() {
        app.tabBars.buttons["Workspace"].tap()
        let module = app.buttons["openModule projects"]
        XCTAssertTrue(module.waitForExistence(timeout: 8))
        module.tap()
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
        openProjects()
        let add = app.buttons["newProject"]
        XCTAssertTrue(add.waitForExistence(timeout: 8))
        add.tap()
        let project = app.textFields["projectTitle"]
        XCTAssertTrue(project.waitForExistence(timeout: 5))
        project.tap()
        project.typeText("Client launch")
        app.buttons["save"].tap()
        let row = app.buttons["openProject Client launch"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        app.buttons["projectMenu"].tap()
        app.buttons["editProject"].tap()
        XCTAssertTrue(project.waitForExistence(timeout: 5))
        project.tap(withNumberOfTaps: 3, numberOfTouches: 1)
        project.typeText("Client relaunch")
        app.buttons["save"].tap()
        XCTAssertTrue(app.navigationBars["Client relaunch"].waitForExistence(timeout: 5))
        app.buttons["addProjectTask"].tap()
        XCTAssertTrue(titleField.waitForExistence(timeout: 5))
        titleField.tap()
        titleField.typeText("Write the brief")
        app.buttons["save"].tap()
        let none = app.staticTexts["projectTaskProgress"]
        if !none.waitForExistence(timeout: 3) { app.swipeUp() }
        XCTAssertTrue(none.waitForExistence(timeout: 5))
        XCTAssertEqual(none.label, "0 of 1 tasks")
        app.buttons["Complete Write the brief"].tap()
        XCTAssertEqual(app.staticTexts["projectTaskProgress"].label, "1 of 1 tasks")
        app.buttons["projectMenu"].tap()
        app.buttons["pauseProject"].tap()
        app.buttons["projectMenu"].tap()
        app.buttons["parkProject"].tap()
        app.navigationBars.buttons["Projects"].tap()
        app.buttons["projectFilter"].tap()
        app.buttons["filterSomeday"].tap()
        XCTAssertTrue(app.staticTexts["Client relaunch"].waitForExistence(timeout: 5))
        relaunch()
        openProjects()
        XCTAssertTrue(app.staticTexts["Client relaunch"].waitForExistence(timeout: 8))
        app.buttons["projectFilter"].tap()
        app.buttons["filterActive"].tap()
        XCTAssertFalse(app.staticTexts["Client relaunch"].exists)
        XCTAssertFalse(app.buttons["openTask Write the brief"].exists)
    }

    func testPlanAndReviewTabsOpen() {
        app.tabBars.buttons["Plan"].tap()
        XCTAssertTrue(app.buttons["planMenu"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Open time"].waitForExistence(timeout: 5))
        app.buttons["planMenu"].tap()
        XCTAssertTrue(app.buttons["timelineToggle"].waitForExistence(timeout: 5))
        app.buttons["timelineToggle"].tap()
        app.tabBars.buttons["Review"].tap()
        XCTAssertTrue(app.staticTexts["What did I accomplish?"].waitForExistence(timeout: 8))
        let detail = app.buttons["moreDetail"]
        if !detail.waitForExistence(timeout: 2) { app.swipeUp() }
        XCTAssertTrue(detail.waitForExistence(timeout: 5))
        detail.tap()
        XCTAssertTrue(app.navigationBars["More detail"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Workspace"].tap()
        XCTAssertTrue(app.buttons["openModule projects"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["openModule goals"].exists)
        XCTAssertTrue(app.buttons["openModule routines"].exists)
        XCTAssertTrue(app.buttons["openModule training"].exists)
        XCTAssertTrue(app.buttons["openModule notes"].exists)
        XCTAssertFalse(app.buttons["openModule sermon"].exists)
        app.buttons["openModule projects"].tap()
        XCTAssertTrue(app.buttons["newProject"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Today"].tap()
        XCTAssertTrue(app.buttons["planMyDay"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Capture"].tap()
        XCTAssertTrue(app.textFields["captureText"].waitForExistence(timeout: 5))
    }

    func testWorkspaceModuleSettingsPersist() {
        app.tabBars.buttons["Workspace"].tap()
        XCTAssertTrue(app.buttons["openModule goals"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["openModule notes"].exists)
        XCTAssertFalse(app.buttons["openModule sermon"].exists)
        app.buttons["workspaceMenu"].tap()
        app.buttons["workspaceSettings"].tap()
        let goals = app.switches["moduleEnabled goals"]
        XCTAssertTrue(goals.waitForExistence(timeout: 5))
        if !goals.isHittable { app.swipeUp() }
        goals.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        if goals.value as? String != "0" { goals.tap() }
        XCTAssertEqual(goals.value as? String, "0")
        let pin = app.switches["modulePinned projects"]
        XCTAssertTrue(pin.waitForExistence(timeout: 5))
        pin.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        if pin.value as? String != "1" { pin.tap() }
        XCTAssertEqual(pin.value as? String, "1")
        relaunch()
        app.tabBars.buttons["Today"].tap()
        let pinned = app.descendants(matching: .any)["pinnedModule projects"]
        if !pinned.waitForExistence(timeout: 3) { app.swipeUp() }
        XCTAssertTrue(pinned.waitForExistence(timeout: 5))
        app.tabBars.buttons["Workspace"].tap()
        XCTAssertTrue(app.buttons["openModule projects"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["openModule goals"].exists)
        XCTAssertTrue(app.buttons["openModule routines"].exists)
        XCTAssertFalse(app.staticTexts["Training, not in this version"].exists)
        XCTAssertTrue(app.buttons["openModule notes"].exists)
    }

    func testTrainingAndSermonPersist() {
        app.tabBars.buttons["Workspace"].tap()
        let training = app.buttons["openModule training"]
        XCTAssertTrue(training.waitForExistence(timeout: 8))
        training.tap()
        app.buttons["newProgram"].tap()
        let program = app.textFields["programTitle"]
        XCTAssertTrue(program.waitForExistence(timeout: 5))
        program.tap()
        program.typeText("Back day")
        app.buttons["save"].tap()
        XCTAssertTrue(app.staticTexts["Back day"].waitForExistence(timeout: 5))
        app.navigationBars["Training"].buttons.firstMatch.tap()
        app.buttons["Add"].tap()
        app.buttons["addSermonStudio"].tap()
        app.buttons["openModule sermon"].tap()
        app.buttons["newSermon"].tap()
        let sermon = app.textFields["sermonTitle"]
        XCTAssertTrue(sermon.waitForExistence(timeout: 5))
        sermon.tap()
        sermon.typeText("Case Closed")
        app.buttons["save"].tap()
        XCTAssertTrue(app.staticTexts["Case Closed"].waitForExistence(timeout: 5))
        relaunch()
        app.tabBars.buttons["Workspace"].tap()
        app.buttons["openModule training"].tap()
        XCTAssertTrue(app.staticTexts["Back day"].waitForExistence(timeout: 8))
        app.navigationBars["Training"].buttons.firstMatch.tap()
        app.buttons["openModule sermon"].tap()
        XCTAssertTrue(app.staticTexts["Case Closed"].waitForExistence(timeout: 5))
    }

    func testCustomWorkspaceKeepsTheFieldsYouChoose() {
        app.tabBars.buttons["Workspace"].tap()
        app.buttons["Add"].tap()
        app.buttons["newWorkspace"].tap()
        let name = app.textFields["workspaceName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Messages")
        app.buttons["addWorkspaceField"].tap()
        let field = app.textFields["fieldName 0"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Scripture")
        app.buttons["save"].tap()
        let folder = app.buttons["openWorkspace Messages"]
        XCTAssertTrue(folder.waitForExistence(timeout: 5))
        folder.tap()
        app.buttons["newEntry"].tap()
        let title = app.textFields["entryTitle"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText("Sunday")
        let scripture = app.textFields["entryField Scripture"]
        scripture.tap()
        scripture.typeText("Romans 8")
        app.buttons["save"].tap()
        XCTAssertTrue(app.staticTexts["Sunday"].waitForExistence(timeout: 5))
        relaunch()
        app.tabBars.buttons["Workspace"].tap()
        XCTAssertTrue(app.buttons["openWorkspace Messages"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["openModule sermon"].exists)
        app.buttons["openWorkspace Messages"].tap()
        XCTAssertTrue(app.staticTexts["Sunday"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Romans 8"].exists)
    }

    func testEditAvailabilityPersists() {
        app.buttons["settings"].tap()
        let availability = app.buttons["Availability"]
        XCTAssertTrue(availability.waitForExistence(timeout: 5))
        availability.tap()
        let saturday = app.switches["restSaturday"]
        XCTAssertTrue(saturday.waitForExistence(timeout: 5))
        saturday.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        if saturday.value as? String != "1" { saturday.tap() }
        XCTAssertEqual(saturday.value as? String, "1")
        app.buttons["saveAvailability"].tap()
        relaunch()
        app.buttons["settings"].tap()
        XCTAssertTrue(app.buttons["Availability"].waitForExistence(timeout: 8))
        app.buttons["Availability"].tap()
        let saved = app.switches["restSaturday"]
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        XCTAssertEqual(saved.value as? String, "1")
    }

    func testCaptureKeyboardDismissesWhenTappingAway() {
        app.tabBars.buttons["Capture"].tap()
        let field = app.textFields["captureText"]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        app.buttons["Add"].tap()
        XCTAssertTrue(app.buttons["Note"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Workout"].exists)
        XCTAssertTrue(app.buttons["Sermon idea"].exists)
        XCTAssertTrue(app.buttons["Reminder"].exists)
        XCTAssertTrue(app.buttons["Detailed task"].exists)
        XCTAssertTrue(app.staticTexts["What's on your mind?"].exists)
        app.collectionViews.buttons["Note"].tap()
        field.tap()
        field.typeText("Hold this")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        app.staticTexts["Recent captures"].tap()
        let keyboard = app.keyboards.firstMatch
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == FALSE"), object: keyboard)
        wait(for: [gone], timeout: 3)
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

import XCTest

@MainActor final class CommandUITests: XCTestCase {
    private let app = XCUIApplication()
    private var titleField: XCUIElement { app.descendants(matching: .any)["taskTitle"].firstMatch }

    override func setUp() async throws {
        continueAfterFailure = false
        app.launchEnvironment["COMMAND_UI_STORE"] = UUID().uuidString
        if name.contains("testReliability") {
            app.launchEnvironment["COMMAND_STARTER_TAB"] = "1"
            app.launchEnvironment["COMMAND_CAPTURE"] = "populated"
            app.launchEnvironment["COMMAND_NOTIFICATIONS"] = "denied"
            app.launchArguments += ["-appearance", name.contains("Dark") ? "2" : "1"]
        }
        if name.contains("testDailyPlanSchedules") { app.launchEnvironment["COMMAND_PLANNER"] = "choose" }
        if name.contains("testPlannerConflict") { app.launchEnvironment["COMMAND_PLANNER"] = "conflict" }
        if name.contains("testWorkspaceModuleSettingsPersist") {
            app.launchEnvironment["COMMAND_STARTER_TAB"] = "1"
            app.launchArguments += ["-appearance", "1"]
        }
        if name.contains("testProjectBoardMove") || name.contains("testProjectPlanSuggestion") {
            app.launchEnvironment["COMMAND_STARTER_TAB"] = "1"
            app.launchEnvironment["COMMAND_PROJECTS"] = name.contains("testProjectBoardMove") ? "Board" : "Planning"
        }
        if name.contains("testMyTasks") { app.launchEnvironment["COMMAND_TASKS"] = "1" }
        if name.contains("testIntegrationStatus") {
            app.launchEnvironment["COMMAND_CALENDAR_SAMPLE"] = "1"
            app.launchEnvironment["COMMAND_HEALTH_SAMPLE"] = "1"
            app.launchArguments += ["-appearance", name.contains("Dark") ? "2" : "1"]
        }
        if name.contains("testHealthLateRun") {
            app.launchEnvironment["COMMAND_LATE_RUN"] = "1"
            app.launchEnvironment["COMMAND_HEALTH_SAMPLE"] = "1"
        }
        if name.contains("testHealthWeeklyHistory") {
            app.launchEnvironment["COMMAND_STARTER_TAB"] = "4"
            app.launchEnvironment["COMMAND_HEALTH_SAMPLE"] = "1"
        }
        if name.contains("testIntegrationConfirmation") {
            app.launchEnvironment["COMMAND_CALENDAR_SAMPLE"] = "1"
            app.launchEnvironment["COMMAND_HEALTH_SAMPLE"] = "1"
        }
        if name.contains("FirstSteps") || name.contains("StarterPages") {
            app.launchEnvironment["COMMAND_FIRST_DAY"] = name.contains("Complete") ? "busy" : "empty"
            app.launchArguments += ["-displayName", "Irvens"]
        }
        if name.contains("Onboarding") {
            app.launchEnvironment["COMMAND_ONBOARDING"] = "1"
            app.launchArguments += ["-appearance", name.contains("Dark") ? "2" : "1"]
        }
        if name.contains("testTodayAgenda") || name.contains("testScheduleWeekSwipe") { app.launchEnvironment["COMMAND_AGENDA"] = "1" }
        if name.contains("testVisual") {
            let large = name.contains("Large")
            app.launchEnvironment["COMMAND_VISUAL"] = "1"
            app.launchArguments += ["-appearance", (large || name.contains("Light")) ? "1" : "2", "-UIPreferredContentSizeCategoryName",
                                    large ? "UICTContentSizeCategoryAccessibilityL" : "UICTContentSizeCategoryL"]
        }
        app.launch()
    }

    func testVisualDark() { checkScreens("Dark") }
    func testVisualLarge() { checkScreens("Large") }

    func testVisualWorkspaceCaptureLight() { checkWorkspaceCapture("Light") }
    func testVisualWorkspaceCaptureDark() { checkWorkspaceCapture("Dark") }

    private func chooseCreate(_ kind: String) {
        let add = app.buttons["Create"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 45))
        add.tap()
        let button = app.buttons["create" + kind]
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        button.tap()
    }

    private func openInbox() {
        let tab = app.tabBars.buttons["Workspace"]
        XCTAssertTrue(tab.waitForExistence(timeout: 45))
        tab.tap()
        let inbox = app.buttons["workspaceInbox"]
        XCTAssertTrue(inbox.waitForExistence(timeout: 10))
        inbox.tap()
    }

    private func saveDraft(_ text: String, kind: String = "Idea") {
        chooseCreate(kind)
        let field = app.textFields["captureText"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText(text)
        app.buttons["captureSend"].tap()
        if kind == "Reminder" {
            // A fresh simulator asks for permission before the editor can close.
            let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            let prompt = system.alerts.matching(NSPredicate(format: "label CONTAINS[c] %@ AND label CONTAINS[c] %@", "Limiqo", "Notifications")).firstMatch
            if prompt.waitForExistence(timeout: 4) {
                snapshot("First notification request")
                prompt.buttons["Allow"].tap()
            }
            confirmIfNotificationsDenied()
        }
        XCTAssertTrue(field.waitForNonExistence(timeout: 10))
    }

    private func confirmIfNotificationsDenied() {
        let warning = app.alerts["Notifications are off"].firstMatch
        if warning.waitForExistence(timeout: 2) { warning.buttons["Save anyway"].tap() }
    }

    func testCaptureBatchArchiveAndRestore() {
        saveDraft("First idea")
        saveDraft("Second idea")
        openInbox()
        for action in ["Archive", "Restore"] {
            app.buttons["Select"].tap()
            app.buttons["captureRow First idea"].tap()
            app.buttons["captureRow Second idea"].tap()
            app.buttons[action + " selected"].tap()
            let destination = action == "Archive" ? "Archived (2)" : "Unsorted (2)"
            let filter = app.segmentedControls.buttons[destination]
            XCTAssertTrue(filter.waitForExistence(timeout: 8))
            filter.tap()
        }
        app.buttons["captureRow First idea"].tap()
        app.buttons["Make task"].tap()
        XCTAssertTrue(titleField.waitForExistence(timeout: 10))
        XCTAssertEqual(titleField.value as? String, "First idea")
        app.buttons["save"].tap()
        XCTAssertTrue(app.segmentedControls.buttons["Unsorted (1)"].waitForExistence(timeout: 8))
    }

    private func checkWorkspaceCapture(_ mode: String) {
        let tabs = app.tabBars.buttons
        XCTAssertTrue(tabs["Workspace"].waitForExistence(timeout: 45))
        tabs["Workspace"].tap()
        let pin = app.buttons["pinProject"]
        XCTAssertTrue(pin.waitForExistence(timeout: 15))
        func shot(_ screen: String) {
            Thread.sleep(forTimeInterval: 1.2)
            snapshot(mode + " " + screen)
        }
        shot("Unpinned")
        pin.tap()
        app.buttons["pinChoice Leadership summit"].tap()
        let project = app.buttons["featuredProject"]
        XCTAssertTrue(project.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Recently edited"].exists)
        shot("Workspace")
        app.buttons["workspaceInbox"].tap()
        let row = app.buttons["captureRow Explore a mentoring breakfast for new leaders"]
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        shot("Capture")
        row.tap()
        XCTAssertTrue(app.buttons["Archive"].waitForExistence(timeout: 5))
        shot("Expanded")
        app.buttons["Archive"].tap()
        let archived = app.segmentedControls.buttons["Archived (1)"]
        XCTAssertTrue(archived.waitForExistence(timeout: 8))
        archived.tap()
        row.tap()
        app.buttons["Restore"].tap()
        XCTAssertTrue(app.segmentedControls.buttons["Unsorted (1)"].waitForExistence(timeout: 8))
        app.segmentedControls.buttons["Unsorted (1)"].tap()
        chooseCreate("Note")
        app.buttons["Meeting notes"].tap()
        let field = app.textFields["captureText"]
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue((field.value as? String)?.contains("Decisions") == true)
        shot("Template")
        app.buttons["captureSend"].tap()
        XCTAssertTrue(app.segmentedControls.buttons["Unsorted (2)"].waitForExistence(timeout: 8))
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["completeFeatured"].tap()
        XCTAssertTrue(project.label.contains("Rehearse on stage"))
    }

    private func checkScreens(_ variant: String) {
        let tabs = app.tabBars.buttons
        XCTAssertTrue(tabs["Today"].waitForExistence(timeout: 30))
        // The tab selection updates before the crossfade finishes on iOS 18.
        func settledSnapshot(_ screen: String) {
            Thread.sleep(forTimeInterval: 1)
            snapshot(variant + " " + screen)
        }
        settledSnapshot("Today")
        let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
        origin.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42)),
                     withVelocity: .slow, thenHoldForDuration: 0.3)
        settledSnapshot("Agenda")
        for title in ["Workspace", "Review", "Plan"] {
            tabs[title].tap()
            XCTAssertTrue(tabs[title].wait(for: \.isSelected, toEqual: true, timeout: 8))
            settledSnapshot(title)
            if title == "Review" {
                let day = app.buttons["reviewDay 0"]
                day.tap()
                XCTAssertTrue(day.wait(for: \.isSelected, toEqual: true, timeout: 5))
                app.buttons["All week"].tap()
                XCTAssertTrue(day.wait(for: \.isSelected, toEqual: false, timeout: 5))
                if variant == "Large" {
                    origin.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.44)),
                                 withVelocity: .slow, thenHoldForDuration: 0.3)
                    settledSnapshot("Chart")
                }
            }
            if title == "Plan" {
                origin.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.48)),
                             withVelocity: .slow, thenHoldForDuration: 0.3)
                settledSnapshot("Events")
            }
        }
        chooseCreate("Idea")
        let field = app.textFields["captureText"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 8))
        field.typeText("Discuss the summit schedule and rehearsal with our regional team")
        settledSnapshot("Keyboard")
        let send = app.buttons["captureSend"]
        XCTAssertTrue(send.isHittable)
        send.tap()
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 6))
        openInbox()
        settledSnapshot("Inbox")

        app.terminate()
        app.launchEnvironment["COMMAND_UI_STORE"] = UUID().uuidString
        app.launchEnvironment.removeValue(forKey: "COMMAND_VISUAL")
        app.launch()
        XCTAssertTrue(app.buttons["newTask"].waitForExistence(timeout: 30))
        settledSnapshot("Empty")
    }

    private func openSettings() {
        app.buttons["todayMore"].tap()
        app.buttons["settings"].tap()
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

    private func dismissKeyboard() {
        let keyboard = app.keyboards.firstMatch
        guard keyboard.exists else { return }
        if keyboard.buttons["Return"].exists { keyboard.buttons["Return"].tap() }
        else if keyboard.buttons["return"].exists { keyboard.buttons["return"].tap() }
        else { app.swipeDown() }
    }

    private func turnOn(_ toggle: XCUIElement) {
        guard toggle.value as? String != "1" else { return }
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        if toggle.value as? String != "1" { toggle.tap() }
        XCTAssertEqual(toggle.value as? String, "1")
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

    private func snapshot(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testTodayFirstTaskAndSuggestions() {
        let first = app.buttons["newTask"]
        XCTAssertTrue(first.waitForExistence(timeout: 8))
        snapshot("Today empty")
        first.tap()
        XCTAssertTrue(titleField.waitForExistence(timeout: 5))
        titleField.tap()
        titleField.typeText("Rehearse keynote")
        app.buttons["save"].tap()
        XCTAssertTrue(app.buttons["openTask Rehearse keynote"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Suggested"].exists)
        XCTAssertTrue(app.buttons["planMyDay"].label.contains("0 planned"))
        snapshot("Today suggested")
        app.buttons["addToToday Rehearse keynote"].tap()
        XCTAssertTrue(app.buttons["Complete Rehearse keynote"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Suggested"].exists)
        XCTAssertTrue(app.buttons["planMyDay"].label.contains("1 planned"))
        snapshot("Today planned")
        app.buttons["todayFocus"].tap()
        XCTAssertTrue(app.buttons["End session"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Rehearse keynote"].exists)
        snapshot("Focus")
        app.buttons["End session"].tap()
        app.buttons["Done"].tap()
        app.buttons["Complete Rehearse keynote"].tap()
        XCTAssertTrue(app.buttons["openTask Rehearse keynote"].waitForNonExistence(timeout: 5))
    }

    func testTodayAgenda() {
        XCTAssertTrue(app.staticTexts["Summit rehearsal"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Budget review"].exists)
        XCTAssertFalse(app.buttons["lifeItem event-Client call"].exists)
        snapshot("Agenda")
        openSettings()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        app.buttons["See plan"].tap()
        XCTAssertTrue(app.buttons["planMenu"].waitForExistence(timeout: 5))
    }

    func testScheduleWeekSwipe() {
        app.tabBars.buttons["Plan"].tap()
        let strip = app.descendants(matching: .any)["planWeekStrip"].firstMatch
        XCTAssertTrue(strip.waitForExistence(timeout: 10))
        let event = app.staticTexts["Summit rehearsal"]
        XCTAssertTrue(event.waitForExistence(timeout: 8))
        snapshot("Schedule")
        strip.swipeLeft()
        XCTAssertTrue(app.staticTexts["Nothing scheduled."].waitForExistence(timeout: 8))
        strip.swipeRight()
        XCTAssertTrue(event.waitForExistence(timeout: 8))
    }

    func testMyTasks() {
        let complete = app.buttons["Complete Send client proposal"]
        XCTAssertTrue(complete.waitForExistence(timeout: 10))
        snapshot("Tasks")
        app.buttons["Actions for Send client proposal"].tap()
        app.buttons["Quick edit"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Save"].waitForExistence(timeout: 5))
        snapshot("Quick edit")
        app.buttons["Cancel"].tap()
        complete.tap()
        XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 4))
        snapshot("Undo")
        app.buttons["Undo"].tap()
        XCTAssertTrue(complete.waitForExistence(timeout: 4))
    }

    func testCreateEditAndPersist() {
        let original = "Draft talk"
        create(original)
        app.buttons["openTask \(original)"].tap()
        XCTAssertTrue(titleField.waitForExistence(timeout: 5))
        // A triple tap can select only the first word on iOS 27.
        titleField.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        titleField.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: original.count))
        titleField.typeText("Rehearse keynote")
        app.buttons["save"].tap()
        relaunch()
        XCTAssertTrue(app.buttons["openTask Rehearse keynote"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["openTask \(original)"].exists)
    }

    func testCompleteAndReopenAfterRelaunch() {
        create("Review budget")
        app.buttons["Complete Review budget"].tap()
        XCTAssertTrue(app.buttons["openTask Review budget"].waitForNonExistence(timeout: 5))
        relaunch()
        let all = app.buttons["viewAllTasks"]
        XCTAssertTrue(all.waitForExistence(timeout: 8))
        all.tap()
        app.buttons["completedTasks"].firstMatch.tap()
        let reopen = app.buttons["Reopen Review budget"]
        XCTAssertTrue(reopen.waitForExistence(timeout: 5))
        reopen.tap()
        XCTAssertTrue(app.buttons["Complete Review budget"].waitForExistence(timeout: 5))
    }

    func testCapturePersistsAcrossRelaunch() {
        saveDraft("Hold the retreat idea")
        XCTAssertTrue(app.buttons["Today"].firstMatch.isSelected)
        relaunch()
        openInbox()
        XCTAssertTrue(app.buttons["captureRow Hold the retreat idea"].waitForExistence(timeout: 8))
    }

    func testDailyPlanSchedulesAndSurvivesRelaunch() {
        XCTAssertTrue(app.buttons["previewPlan"].waitForExistence(timeout: 30))
        app.buttons["previewPlan"].tap()
        XCTAssertTrue(app.buttons["savePlan"].waitForExistence(timeout: 8))
        app.buttons["savePlan"].tap()
        XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 5))
        relaunch()
        XCTAssertTrue(app.buttons["previewPlan"].waitForExistence(timeout: 30))
        app.buttons["previewPlan"].tap()
        XCTAssertTrue(app.buttons["savePlan"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Send client proposal"].exists)
    }

    func testPlannerConflict() {
        let split = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Split across")).firstMatch
        XCTAssertTrue(split.waitForExistence(timeout: 30))
        split.tap()
        XCTAssertTrue(app.buttons["savePlan"].waitForExistence(timeout: 8))
        app.buttons["savePlan"].tap()
        XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 5))
        app.buttons["Undo"].tap()
    }

    func testStarterPagesOfferEditableDrafts() {
        let tabs = app.tabBars.buttons
        XCTAssertTrue(tabs["Workspace"].waitForExistence(timeout: 40))
        tabs["Workspace"].tap()
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Prepare a portfolio")).firstMatch.tap()
        let project = app.textFields["projectTitle"]
        XCTAssertTrue(project.waitForExistence(timeout: 10))
        XCTAssertEqual(project.value as? String, "Prepare a portfolio")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Create a project"].waitForExistence(timeout: 10))
        chooseCreate("Note")
        XCTAssertTrue(app.textFields["captureText"].waitForExistence(timeout: 10))
        app.buttons["Cancel"].tap()
        tabs["Review"].tap()
        app.buttons["reviewPlan"].tap()
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Use this time")).firstMatch.tap()
        let block = app.textFields["Block title"]
        XCTAssertTrue(block.waitForExistence(timeout: 10))
        XCTAssertEqual(block.value as? String, "Focus time")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Schedule time"].waitForExistence(timeout: 10))
    }

    func testFirstStepsComplete() {
        let guide = app.buttons["firstSteps"]
        XCTAssertTrue(guide.waitForExistence(timeout: 30))
        XCTAssertTrue(guide.label.contains("4 of 5"))
        guide.tap()
        app.buttons["Complete a task"].tap()
        app.buttons["Complete Draft launch notes"].tap()
        XCTAssertTrue(app.buttons["Reopen Draft launch notes"].exists || !app.buttons["Complete Draft launch notes"].exists)
        relaunch()
        XCTAssertTrue(app.buttons["newTask"].waitForExistence(timeout: 15))
        XCTAssertFalse(guide.exists)
    }

    func testFirstStepsSaveAndDismiss() {
        let guide = app.buttons["firstSteps"]
        XCTAssertTrue(guide.waitForExistence(timeout: 30))
        XCTAssertTrue(guide.label.contains("0 of 5"))
        app.buttons["newTask"].tap()
        XCTAssertTrue(titleField.waitForExistence(timeout: 8))
        titleField.tap()
        titleField.typeText("Write release notes")
        app.buttons["save"].tap()
        XCTAssertTrue(guide.waitForExistence(timeout: 10))
        XCTAssertTrue(guide.label.contains("1 of 5"))
        relaunch()
        XCTAssertTrue(guide.waitForExistence(timeout: 15))
        XCTAssertTrue(guide.label.contains("1 of 5"))
        app.buttons["First steps options"].tap()
        app.buttons["Dismiss first steps"].tap()
        XCTAssertTrue(guide.waitForNonExistence(timeout: 5))
        relaunch()
        XCTAssertTrue(app.buttons["todayMore"].waitForExistence(timeout: 15))
        XCTAssertFalse(guide.exists)
    }

    func testOnboardingLight() { completeOnboarding() }
    func testOnboardingDark() { completeOnboarding() }

    private func completeOnboarding() {
        let mode = name.contains("Dark") ? "Dark" : "Light"
        let start = app.buttons["onboardingStart"]
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        snapshot(mode + "1")
        start.tap()
        let field = app.textFields["onboardingName"]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.tap()
        field.typeText("Irvens\n")
        let next = app.buttons["onboardingNext"]
        for step in 2...5 {
            XCTAssertTrue(next.waitForExistence(timeout: 8))
            snapshot(mode + String(step))
            next.tap()
        }
        let open = app.buttons["onboardingEmpty"]
        XCTAssertTrue(open.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["All set, Irvens."].exists)
        snapshot(mode + "6")
        open.tap()
        XCTAssertTrue(app.buttons["newTask"].waitForExistence(timeout: 10))
        relaunch()
        XCTAssertTrue(app.buttons["newTask"].waitForExistence(timeout: 10))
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
        let picker = app.segmentedControls
        picker.buttons["Week"].tap()
        XCTAssertTrue(picker.buttons["Week"].isSelected)
        picker.buttons["Timeline"].tap()
        XCTAssertTrue(picker.buttons["Timeline"].isSelected)
        snapshot("Timeline")
        picker.buttons["Day"].tap()
        app.tabBars.buttons["Review"].tap()
        XCTAssertTrue(app.staticTexts["What did I accomplish?"].waitForExistence(timeout: 8))
        snapshot("Empty review")
        app.buttons["Previous week"].tap()
        XCTAssertTrue(app.staticTexts["No tasks completed that week"].waitForExistence(timeout: 5))
        app.buttons["This week"].tap()
        XCTAssertTrue(app.buttons["reviewPlan"].waitForExistence(timeout: 5))
        app.buttons["reviewPlan"].tap()
        XCTAssertTrue(app.buttons["planMenu"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Review"].tap()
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
        chooseCreate("Idea")
        XCTAssertTrue(app.textFields["captureText"].waitForExistence(timeout: 5))
    }

    func testWorkspaceProgressAndReview() {
        openSettings()
        let load = app.buttons["loadExamples"]
        for _ in 0..<3 {
            if load.waitForExistence(timeout: 3) && load.isHittable { break }
            app.swipeUp()
        }
        load.tap()
        app.buttons["Load"].tap()
        app.buttons["Done"].tap()
        app.tabBars.buttons["Workspace"].tap()
        let project = app.buttons["openModule projects"]
        XCTAssertTrue(project.waitForExistence(timeout: 8))
        XCTAssertTrue(project.label.contains("1 of 3 milestones"), project.label)
        app.buttons["pinProject"].tap()
        app.buttons["pinChoice Leadership summit"].tap()
        let card = app.buttons["featuredProject"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(card.label.contains("Finish slides"), card.label)
        snapshot("Workspace pinned")
        relaunch()
        XCTAssertTrue(app.tabBars.buttons["Workspace"].waitForExistence(timeout: 45))
        app.tabBars.buttons["Workspace"].tap()
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        card.tap()
        XCTAssertTrue(app.buttons["projectMenu"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["workspaceMenu"].waitForExistence(timeout: 5))
        app.buttons["workspaceMenu"].tap()
        app.buttons["unpinProject"].tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 5))
        XCTAssertTrue(project.exists)
        snapshot("Workspace list")
        app.tabBars.buttons["Plan"].tap()
        XCTAssertTrue(app.buttons["planMenu"].waitForExistence(timeout: 5))
        snapshot("Plan")
        app.tabBars.buttons["Review"].tap()
        XCTAssertTrue(app.staticTexts["What did I accomplish?"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["reviewPlan"].exists)
        snapshot("Review")
        app.buttons["reviewDay 0"].tap()
        XCTAssertTrue(app.staticTexts["reviewDay"].waitForExistence(timeout: 8))
        snapshot("Selected day")
        app.buttons["All week"].tap()
        XCTAssertTrue(app.staticTexts["reviewDay"].waitForNonExistence(timeout: 5))
    }

    func testWorkspaceModuleSettingsPersist() {
        let menu = app.buttons["workspaceMenu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 30))
        snapshot("Workspace empty")
        app.buttons["workspaceMenu"].tap()
        app.buttons["workspaceSettings"].tap()
        let goals = app.buttons["modulePlacement goals"]
        XCTAssertTrue(goals.waitForExistence(timeout: 8))
        snapshot("Workspace settings")
        goals.tap()
        app.buttons["Hidden"].tap()
        XCTAssertEqual(goals.value as? String, "Hidden")
        let projects = app.buttons["modulePlacement projects"]
        projects.tap()
        app.buttons["Pinned"].tap()
        XCTAssertEqual(projects.value as? String, "Pinned")
        snapshot("Workspace placements")
        app.launchArguments = ["-appearance", "2"]
        relaunch()
        XCTAssertTrue(menu.waitForExistence(timeout: 30))
        menu.tap()
        app.buttons["workspaceSettings"].tap()
        XCTAssertTrue(projects.waitForExistence(timeout: 8))
        XCTAssertEqual(projects.value as? String, "Pinned")
        XCTAssertEqual(goals.value as? String, "Hidden")
        snapshot("Workspace saved")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        guard app.tabBars.buttons["Today"].exists else { return }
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
        XCTAssertTrue(app.buttons["newWorkspace"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["addSermonStudio"].exists)
        relaunch()
        app.tabBars.buttons["Workspace"].tap()
        app.buttons["openModule training"].tap()
        XCTAssertTrue(app.staticTexts["Back day"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["openModule sermon"].exists)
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
        openSettings()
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
        openSettings()
        XCTAssertTrue(app.buttons["Availability"].waitForExistence(timeout: 8))
        app.buttons["Availability"].tap()
        let saved = app.switches["restSaturday"]
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        XCTAssertEqual(saved.value as? String, "1")
    }

    func testCreateMenuAndCancel() {
        let add = app.buttons["Create"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 45))
        add.tap()
        for kind in ["Task","Reminder","Note","Idea","Project","Workout"] {
            XCTAssertTrue(app.buttons["create" + kind].waitForExistence(timeout: 6))
        }
        app.buttons["createNote"].tap()
        XCTAssertTrue(app.textFields["captureText"].waitForExistence(timeout: 10))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Today"].firstMatch.isSelected)
    }

    func testCaptureConvertsToTaskAndPersists() {
        saveDraft("Call the printer")
        openInbox()
        app.buttons["captureRow Call the printer"].tap()
        app.buttons["Make task"].tap()
        app.buttons["save"].tap()
        assertSingleCapturedTask("Call the printer")
    }

    private func assertSingleCapturedTask(_ query: String) {
        relaunch()
        app.buttons["search"].tap()
        let field = app.textFields["searchField"]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.tap()
        field.typeText(query)
        let hits = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'searchHit task-'"))
        XCTAssertTrue(hits.firstMatch.waitForExistence(timeout: 8))
        XCTAssertEqual(hits.count, 1)
        XCTAssertTrue(hits.firstMatch.label.contains(query))
        snapshot("Single task \(query)")
    }

    func testDatedReminderConvertsToOneTask() {
        saveDraft("Curlew", kind: "Reminder")
        openInbox()
        app.buttons["captureRow Curlew"].tap()
        app.buttons["Move"].tap()
        app.buttons["Convert to task"].tap()
        confirmIfNotificationsDenied()
        assertSingleCapturedTask("Curlew")
    }

    func testDatedCaptureMakeTaskAfterRelaunch() {
        saveDraft("Send estimate", kind: "Reminder")
        relaunch()
        openInbox()
        let row = app.buttons["captureRow Send estimate"]
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        if !row.isHittable { app.swipeUp() }
        row.tap()
        app.buttons["Make task"].tap()
        XCTAssertTrue(app.navigationBars["Edit task"].waitForExistence(timeout: 8))
        snapshot("Linked deadline")
        XCTAssertTrue(app.switches["Remind at deadline"].exists)
        app.buttons["save"].tap()
        confirmIfNotificationsDenied()
        XCTAssertTrue(app.segmentedControls.buttons["Unsorted (0)"].waitForExistence(timeout: 8))
        assertSingleCapturedTask("Send estimate")
    }

    func testSettingsCalendarAndDemonstrationData() {
        create("My real task")
        openSettings()
        app.buttons["integrations"].tap()
        XCTAssertTrue(app.buttons["calendarConnect"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["healthStatus"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["0 steps"].exists)
        XCTAssertFalse(app.buttons["People"].exists)
        XCTAssertFalse(app.buttons["Money"].exists)
        app.navigationBars["Integrations"].buttons.firstMatch.tap()
        let load = app.buttons["loadExamples"]
        for _ in 0..<3 {
            if load.waitForExistence(timeout: 3) && load.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(load.waitForExistence(timeout: 5))
        load.tap()
        app.buttons["Load"].tap()
        app.buttons["Done"].tap()
        XCTAssertTrue(app.staticTexts["Send the client proposal"].waitForExistence(timeout: 8))
        openSettings()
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

    func testSearchOpensTheMatchingRecord() {
        create("Find the spare key")
        XCTAssertFalse(app.staticTexts["Also today"].exists)
        app.buttons["search"].tap()
        let field = app.textFields["searchField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("spare")
        let hit = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "searchHit task-")).firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: 5))
        hit.tap()
        XCTAssertTrue(titleField.waitForExistence(timeout: 5))
    }

    func testFolderEntryAppearsOnTodayAndSurvivesRelaunch() {
        app.tabBars.buttons["Workspace"].tap()
        app.buttons["Add"].tap()
        app.buttons["newWorkspace"].tap()
        let name = app.textFields["workspaceName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Bills")
        dismissKeyboard()
        let share = app.switches["showOnToday"]
        XCTAssertTrue(share.waitForExistence(timeout: 5))
        turnOn(share)
        app.buttons["save"].tap()
        let folder = app.buttons["openWorkspace Bills"]
        XCTAssertTrue(folder.waitForExistence(timeout: 5))
        folder.tap()
        app.buttons["newEntry"].tap()
        let title = app.textFields["entryTitle"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText("Rent")
        dismissKeyboard()
        let pin = app.switches["entryPin"]
        XCTAssertTrue(pin.waitForExistence(timeout: 5))
        turnOn(pin)
        app.buttons["save"].tap()
        app.navigationBars["Bills"].buttons.firstMatch.tap()
        app.buttons["workspaceSearch"].tap()
        let field = app.textFields["searchField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Rent")
        let hit = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "searchHit entry-")).firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: 5))
        hit.tap()
        XCTAssertTrue(app.textFields["entryTitle"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Today"].tap()
        XCTAssertTrue(app.staticTexts["Also today"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Rent"].exists)
        relaunch()
        XCTAssertTrue(app.staticTexts["Rent"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Also today"].exists)
    }

    func testHealthLateRunAndSleep() {
        XCTAssertTrue(app.buttons["todayMore"].waitForExistence(timeout: 30))
        openSettings()
        app.buttons["integrations"].tap()
        let sleep = app.descendants(matching: .any)["health.sleep"].firstMatch
        XCTAssertTrue(sleep.waitForExistence(timeout: 10))
        if !sleep.isHittable { app.swipeUp() }
        snapshot("Overnight sleep")
        app.navigationBars["Integrations"].buttons.firstMatch.tap()
        app.buttons["Done"].tap()
        app.tabBars.buttons["Workspace"].tap()
        let training = app.buttons["openModule training"]
        XCTAssertTrue(training.waitForExistence(timeout: 10))
        training.tap()
        app.buttons["trainingHealth"].tap()
        let match = app.buttons["match sample-run"]
        XCTAssertTrue(match.waitForExistence(timeout: 10))
        snapshot("Five minutes late")
        match.tap()
        app.buttons["Match to Running"].tap()
        XCTAssertTrue(app.staticTexts["Matched to Running"].waitForExistence(timeout: 8))
        snapshot("Matched workout")
    }

    func testHealthWeeklyHistory() {
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Apple Health workouts")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 45))
        snapshot("Health this week")
        for _ in 0..<4 { app.buttons["Previous week"].tap() }
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["No activity recorded"].exists)
        snapshot("Health four weeks ago")
        app.buttons["Next week"].tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 8))
        app.buttons["This week"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 8))
    }

    func testIntegrationConfirmation() {
        let plan = app.tabBars.buttons["Plan"]
        XCTAssertTrue(plan.waitForExistence(timeout: 45))
        snapshot("Today with samples")
        plan.tap()
        let meeting = app.staticTexts["Preview meeting"].firstMatch
        XCTAssertTrue(meeting.waitForExistence(timeout: 12))
        snapshot("Calendar in Plan")
        meeting.tap()
        let update = app.buttons["Update"].firstMatch
        XCTAssertTrue(update.waitForExistence(timeout: 10))
        update.tap()
        XCTAssertTrue(app.buttons["Update the calendar event"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Only this occurrence will change."].exists)
        snapshot("Confirm one occurrence")
    }

    func testCalendarHideAllPersistsUntilOneIsEnabled() {
        app.launchEnvironment["COMMAND_CALENDAR_SAMPLE"] = "1"
        relaunch()
        let plan = app.tabBars.buttons["Plan"]
        let work = app.staticTexts["Preview meeting"]
        let home = app.staticTexts["Home dinner"]
        func openCalendars() {
            app.buttons["planMenu"].tap()
            app.buttons["planCalendar"].tap()
            XCTAssertTrue(app.navigationBars["Apple Calendar"].waitForExistence(timeout: 5))
        }
        func toggleCalendar(_ id: String, on: Bool) {
            let toggle = app.switches["calendar.preview-\(id)"]
            XCTAssertTrue(toggle.waitForExistence(timeout: 5))
            let control = toggle.switches.firstMatch
            (control.exists ? control : toggle).press(forDuration: 0.18)
            let busy = app.switches["busy.preview-\(id)"]
            let changed = on ? busy.waitForExistence(timeout: 5) : busy.waitForNonExistence(timeout: 5)
            if !changed { snapshot("Calendar switch \(id)") }
            XCTAssertTrue(changed, "Expected \(id) calendar visibility to be \(on)")
        }
        func assertHidden() {
            XCTAssertTrue(app.staticTexts["Nothing scheduled."].waitForExistence(timeout: 8))
            XCTAssertFalse(work.exists)
            XCTAssertFalse(home.exists)
        }

        plan.tap()
        XCTAssertTrue(work.waitForExistence(timeout: 8))
        XCTAssertTrue(home.exists)
        openCalendars()
        toggleCalendar("home", on: false)
        toggleCalendar("work", on: false)
        snapshot("All calendars hidden")
        app.buttons["Done"].tap()
        assertHidden()

        relaunch()
        plan.tap()
        assertHidden()
        snapshot("Plan after relaunch")
        openCalendars()
        XCTAssertTrue(app.switches["calendar.preview-home"].exists)
        toggleCalendar("work", on: true)
        app.buttons["Done"].tap()
        XCTAssertTrue(work.waitForExistence(timeout: 8))
        XCTAssertFalse(home.exists)
        snapshot("Only Work visible")
    }

    func testCalendarSelectionAndBusyPrivacy() {
        app.launchEnvironment["COMMAND_CALENDAR_SAMPLE"] = "1"
        relaunch()
        app.tabBars.buttons["Plan"].tap()
        XCTAssertTrue(app.staticTexts["Preview meeting"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Home dinner"].exists)
        app.buttons["planMenu"].tap()
        app.buttons["planCalendar"].tap()
        XCTAssertTrue(app.navigationBars["Apple Calendar"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.switches["calendar.preview-home"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.switches["busy.preview-work"].exists)
        XCTAssertFalse(app.staticTexts["healthStatus"].exists)
        XCTAssertFalse(app.buttons["healthConnect"].exists)
        app.buttons["Done"].tap()
        app.tabBars.buttons["Today"].tap()
        openSettings()
        app.buttons["integrations"].tap()
        let home = app.switches["calendar.preview-home"]
        XCTAssertTrue(home.waitForExistence(timeout: 5))
        XCTAssertTrue(app.switches["calendar.preview-work"].exists)
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        let busy = app.switches["busy.preview-work"]
        XCTAssertTrue(busy.waitForExistence(timeout: 5))
        busy.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        app.navigationBars["Integrations"].buttons.firstMatch.tap()
        app.buttons["Done"].tap()
        app.tabBars.buttons["Plan"].tap()
        XCTAssertTrue(app.staticTexts["Busy"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["Preview meeting"].exists)
        XCTAssertFalse(app.staticTexts["Home dinner"].exists)
    }

    func testHealthSampleReachesTodayTrainingAndReview() {
        app.launchEnvironment["COMMAND_HEALTH_SAMPLE"] = "1"
        relaunch()
        XCTAssertTrue(app.staticTexts["Also today"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Running"].exists)
        XCTAssertFalse(app.staticTexts["0 steps"].exists)
        XCTAssertFalse(app.staticTexts["healthToday"].exists)
        openSettings()
        app.buttons["integrations"].tap()
        let steps = app.descendants(matching: .any)["health.steps"]
        XCTAssertTrue(steps.waitForExistence(timeout: 5))
        XCTAssertTrue(steps.label.contains("1234") || steps.label.contains("1,234") || steps.label.contains("1.234"))
        XCTAssertFalse(app.staticTexts["Resting heart rate"].exists)
        let status = app.staticTexts["healthStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertFalse(status.label.localizedLowercase.contains("granted"))
        let note = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Limiqo refreshes data from Apple Health when you open the app.")).firstMatch
        for _ in 0..<3 where !note.exists { app.swipeUp() }
        XCTAssertTrue(note.waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "SDK")).firstMatch.exists)
        app.navigationBars["Integrations"].buttons.firstMatch.tap()
        app.buttons["Done"].tap()
        app.tabBars.buttons["Workspace"].tap()
        let training = app.buttons["openModule training"]
        XCTAssertTrue(training.waitForExistence(timeout: 8))
        training.tap()
        XCTAssertTrue(app.buttons["trainingHealth"].waitForExistence(timeout: 5))
        app.buttons["newProgram"].tap()
        let name = app.textFields["programTitle"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Running")
        dismissKeyboard()
        for day in ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"] {
            let toggle = app.switches[day]
            if !toggle.exists { app.swipeUp() }
            if toggle.exists { turnOn(toggle) }
        }
        app.buttons["save"].tap()
        app.buttons["trainingHealth"].tap()
        let match = app.buttons["match sample-run"]
        XCTAssertTrue(match.waitForExistence(timeout: 8))
        match.tap()
        app.buttons["Match to Running"].tap()
        XCTAssertTrue(app.staticTexts["Matched to Running"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Review"].tap()
        let recorded = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Apple Health workouts")).firstMatch
        for _ in 0..<3 where !recorded.exists { app.swipeUp() }
        XCTAssertTrue(recorded.waitForExistence(timeout: 8))
    }
}

extension CommandUITests {
    func testIntegrationStatusLight() { verifyConnections("Light") }
    func testIntegrationStatusDark() { verifyConnections("Dark") }

    private func verifyConnections(_ mode: String) {
        XCTAssertTrue(app.buttons["todayMore"].waitForExistence(timeout: 45))
        openSettings()
        app.buttons["integrations"].tap()
        let calendar = app.staticTexts["calendarStatus"]
        let health = app.staticTexts["healthStatus"]
        XCTAssertTrue(calendar.waitForExistence(timeout: 12))
        XCTAssertEqual(calendar.label, "2 of 2 calendars shown")
        app.buttons["calendarRefresh"].tap()
        let refreshed = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Refreshed at'"))
        XCTAssertTrue(refreshed.firstMatch.waitForExistence(timeout: 8))
        snapshot("Calendar " + mode)
        for id in ["home", "work"] {
            let toggle = app.switches["calendar.preview-" + id]
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
            XCTAssertTrue(app.switches["busy.preview-" + id].waitForNonExistence(timeout: 6))
        }
        XCTAssertEqual(calendar.label, "All calendars hidden")
        snapshot("Hidden " + mode)
        app.buttons["calendarDisconnect"].tap()
        app.buttons["Disconnect"].firstMatch.tap()
        XCTAssertTrue(app.buttons["calendarConnect"].waitForExistence(timeout: 8))
        XCTAssertEqual(calendar.label, "Not connected")
        XCTAssertEqual(health.label, "Readings available")
        app.buttons["healthRefresh"].tap()
        XCTAssertTrue(refreshed.firstMatch.waitForExistence(timeout: 8))
        snapshot("Health " + mode)
        app.buttons["healthDisconnect"].tap()
        app.buttons["Disconnect"].firstMatch.tap()
        XCTAssertTrue(app.buttons["healthConnect"].waitForExistence(timeout: 8))
        XCTAssertEqual(health.label, "Not connected")
        XCTAssertFalse(app.descendants(matching: .any)["health.steps"].exists)
        snapshot("Disconnected " + mode)
        app.buttons["healthConnect"].tap()
        XCTAssertTrue(app.buttons["healthRefresh"].waitForExistence(timeout: 8))
        app.buttons["calendarConnect"].tap()
        XCTAssertTrue(app.buttons["calendarRefresh"].waitForExistence(timeout: 8))
        XCTAssertEqual(calendar.label, "All calendars hidden")
    }
}

extension CommandUITests {
    func testFreestyleAndPastWorkout() {
        let tab = app.tabBars.buttons["Workspace"]
        XCTAssertTrue(tab.waitForExistence(timeout: 45))
        tab.tap()
        app.buttons["openModule training"].tap()
        app.buttons["startWorkout"].tap()
        app.buttons["Start without a routine"].tap()
        app.buttons["addExercise"].tap()
        snapshot("Exercise library")
        app.textFields["exerciseName"].tap()
        app.textFields["exerciseName"].typeText("Press")
        app.buttons["confirmExercise"].tap()
        app.buttons["Set 1 done"].tap()
        XCTAssertTrue(app.buttons["Skip"].waitForExistence(timeout: 5))
        snapshot("Rest timer")
        app.buttons["+15s"].tap()
        app.buttons["Skip"].tap()
        app.buttons["Minimize"].tap()
        app.buttons["startWorkout"].tap()
        app.buttons["finishSession"].tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 8))
        snapshot("Workout summary")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.staticTexts["Freestyle"].waitForExistence(timeout: 6))
        app.buttons["Log past workout"].tap()
        app.buttons["finishSession"].tap()
        XCTAssertTrue(app.buttons["Log past workout"].waitForExistence(timeout: 8))
        app.swipeUp()
        XCTAssertTrue(app.staticTexts["Workout"].waitForExistence(timeout: 6))
    }
}

extension CommandUITests {
    func testTrainingCalendarAndExerciseSelection() {
        let tab = app.tabBars.buttons["Workspace"]
        XCTAssertTrue(tab.waitForExistence(timeout: 45))
        tab.tap()
        app.buttons["openModule training"].tap()
        app.buttons["Workout calendar"].tap()
        XCTAssertTrue(app.buttons["Log workout"].waitForExistence(timeout: 6))
        snapshot("Workout calendar")
        app.buttons["Log workout"].tap()
        app.buttons["addExercise"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Bench press")).firstMatch.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Incline press")).firstMatch.tap()
        app.buttons["Add (2)"].tap()
        XCTAssertTrue(app.staticTexts["Bench press"].waitForExistence(timeout: 6))
        app.swipeUp()
        XCTAssertTrue(app.staticTexts["Incline press"].waitForExistence(timeout: 6))
        app.buttons["finishSession"].tap()
        XCTAssertTrue(app.staticTexts["Workout"].waitForExistence(timeout: 6))
    }
}

extension CommandUITests {
    func testProjectBoardMoveUnblocksAndPersists() {
        let action = app.buttons["Move Approve final copy"]
        XCTAssertTrue(action.waitForExistence(timeout: 20))
        action.tap()
        app.buttons["Move to Done"].tap()
        let publish = app.buttons["Move Publish site"]
        XCTAssertTrue(publish.waitForExistence(timeout: 6))
        publish.tap()
        app.buttons["Move to In progress"].tap()
        XCTAssertTrue(app.staticTexts["To do  0"].waitForExistence(timeout: 5))
        relaunch()
        XCTAssertTrue(app.staticTexts["To do  0"].waitForExistence(timeout: 15))
        XCTAssertTrue(publish.exists)
    }

    func testProjectPlanSuggestionPersists() {
        let add = app.buttons["Add to Plan"]
        XCTAssertTrue(add.waitForExistence(timeout: 20))
        if !add.isHittable { app.swipeUp() }
        add.tap()
        let empty = app.staticTexts["No unscheduled tasks are ready. Check dependencies, status and backlog."]
        XCTAssertTrue(empty.waitForExistence(timeout: 6))
        relaunch()
        XCTAssertTrue(empty.waitForExistence(timeout: 15))
    }
}

extension CommandUITests {
    func testTrainingOverviewScroll() {
        app.terminate()
        app.launchEnvironment["COMMAND_STARTER_TAB"] = "1"
        app.launchEnvironment["COMMAND_TRAINING"] = "Training"
        app.launch()
        let start = app.buttons["startWorkout"]
        XCTAssertTrue(start.waitForExistence(timeout: 35))
        let point = start.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        point.press(forDuration: 0.1, thenDragTo: point.withOffset(CGVector(dx: 0, dy: -200)))
        snapshot("Training scrolled")
        XCTAssertTrue(app.buttons["Workout calendar"].waitForExistence(timeout: 8))
    }
}

extension CommandUITests {
    func testCreateRoutesFromWorkspace() {
        let workspace = app.tabBars.buttons["Workspace"]
        XCTAssertTrue(workspace.waitForExistence(timeout: 45))
        workspace.tap()
        for (kind, title) in [("Task", "New task"), ("Project", "New project"),
                              ("Reminder", "New reminder"), ("Workout", "Log past workout")] {
            chooseCreate(kind)
            let bar = app.navigationBars[title]
            XCTAssertTrue(bar.waitForExistence(timeout: 12))
            app.buttons["Cancel"].firstMatch.tap()
            XCTAssertTrue(bar.waitForNonExistence(timeout: 10))
            XCTAssertTrue(workspace.isSelected)
        }
    }
}

extension CommandUITests {
    func testCreateKeepsCurrentDestination() {
        let add = app.buttons["Create"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 45))
        for name in ["Today", "Workspace", "Plan", "Review", "Today"] {
            let tab = app.buttons[name].firstMatch
            if !tab.isSelected { tab.tap() }
            XCTAssertTrue(tab.wait(for: \.isSelected, toEqual: true, timeout: 8))
            add.tap()
            let close = app.buttons["Close"].firstMatch
            XCTAssertTrue(close.waitForExistence(timeout: 6))
            close.tap()
            XCTAssertTrue(close.waitForNonExistence(timeout: 6))
            XCTAssertTrue(tab.isSelected)
        }
    }
}

extension CommandUITests {
    func testReliabilityInboxLight() { verifyInboxAlerts() }
    func testReliabilityInboxDark() { verifyInboxAlerts() }
    func testReliabilityWeeklyLight() { verifyWeeklySchedule() }
    func testReliabilityWeeklyDark() { verifyWeeklySchedule() }

    private func evidence(_ screen: String) {
        Thread.sleep(forTimeInterval: 0.6)
        snapshot((name.contains("Dark") ? "Dark-" : "Light-") + screen)
        // Give DeviceHub time to capture the active display on multi-display devices.
        if app.frame.width > 450 { Thread.sleep(forTimeInterval: 2) }
    }

    private func verifyInboxAlerts() {
        func organize() {
            let inbox = app.buttons["workspaceInbox"].firstMatch
            XCTAssertTrue(inbox.waitForExistence(timeout: 45))
            inbox.tap()
            let item = app.buttons["captureRow Open the keynote with a story"].firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 10))
            item.tap()
            app.buttons["Move"].firstMatch.tap()
        }
        organize()
        let toggle = app.switches["Schedule"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        XCTAssertEqual(toggle.value as? String, "0")
        turnOn(toggle)
        app.buttons["Keep in inbox"].tap()
        XCTAssertTrue(toggle.waitForNonExistence(timeout: 8))
        relaunch()
        organize()
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        XCTAssertEqual(toggle.value as? String, "1")
        evidence("Inbox")
        app.buttons["Convert to reminder"].tap()
        let alert = app.alerts["Notifications are off"].firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 8))
        XCTAssertTrue(alert.buttons["Open Settings"].exists)
        evidence("Permission")
        alert.buttons["Cancel"].tap()
        XCTAssertEqual(toggle.value as? String, "1")
        app.buttons["Convert to reminder"].tap()
        alert.buttons["Save anyway"].tap()
        XCTAssertTrue(app.segmentedControls.buttons["Unsorted (3)"].waitForExistence(timeout: 8))
        chooseCreate("Reminder")
        let field = app.textFields["captureText"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("Call the venue")
        app.buttons["captureSend"].tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 8))
        evidence("Reminder")
        alert.buttons["Save anyway"].tap()
        XCTAssertTrue(app.buttons["captureRow Call the venue"].waitForExistence(timeout: 8))
    }

    private func verifyWeeklySchedule() {
        let routines = app.buttons["openModule routines"].firstMatch
        XCTAssertTrue(routines.waitForExistence(timeout: 45))
        routines.tap()
        app.buttons["New routine"].firstMatch.tap()
        let field = app.textFields["Routine name"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.tap()
        field.typeText("Weekly reset")
        app.buttons["Repeats, Daily"].firstMatch.tap()
        app.buttons["Weekly"].firstMatch.tap()
        let save = app.buttons["save"].firstMatch
        XCTAssertTrue(save.exists)
        XCTAssertFalse(save.isEnabled)
        let day = Calendar.current.component(.weekday, from: Date()) == 2 ? "Tuesday" : "Monday"
        let weekday = app.switches[day].firstMatch
        XCTAssertTrue(weekday.waitForExistence(timeout: 8))
        evidence("Validation")
        turnOn(weekday)
        XCTAssertTrue(save.isEnabled)
        save.tap()
        let edit = app.buttons["editRoutine Weekly reset"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 10))
        relaunch()
        XCTAssertTrue(routines.waitForExistence(timeout: 45))
        routines.tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 10))
        evidence("Routines")
        edit.tap()
        XCTAssertTrue(weekday.waitForExistence(timeout: 8))
        XCTAssertEqual(weekday.value as? String, "1")
        XCTAssertEqual(field.value as? String, "Weekly reset")
    }
}

extension CommandUITests {
    func testReliabilityArchiveSchedule() {
        let inbox = app.buttons["workspaceInbox"].firstMatch
        XCTAssertTrue(inbox.waitForExistence(timeout: 45))
        inbox.tap()
        let item = app.buttons["captureRow Open the keynote with a story"].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 10))
        item.tap()
        app.buttons["Move"].firstMatch.tap()
        let toggle = app.switches["Schedule"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 8))
        turnOn(toggle)
        let archive = app.buttons["Archive"].firstMatch
        if !archive.isHittable { app.buttons["Keep in inbox"].firstMatch.swipeUp() }
        XCTAssertTrue(archive.isHittable)
        archive.tap()
        XCTAssertTrue(toggle.waitForNonExistence(timeout: 8))
        app.segmentedControls.buttons["Archived (3)"].tap()
        item.tap()
        app.buttons["Restore"].firstMatch.tap()
        app.segmentedControls.buttons["Unsorted (4)"].tap()
        item.tap()
        app.buttons["Move"].firstMatch.tap()
        XCTAssertTrue(toggle.waitForExistence(timeout: 8))
        XCTAssertEqual(toggle.value as? String, "1")
    }
}

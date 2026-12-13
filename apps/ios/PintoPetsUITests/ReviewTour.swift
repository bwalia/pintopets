import XCTest

/// The App Review walkthrough (Guideline 2.1), filmed by scripts/record-review-tour.sh:
/// launch, sign up (with the emailed code), post as the new member, sign out,
/// sign in as the demo account, pets / photos / weight / reminders, report and
/// block the new member's post, Blocked people, sign out, sign back in as the
/// new member and delete that account.
///
/// Needs (TEST_RUNNER_ prefix from xcodebuild):
///   PP_NEW_EMAIL, PP_NEW_PASSWORD   a throwaway inbox (mail.tm) and its password
///   PP_MAILTM_TOKEN                 bearer token for that inbox, to read the code
///   PP_DEMO_EMAIL, PP_DEMO_PASSWORD the App Review demo account
final class ReviewTour: XCTestCase {
    private let app = XCUIApplication()
    private let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
    private let webSheet = XCUIApplication(bundleIdentifier: "com.apple.SafariViewService")
    private var env: [String: String] { ProcessInfo.processInfo.environment }

    override func setUp() {
        continueAfterFailure = false
    }

    func testAppReviewWalkthrough() throws {
        let newEmail = try XCTUnwrap(env["PP_NEW_EMAIL"])
        let newPassword = try XCTUnwrap(env["PP_NEW_PASSWORD"])
        let demoEmail = try XCTUnwrap(env["PP_DEMO_EMAIL"])
        let demoPassword = try XCTUnwrap(env["PP_DEMO_PASSWORD"])
        let since = Date()

        // 1. Launch, signed out.
        app.launch()
        pause(3)

        // 2. Create an account.
        tab("Account")
        tapButton("Sign in or create an account")
        // The page focuses the email field a moment after loading and its
        // keyboard can cover the link, so retry until the sign-up form shows.
        pause(3)
        for _ in 0..<5 {
            tapWeb(link: "Create an account")
            if app.webViews.staticTexts["Create your account"].firstMatch.isHittableNow { break }
        }
        XCTAssertTrue(app.webViews.staticTexts["Create your account"].firstMatch.isHittableNow, "sign-up form didn't open")
        typeWeb(field: "Full name", "Robin Review")
        typeWeb(field: "Email", newEmail)
        typeWeb(field: "Password", newPassword, secure: true)
        tickTerms()
        pause(4) // the form rejects sign-ups filled in faster than a person could
        tapWeb(button: "Create account")
        let code = try waitForCode(since: since)
        typeWeb(field: "Code", code)
        tapWeb(button: "Verify")
        confirmAppSignIn()
        XCTAssertTrue(app.buttons["Sign out"].waitForExistence(timeout: 30), "new account didn't land in the app")
        pause(2)

        // 3. The new member starts a discussion (the post the demo account reports and blocks).
        tab("Community")
        pause(1.5)
        // iOS 26 labels the picker "Topic, Choose…", so match on the prefix.
        let topicPicker = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Topic'")).firstMatch
        // The first tap can land while the tab is still loading; retry until the sheet shows.
        for _ in 0..<4 {
            app.navigationBars.buttons["Start a discussion"].firstMatch.tap()
            if topicPicker.waitForExistence(timeout: 5) { break }
        }
        topicPicker.tap()
        app.buttons["Grooming and care"].firstMatch.waitTap(or: app.buttons.matching(NSPredicate(format: "label != 'Choose…'")).element(boundBy: 2))
        typeNative("Your question or topic", "Best way to keep a puppy's teeth clean?")
        typeNative("Details: age, what you've noticed, what you've tried", "Our 4 month old spaniel hates the toothbrush. What has worked for your dogs?")
        pause(1)
        app.navigationBars.buttons["Post"].tap()
        // Posting opens the new discussion; if the server refuses, the sheet stays up with an error.
        XCTAssertTrue(app.navigationBars["Discussion"].waitForExistence(timeout: 20),
                      "posting failed: \(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'went wrong'")).firstMatch.label)")
        pause(3)
        app.navigationBars["Discussion"].buttons.element(boundBy: 0).tap()
        pause(1)

        // 4. Sign out.
        signOut()

        // 5. Sign in with the demo account.
        tapButton("Sign in or create an account")
        typeWeb(field: "Email or username", demoEmail)
        typeWeb(field: "Password", demoPassword, secure: true)
        tapWeb(button: "Sign in")
        confirmAppSignIn()
        XCTAssertTrue(app.buttons["Sign out"].waitForExistence(timeout: 30), "demo sign-in didn't finish")
        pause(2)

        // 6. Pets, photos, weight, reminders.
        tab("My Pets")
        pause(2)
        // Row 0 is the Current/Archived/Remembered picker; the pets follow it.
        let firstPet = app.cells.element(boundBy: 1)
        XCTAssertTrue(firstPet.waitForExistence(timeout: 20), "demo account has no pets")
        XCTAssertTrue(app.activityIndicators.firstMatch.waitForNonExistence(timeout: 20))
        firstPet.tap()
        XCTAssertTrue(app.navigationBars.buttons["Edit"].waitForExistence(timeout: 15) || app.buttons["Add a weight"].exists,
                      "pet page didn't open")
        pause(2)
        app.swipeUp()
        pause(2)
        app.swipeDown()
        let addWeight = app.buttons["Add a weight"].firstMatch
        for _ in 0..<3 where addWeight.exists && !addWeight.isHittable { app.swipeUp() }
        if addWeight.waitForExistence(timeout: 5) && addWeight.isHittable {
            addWeight.tap()
            let weight = app.textFields["Weight"].firstMatch
            XCTAssertTrue(weight.waitForExistence(timeout: 10), "weight sheet didn't open")
            weight.tap()
            weight.typeText("12.4")
            pause(1)
            app.navigationBars.buttons["Save"].tap()
            XCTAssertTrue(weight.waitForNonExistence(timeout: 15), "weight didn't save")
            pause(2)
        }
        app.navigationBars.buttons.element(boundBy: 0).tap()
        pause(1)
        tab("Reminders")
        pause(3)

        // 7. Report and block the new member's post.
        tab("Community")
        // Leftovers from earlier runs can share the title; the newest is on top.
        let thread = app.staticTexts["Best way to keep a puppy's teeth clean?"].firstMatch
        XCTAssertTrue(thread.waitForExistence(timeout: 15))
        pause(1)
        thread.tap()
        // The discussion loads after it opens; Report shows once it has.
        let report = app.buttons["Report"].firstMatch
        XCTAssertTrue(report.waitForExistence(timeout: 30), "discussion didn't load")
        pause(2)
        report.tap()
        XCTAssertTrue(app.navigationBars["Report"].waitForExistence(timeout: 10), "report sheet didn't open")
        pause(1)
        app.buttons["Off topic"].firstMatch.waitTap(or: app.cells.element(boundBy: 1))
        pause(1)
        app.navigationBars["Report"].buttons["Send"].tap()
        XCTAssertTrue(app.staticTexts["Thank you. A moderator will take a look."].waitForExistence(timeout: 15))
        pause(2)
        app.navigationBars["Report"].buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Report"].waitForNonExistence(timeout: 10))
        pause(1)
        confirmDialog(row: app.buttons["Block"].firstMatch, button: "Block")
        // Blocking takes the post away: the app goes back to the Community list (and may
        // show "… is blocked" with OK first). Either way, wait until the discussion is gone.
        let ok = app.alerts.buttons["OK"].firstMatch
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline && app.navigationBars["Discussion"].exists {
            if ok.exists { pause(2); ok.tap() }
            pause(0.5)
        }
        if ok.exists { pause(2); ok.tap() }
        XCTAssertFalse(app.navigationBars["Discussion"].exists, "block didn't go through")
        pause(3) // back on the list, the post is gone
        tab("Account")
        let blocked = app.buttons["Blocked people"].firstMatch
        XCTAssertTrue(blocked.waitForExistence(timeout: 10))
        blocked.tap()
        // Listed under their community name (e.g. "Robin 8548"), each with Unblock.
        XCTAssertTrue(app.buttons["Unblock"].firstMatch.waitForExistence(timeout: 15), "Blocked people is empty")
        pause(3)
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // 8. Sign out.
        signOut()

        // 9. Sign back in as the new member and delete that account.
        tapButton("Sign in or create an account")
        typeWeb(field: "Email or username", newEmail)
        typeWeb(field: "Password", newPassword, secure: true)
        tapWeb(button: "Sign in")
        confirmAppSignIn()
        XCTAssertTrue(app.buttons["Sign out"].waitForExistence(timeout: 30))
        pause(1.5)
        app.swipeUp()
        app.buttons["Delete account and data"].tap()
        XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 20))
        pause(2)
        let signIn = safari.links["Sign in"].firstMatch
        if signIn.waitForExistence(timeout: 15) { signIn.tap() }
        safariSignIn(newEmail, newPassword)
        let again = safari.links["Sign in again to continue"].firstMatch
        if again.waitForExistence(timeout: 15) {
            again.tap()
            safariSignIn(newEmail, newPassword)
        }
        let confirm = safari.textFields["Type DELETE to confirm"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 20), "deletion page didn't load")
        safari.swipeUp()
        pause(1)
        confirm.tap()
        confirm.typeText("DELETE")
        pause(1)
        blur()
        safari.buttons["Delete my account and data"].firstMatch.tap()
        pause(5)

        // 10. Back in the app, signed out.
        app.activate()
        pause(1)
        tab("My Pets")
        app.swipeDown() // refresh: the deleted account's token is refused
        XCTAssertTrue(app.buttons["Sign in or create an account"].waitForExistence(timeout: 20), "app didn't sign out")
        pause(4)
    }

    /// Screenshots of Account › Blocked people for the demo account (no sign-up needed).
    /// Writes PNGs to PP_SHOTS_DIR (a host path; the Simulator shares the Mac's disk).
    func testBlockedPeopleScreenshots() throws {
        let demoEmail = try XCTUnwrap(env["PP_DEMO_EMAIL"])
        let demoPassword = try XCTUnwrap(env["PP_DEMO_PASSWORD"])
        let dir = try XCTUnwrap(env["PP_SHOTS_DIR"])
        func shot(_ name: String) throws {
            try XCUIScreen.main.screenshot().pngRepresentation
                .write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
        app.launch()
        pause(3)
        tab("Account")
        tapButton("Sign in or create an account")
        typeWeb(field: "Email or username", demoEmail)
        typeWeb(field: "Password", demoPassword, secure: true)
        tapWeb(button: "Sign in")
        confirmAppSignIn()
        XCTAssertTrue(app.buttons["Sign out"].waitForExistence(timeout: 30), "demo sign-in didn't finish")
        pause(2)
        try shot("17-account-blocked-people-link")
        let blocked = app.buttons["Blocked people"].firstMatch
        XCTAssertTrue(blocked.waitForExistence(timeout: 10))
        blocked.tap()
        XCTAssertTrue(app.buttons["Unblock"].firstMatch.waitForExistence(timeout: 20), "Blocked people is empty")
        pause(2)
        try shot("18-blocked-people")
        app.buttons["Unblock"].firstMatch.tap()
        pause(2)
        try shot("19-unblock-confirm")
    }

    // MARK: Helpers

    private func pause(_ seconds: Double) { Thread.sleep(forTimeInterval: seconds) }

    private func tab(_ name: String) {
        app.tabBars.buttons[name].firstMatch.tap()
        pause(1)
    }

    private func tapButton(_ label: String) {
        let b = app.buttons[label].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 20), "no button \(label)")
        b.tap()
    }

    private func signOut() {
        tab("Account")
        let row = app.buttons["Sign out"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15), "Account tab didn't show Sign out")
        // It sits below the fold on smaller screens; scroll until it can be tapped.
        for _ in 0..<4 where !row.isHittable { app.swipeUp() }
        confirmDialog(row: row, button: "Sign out")
        XCTAssertTrue(app.buttons["Sign in or create an account"].waitForExistence(timeout: 15), "didn't sign out")
        pause(1.5)
    }

    /// Taps `row`, then the confirmation's `button`. On iOS 26 the confirmation is a
    /// popover whose button has the same label as the row; while it shows, the row
    /// isn't hittable, and the two come back in either order. So tap the match that
    /// isn't the row, and tap the row again if no confirmation showed.
    private func confirmDialog(row: XCUIElement, button label: String) {
        XCTAssertTrue(row.waitForExistence(timeout: 15), "no \(label) button")
        let rowFrame = row.frame
        for _ in 0..<3 {
            row.tap()
            let deadline = Date().addingTimeInterval(6)
            while Date() < deadline {
                let candidates = app.buttons.matching(identifier: label).allElementsBoundByIndex
                    + app.sheets.buttons.matching(identifier: label).allElementsBoundByIndex
                if let c = candidates.first(where: { $0.exists && $0.isHittable && $0.frame != rowFrame }) {
                    pause(1)
                    c.tap()
                    return
                }
                pause(0.5)
            }
        }
        XCTFail("the \(label) confirmation didn't show")
    }

    /// The web sign-in sheet's elements show up under the app or under SafariViewService.
    private func web(_ query: (XCUIApplication) -> XCUIElementQuery, _ label: String, index: Int = 0,
                     timeout: TimeInterval = 30) -> XCUIElement {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            for root in [app, webSheet] {
                // The hidden sign-in/sign-up form shares labels with the visible one,
                // so take the first match that's actually on screen.
                let matches = query(root).matching(NSPredicate(format: "label == %@ OR placeholderValue == %@", label, label))
                for e in matches.allElementsBoundByIndex where e.exists && e.isHittable && e.frame.height > 1 { return e }
            }
            pause(0.5)
        }
        XCTFail("web element \(label) not found")
        return app.otherElements[label]
    }

    private func typeWeb(field label: String, _ text: String, secure: Bool = false, index: Int = 0) {
        blur()
        let e = web({ secure ? $0.secureTextFields : $0.textFields }, label, index: index)
        e.tap()
        pause(0.3)
        e.typeText(text)
        pause(0.5)
    }

    private func tapWeb(button label: String) { blur(); web({ $0.buttons }, label).tap(); pause(1) }
    /// The site may ask the person to confirm signing the app in (its anti-phishing
    /// step); tap through it if it shows, carry on if the app is already signed in.
    private func confirmAppSignIn() {
        // Keep going until the app is signed in: the page can be slow, a hidden copy of the
        // button can come first, and a tap can land before the page is ready.
        let deadline = Date().addingTimeInterval(60)
        while Date() < deadline {
            if app.buttons["Sign out"].exists { return }
            var tapped = false
            for root in [app, webSheet] where !tapped {
                for q in [root.buttons, root.links] where !tapped {
                    for e in q.matching(identifier: "Sign in to the app").allElementsBoundByIndex
                    where !tapped && e.exists && e.isHittable && e.frame.height > 1 {
                        pause(1.5); e.tap(); tapped = true
                    }
                }
            }
            pause(tapped ? 3 : 0.5)
        }
    }
    private func tapWeb(link label: String) {
        blur()
        let deadline = Date().addingTimeInterval(30)
        while Date() < deadline {
            for root in [app, webSheet] {
                for q in [root.buttons, root.links] where q[label].firstMatch.exists && q[label].firstMatch.isHittable {
                    q[label].firstMatch.tap(); pause(1.5); return
                }
            }
            pause(0.5)
        }
        XCTFail("web link \(label) not found")
    }

    private func tickTerms() {
        blur()
        for root in [app, webSheet] {
            for q in [root.switches, root.checkBoxes] where q.firstMatch.exists {
                q.firstMatch.tap(); pause(0.5); return
            }
        }
        XCTFail("terms checkbox not found")
    }

    /// Puts the keyboard away: it covers the lower half of the web forms, so a
    /// tap meant for a button there would land on a key. The web keyboard (and
    /// its Done button) belongs to SafariViewService, or to Safari itself.
    private func blur() {
        for root in [webSheet, safari] {
            let done = root.buttons["Done"].firstMatch
            if done.exists && done.isHittable { done.tap(); pause(0.6); return }
        }
    }

    private func typeNative(_ placeholder: String, _ text: String) {
        let f = app.textFields[placeholder].firstMatch.exists ? app.textFields[placeholder].firstMatch : app.textViews[placeholder].firstMatch
        XCTAssertTrue(f.waitForExistence(timeout: 10), "no field \(placeholder)")
        f.tap()
        f.typeText(text)
        pause(0.5)
    }

    /// OpsAPI's hosted sign-in in Safari. Asking again (prompt=login) may or may not
    /// show the email field, so fill it only when it's there and empty.
    private func safariSignIn(_ email: String, _ password: String) {
        let pw = safari.secureTextFields.matching(NSPredicate(format: "label == 'Password' OR placeholderValue == 'Password'")).firstMatch
        XCTAssertTrue(pw.waitForExistence(timeout: 30), "Safari sign-in page didn't load")
        let em = safari.textFields.matching(NSPredicate(format: "label == 'Email or username' OR placeholderValue == 'Email or username'")).firstMatch
        if em.exists && em.isHittable && ((em.value as? String) ?? "").contains("@") == false {
            typeSafari(field: "Email or username", email)
        }
        typeSafari(field: "Password", password, secure: true)
        blur()
        let button = safari.buttons["Sign in"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        button.tap()
        pause(2)
    }

    private func typeSafari(field label: String, _ text: String, secure: Bool = false) {
        let q = secure ? safari.secureTextFields : safari.textFields
        blur()
        let e = q.matching(NSPredicate(format: "label == %@ OR placeholderValue == %@", label, label)).firstMatch
        XCTAssertTrue(e.waitForExistence(timeout: 30), "Safari field \(label) not found")
        e.tap()
        pause(0.3)
        e.typeText(text)
        pause(0.5)
    }

    /// Polls the throwaway inbox for the 6-digit sign-up code.
    private func waitForCode(since: Date) throws -> String {
        let token = try XCTUnwrap(env["PP_MAILTM_TOKEN"])
        let deadline = Date().addingTimeInterval(300)
        while Date() < deadline {
            var req = URLRequest(url: URL(string: "https://api.mail.tm/messages")!)
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            if let data = fetch(req),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let items = json["hydra:member"] as? [[String: Any]] {
                // The preview (intro) is the email's CSS, and CSS colours look like codes too:
                // read the body and take the 6-digit number that sits on a line of its own.
                for m in items {
                    guard let id = m["id"] as? String else { continue }
                    var one = URLRequest(url: URL(string: "https://api.mail.tm/messages/\(id)")!)
                    one.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                    guard let body = fetch(one),
                          let msg = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
                          let text = msg["text"] as? String else { continue }
                    for line in text.components(separatedBy: .newlines) {
                        let t = line.trimmingCharacters(in: .whitespaces)
                        if t.count == 6, t.allSatisfy(\.isNumber) { return t }
                    }
                }
            }
            pause(3)
        }
        // A real failure, not a skip: a skipped test exits 0 and the run would look fine.
        XCTFail("no sign-up code arrived within 5 minutes")
        throw TourError.noSignUpCode
    }

    private func fetch(_ req: URLRequest) -> Data? {
        let done = expectation(description: "fetch")
        var out: Data?
        URLSession.shared.dataTask(with: req) { d, _, _ in out = d; done.fulfill() }.resume()
        wait(for: [done], timeout: 20)
        return out
    }
}

private enum TourError: Error { case noSignUpCode }

private extension XCUIElement {
    var isHittableNow: Bool { exists && isHittable }

    /// Taps this element, or `fallback` when it isn't there.
    func waitTap(or fallback: XCUIElement) {
        if waitForExistence(timeout: 4) { tap() } else { fallback.tap() }
    }
}

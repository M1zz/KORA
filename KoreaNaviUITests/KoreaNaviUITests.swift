//
//  KoreaNaviUITests.swift
//  KoreaNaviUITests
//
//  실제로 한 바퀴 — 처음 열면 사용법 안내 → 시작 → 목적지 카드 → 역 검색(없는 이름 → 빈 화면 안내).
//  그리고 첫 화면의 접근성 감사.
//

import XCTest

final class KoreaNaviUITests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    private func launch(onboardingDone: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-kora.hasCompletedOnboarding", onboardingDone ? "YES" : "NO",
            // 새로 생긴 것 시트가 첫 화면을 가리지 않게 — 이 버전을 이미 본 것으로.
            "-kora.whatsNew.lastSeenVersion", "9999",
            // 영어 화면으로 고정해 문구를 찾는다.
            "-kora.display_language", "english",
            // 축하 · 감사 화면이 첫 화면을 가리지 않게.
            "-KoreaNaviUITest",
        ]
        app.launch()
        return app
    }

    /// 위치 권한 알림이 뜨면 허용하지 않고 닫는다(시험은 위치 없이도 돌아야 한다).
    private func dismissLocationAlertIfNeeded() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let alert = springboard.alerts.firstMatch
        if alert.waitForExistence(timeout: 2) {
            let deny = alert.buttons["Don’t Allow"]
            if deny.exists { deny.tap() } else { alert.buttons.element(boundBy: 0).tap() }
        }
    }

    /// 처음 여는 사람에게 뜨는 '언어 바꾸기' 팁 말풍선을 닫는다 — 사람처럼 빈 곳을 한 번 누른다.
    /// (닫기 단추 이름은 기기 언어를 따르므로 이름으로 찾지 않는다.)
    private func dismissTipIfNeeded(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["card.destination"].waitForExistence(timeout: 10))
        let tipTitle = app.staticTexts["Switch language"]
        guard tipTitle.waitForExistence(timeout: 5) else { return }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        let gone = NSPredicate(format: "exists == false")
        wait(for: [expectation(for: gone, evaluatedWith: tipTitle)], timeout: 5)
    }

    func testOnboardingThenSearchForMissingStation() {
        let app = launch(onboardingDone: false)

        let next = app.buttons["onboarding.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Just pick your destination"].exists)
        next.tap()
        next.tap()
        XCTAssertTrue(app.staticTexts["Switch languages anytime"].waitForExistence(timeout: 3))
        next.tap()   // 마지막 장: 시작하기

        dismissLocationAlertIfNeeded()
        dismissTipIfNeeded(app)
        let destination = app.buttons["card.destination"]
        XCTAssertTrue(destination.waitForExistence(timeout: 10))
        destination.tap()

        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("Zzqx")
        XCTAssertTrue(app.staticTexts["No matching station"].waitForExistence(timeout: 5))

        // 실제 역 이름으로 바꾸면 결과가 나온다.
        search.buttons.firstMatch.tap()   // 지우기
        search.typeText("Gangnam")
        XCTAssertTrue(app.staticTexts["Gangnam"].firstMatch.waitForExistence(timeout: 5))
    }

    /// 오탐만 거른다. 근거:
    /// - 목적지 카드 제목("Where to?")은 검은 글자(label) · 흰 바탕(systemBackground)으로 21:1 이다.
    ///   같은 글꼴·색의 출발 카드 제목은 통과하는데 이 줄만 대비 실패로 나온다 — 감사가 굵은(.black)
    ///   글리프의 경계와 카드 그림자를 함께 표본으로 잡는 것으로 보인다. 화면 캡처로 확인함(2026-10-18).
    ///   제목의 색을 바꾸지 않는 한 이 판정은 사실이 아니다. 다른 대비 문제는 그대로 실패시킨다.
    private static func isKnownFalsePositive(_ issue: XCUIAccessibilityAuditIssue) -> Bool {
        let known = issue.auditType == .contrast && issue.element?.label == "Where to?"
        if !known {
            print("AUDIT:", issue.compactDescription, issue.element?.label ?? "-", issue.element?.frame ?? .zero)
        }
        return known
    }

    func testMainScreenPassesAccessibilityAudit() throws {
        let app = launch(onboardingDone: true)
        dismissLocationAlertIfNeeded()
        dismissTipIfNeeded(app)
        XCTAssertTrue(app.buttons["card.destination"].waitForExistence(timeout: 10))
        try app.performAccessibilityAudit { issue in
            Self.isKnownFalsePositive(issue)
        }
    }

    func testOnboardingPassesAccessibilityAudit() throws {
        let app = launch(onboardingDone: false)
        XCTAssertTrue(app.buttons["onboarding.next"].waitForExistence(timeout: 10))
        sleep(2)   // 첫 장의 아이콘 튀는 효과가 끝난 뒤에 잰다
        try app.performAccessibilityAudit { issue in
            Self.isKnownFalsePositive(issue)
        }
    }
}

/// 여정에서 나가기 · 출발역 기억 (QA 2026-12-15 에서 나온 버그).
final class JourneyExitUITests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-kora.hasCompletedOnboarding", "YES", "-kora.whatsNew.lastSeenVersion", "9999",
            "-kora.display_language", "english", "-KoreaNaviUITest",
        ]
        app.launch()
        let alert = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if alert.waitForExistence(timeout: 3) {
            let deny = alert.buttons["Don’t Allow"]
            if deny.exists { deny.tap() } else { alert.buttons.element(boundBy: alert.buttons.count - 1).tap() }
        }
        XCTAssertTrue(app.buttons["card.departure"].waitForExistence(timeout: 10))
        if app.staticTexts["Switch language"].waitForExistence(timeout: 3) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
            sleep(1)
        }
        return app
    }

    private func pick(_ app: XCUIApplication, card: String, station: String) {
        app.buttons[card].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText(station)
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND identifier != 'chip.recent'", station)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(search.waitForNonExistence(timeout: 5))
    }

    func testDepartureIsRememberedAndJourneyCanBeLeft() {
        var app = launch()
        pick(app, card: "card.departure", station: "Seoul Station")
        app.terminate()

        app = launch()
        XCTAssertTrue(app.buttons["card.departure"].label.contains("Seoul Station"), "다시 켜니 출발역을 잊었다")
        pick(app, card: "card.destination", station: "Gangnam")

        // 타기 전: 바로 경로 화면으로.
        app.buttons["journey.start"].tap()
        XCTAssertTrue(app.buttons["slider.board"].waitForExistence(timeout: 10))
        // '다음 역 확인' 말풍선이 떠 있으면 첫 탭을 먹으므로 먼저 닫는다.
        let closeTip = app.buttons["xmark.circle.fill"].firstMatch
        if closeTip.waitForExistence(timeout: 3) { closeTip.tap() }
        attach(app, "before-boarding")
        app.buttons["journey.end"].tap()
        XCTAssertTrue(app.buttons["journey.start"].waitForExistence(timeout: 5), "타기 전 여정에서 나갈 수 없다")

        // 탄 뒤: 한 번 묻고 나간다.
        sleep(1)
        app.buttons["journey.start"].tap()
        let board = app.buttons["slider.board"]
        XCTAssertTrue(board.waitForExistence(timeout: 10))
        board.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5))
            .press(forDuration: 0.2, thenDragTo: board.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)))
        XCTAssertTrue(board.waitForNonExistence(timeout: 8), "밀어도 타지지 않는다")
        let alert = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        while alert.waitForExistence(timeout: 3) { alert.buttons.element(boundBy: alert.buttons.count - 1).tap() }
        attach(app, "after-boarding")
        app.buttons["journey.end"].tap()
        let end = app.buttons.matching(NSPredicate(format: "label == 'End guidance' AND identifier != 'journey.end'")).firstMatch
        XCTAssertTrue(end.waitForExistence(timeout: 5))
        end.tap()
        XCTAssertTrue(app.buttons["journey.start"].waitForExistence(timeout: 5), "탄 뒤 여정에서 나갈 수 없다")
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}

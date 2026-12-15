//
//  QAPersistenceTests.swift
//  고른 것 · 바꾼 설정이 앱을 강제로 끄고 다시 켠 뒤에도 남는가.
//

import XCTest

final class QAPersistenceTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    private func start(language: String? = "english") -> XCUIApplication {
        let app = QA.launch(language: language)
        QA.dismissAlerts(app)
        XCTAssertTrue(app.buttons["card.departure"].waitForExistence(timeout: 10))
        QA.dismissTip(app)
        return app
    }

    /// 스토어: "Korea Navi remembers it the next time you open the app." — 고른 출발역이 다시 켜도 남는다.
    func testDepartureStationRememberedAfterRelaunch() {
        let app = start()
        XCTAssertTrue(QAFlow.pick(app, card: "card.departure", query: "Hongik Univ.", name: "Hongik Univ."))
        XCTAssertTrue(app.buttons["card.departure"].label.contains("Hongik"), app.buttons["card.departure"].label)

        app.terminate()
        app.launch()
        QA.dismissAlerts(app)
        let card = app.buttons["card.departure"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        QA.attach(app, "relaunch-departure")
        XCTAssertTrue(card.label.contains("Hongik"), "다시 켠 뒤 출발 카드: \(card.label)")
    }

    /// 같은 확인을 시험 표시(-KoreaNaviUITest) 없이 다시 켜서 한다 — 시험 인자 탓인지 가르기 위해.
    func testDepartureStationRememberedAfterPlainRelaunch() {
        let app = start()
        XCTAssertTrue(QAFlow.pick(app, card: "card.departure", query: "Hongik Univ.", name: "Hongik Univ."))
        app.terminate()
        app.launchArguments = ["-kora.display_language", "english"]
        app.launch()
        QA.dismissAlerts(app)
        let card = app.buttons["card.departure"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        sleep(2)
        QA.attach(app, "plain-relaunch-departure")
        XCTAssertTrue(card.label.contains("Hongik"), "시험 표시 없이 다시 켠 뒤 출발 카드: \(card.label)")
    }

    /// 고른 목적지가 다시 켠 뒤 '최근' 칩으로 남고, 눌러서 바로 경로를 볼 수 있다.
    func testRecentDestinationSurvivesRelaunch() {
        let app = start()
        XCTAssertTrue(QAFlow.pick(app, card: "card.departure", query: "Seoul Station", name: "Seoul Station"))
        XCTAssertTrue(QAFlow.pick(app, card: "card.destination", query: "Itaewon", name: "Itaewon"))
        XCTAssertTrue(app.buttons["journey.start"].waitForExistence(timeout: 10))

        app.terminate()
        app.launch()
        QA.dismissAlerts(app)
        XCTAssertTrue(app.buttons["card.departure"].waitForExistence(timeout: 10))
        let chip = app.buttons.matching(identifier: "chip.recent").matching(NSPredicate(format: "label == 'Itaewon'")).firstMatch
        if !chip.waitForExistence(timeout: 5) { QA.dump(app, "no-recent-chip") }
        XCTAssertTrue(chip.exists, "다시 켠 뒤 최근 목적지 칩에 Itaewon")
        // 출발역 기억은 따로 시험한다 — 여기서는 출발을 다시 골라 최근 칩만 본다.
        if !app.buttons["card.departure"].label.contains("Seoul Station") {
            XCTAssertTrue(QAFlow.pick(app, card: "card.departure", query: "Seoul Station", name: "Seoul Station"))
        }
        chip.tap()
        XCTAssertTrue(app.buttons["journey.start"].waitForExistence(timeout: 10), "최근 칩을 누르면 경로가 나와야 한다")
    }

    /// 역 카드를 길게 눌러 바꾼 표시 언어가 다시 켠 뒤에도 남는다. 끝나면 자동으로 되돌린다.
    func testDisplayLanguageChoiceSurvivesRelaunch() {
        let app = start(language: nil)
        let card = app.buttons["card.departure"]
        card.press(forDuration: 1.2)
        let korean = app.buttons["한국어"]
        XCTAssertTrue(korean.waitForExistence(timeout: 5), "언어 고르기 시트")
        korean.tap()
        if app.buttons["Done"].exists { app.buttons["Done"].firstMatch.tap() }
        if app.buttons["완료"].exists { app.buttons["완료"].firstMatch.tap() }
        sleep(1)
        let koCard = app.staticTexts["어디서 출발하세요?"]
        let anyKoreanTitle = app.buttons["card.destination"].label.range(of: "\\p{Hangul}", options: .regularExpression) != nil
        QA.attach(app, "lang-ko-chosen")
        XCTAssertTrue(anyKoreanTitle || koCard.exists, "한국어를 고르면 카드가 한국어로: \(app.buttons["card.destination"].label)")

        app.terminate()
        app.launch()
        QA.dismissAlerts(app)
        XCTAssertTrue(app.buttons["card.destination"].waitForExistence(timeout: 10))
        let label = app.buttons["card.destination"].label
        QA.attach(app, "lang-ko-relaunch")
        XCTAssertNotNil(label.range(of: "\\p{Hangul}", options: .regularExpression), "다시 켠 뒤에도 한국어: \(label)")

        // 되돌리기: 자동(기기 언어)
        app.buttons["card.departure"].press(forDuration: 1.2)
        let auto = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '자동' OR label BEGINSWITH 'Auto'")).firstMatch
        if auto.waitForExistence(timeout: 5) { auto.tap() }
    }
}

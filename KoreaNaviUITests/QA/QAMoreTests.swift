//
//  QAMoreTests.swift
//  처음 타는 사람 안내 · 다른 도시 · 탑승 뒤 흐름 · 설정 줄. 기기 언어와 표시 언어를 영어로 맞춰 켠다.
//

import XCTest

final class QAMoreTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    private func start(language: String = "english", device: String = "en-US", locale: String = "en_US") -> XCUIApplication {
        let app = QA.launch(language: language, appleLanguage: device, appleLocale: locale)
        QA.dismissAlerts(app)
        XCTAssertTrue(app.buttons["card.departure"].waitForExistence(timeout: 10))
        QA.dismissTip(app)
        return app
    }

    private func openSheet(_ app: XCUIApplication) {
        app.buttons["card.departure"].press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["日本語"].waitForExistence(timeout: 5), "언어 · 설정 시트")
    }

    private func scrollTo(_ app: XCUIApplication, _ e: XCUIElement) -> Bool {
        for _ in 0..<8 {
            if e.exists && e.isHittable { return true }
            app.swipeUp()
        }
        return e.exists && e.isHittable
    }

    private func ride(_ app: XCUIApplication, from: String = "Seoul Station", to: String = "Gangnam") {
        XCTAssertTrue(QAFlow.pick(app, card: "card.departure", query: from, name: from))
        XCTAssertTrue(QAFlow.pick(app, card: "card.destination", query: to, name: to))
        XCTAssertTrue(app.buttons["journey.start"].waitForExistence(timeout: 10))
        app.buttons["journey.start"].tap()
        QA.dismissAlerts(app)
        XCTAssertTrue(app.buttons["slider.board"].waitForExistence(timeout: 10))
    }

    private func board(_ app: XCUIApplication) {
        QAFlow.slide(app)
        XCTAssertTrue(app.buttons["slider.board"].waitForNonExistence(timeout: 8), "밀면 탑승돼야 한다")
        QA.dismissAlerts(app)
    }

    // MARK: 처음 타는 사람 안내

    /// 이번 버전의 새 안내: 여섯 가지가 다 읽히고 첫 화면까지 되돌아갈 수 있다.
    func testFirstRideGuideShowsSixTopicsAndReturns() {
        let app = start()
        openSheet(app)
        let row = app.buttons["settings.firstRide"]
        XCTAssertTrue(scrollTo(app, row), "'처음 타기' 줄")
        row.tap()
        let topics = ["Transit card", "Single journey card", "Tap in and tap out",
                      "Read the direction and the destination", "Exits are numbered", "AREX Express Train needs its own ticket"]
        XCTAssertTrue(app.staticTexts[topics[0]].waitForExistence(timeout: 5))
        for t in topics { XCTAssertTrue(scrollTo(app, app.staticTexts[t]), "안내 '\(t)'") }
        QA.attach(app, "guide-en")
        app.buttons["BackButton"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5), "뒤로 가면 설정으로")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.buttons["日本語"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["card.departure"].isHittable, "첫 화면으로")
    }

    /// 한국어로도 같은 안내가 번역 키 · 영어 문장 없이 나온다.
    func testFirstRideGuideInKorean() {
        let app = start(language: "korean", device: "ko-KR", locale: "ko_KR")
        openSheet(app)
        let row = app.buttons["settings.firstRide"]
        XCTAssertTrue(scrollTo(app, row), "'처음 타기' 줄")
        row.tap()
        XCTAssertTrue(app.buttons["BackButton"].waitForExistence(timeout: 5))
        sleep(1)
        QA.attach(app, "guide-ko")
        app.swipeUp(); sleep(1)
        QA.dump(app, "guide-ko-bottom")
        let texts = app.staticTexts.allElementsBoundByIndex.map(\.label).filter { $0.count > 12 }
        XCTAssertGreaterThanOrEqual(texts.count, 6, "안내 글: \(texts)")
        for t in texts { XCTAssertNotNil(t.range(of: "\\p{Hangul}", options: .regularExpression), "한글이 아닌 글: \(t)") }
    }

    // MARK: 다른 도시 (스토어: 부산 · 대구 · 광주 · 대전, 인천)

    private func cityRoute(_ chip: String, _ from: String, _ to: String) {
        let app = start()
        for (card, name) in [("card.departure", from), ("card.destination", to)] {
            app.buttons[card].tap()
            let c = app.buttons[chip]
            XCTAssertTrue(c.waitForExistence(timeout: 5), "지역 칩 \(chip)")
            // 화면 밖에 있는 칩은 칩 줄을 옆으로 밀어 꺼낸다.
            if c.frame.midX > app.frame.width { app.buttons["Busan"].swipeLeft(); sleep(1) }
            c.tap()
            let search = app.searchFields.firstMatch
            search.tap(); search.typeText(name)
            guard let row = QAFlow.row(app, name: name) else {
                QA.dump(app, "no-row-\(chip)-\(name)")
                return XCTFail("[\(chip)] '\(name)' 검색 결과가 없다")
            }
            row.tap()
            XCTAssertTrue(search.waitForNonExistence(timeout: 5))
        }
        let ok = app.buttons["journey.start"].waitForExistence(timeout: 10)
        if !ok { QA.dump(app, "no-route-\(chip)") }
        XCTAssertTrue(ok, "[\(chip)] \(from) → \(to) 경로")
        let stations = app.staticTexts.allElementsBoundByIndex.map(\.label).filter { $0.contains("(") }
        XCTAssertTrue(stations.contains { $0.contains(from) } && stations.contains { $0.contains(to) }, "[\(chip)] \(stations)")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[0-9]+ stops?")).count > 0, "[\(chip)] 정거장 수")
    }

    func testIncheonRoute() { cityRoute("Incheon", "인천시청", "부평구청") }
    func testBusanRoute() { cityRoute("Busan", "서면", "해운대") }
    func testDaeguRoute() { cityRoute("Daegu", "반월당", "동대구") }
    func testGwangjuRoute() { cityRoute("Gwangju", "상무", "문화전당") }
    func testDaejeonRoute() { cityRoute("Daejeon", "대전역", "유성온천") }

    /// 여러 도시에 있는 이름(시청)은 도시가 함께 적혀 가려 고를 수 있고, 대전 것을 고르면 대전 안의 경로가 나온다.
    /// (대전 칩을 골라도 서울 시청이 맨 위에 나오는 순서는 단언하지 않고 보고서의 '못 가린 것' 에 적는다.)
    func testSameStationNameInChosenCity() {
        let app = start()
        XCTAssertTrue(QAFlow.pick(app, card: "card.departure", query: "대전역", name: "대전역"))
        app.buttons["card.destination"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap(); search.typeText("시청")
        let daejeon = app.cells.buttons["City Hall (Daejeon), 시청(대전), Daejeon Line 1"]
        XCTAssertTrue(daejeon.waitForExistence(timeout: 5), "대전 시청이 도시 이름과 함께 나와야 한다")
        daejeon.tap()
        XCTAssertTrue(app.buttons["journey.start"].waitForExistence(timeout: 10), "대전역 → 대전 시청 경로")
        XCTAssertTrue(app.staticTexts.allElementsBoundByIndex.contains { $0.label.contains("City Hall (Daejeon)") || $0.label.contains("시청(대전)") })
    }

    /// 가고 싶은 곳(명소) 이름으로 찾아 그 가까운 역을 누르면 목적지가 된다.
    func testSearchByPlacePicksNearestStation() {
        let app = start()
        XCTAssertTrue(QAFlow.pick(app, card: "card.departure", query: "Seoul Station", name: "Seoul Station"))
        app.buttons["card.destination"].tap()
        let chip = app.buttons["Busan"]
        XCTAssertTrue(chip.waitForExistence(timeout: 5))
        app.buttons["Seoul/Gyeonggi"].tap()
        let search = app.searchFields.firstMatch
        search.tap(); search.typeText("Gyeongbokgung")
        let near = app.cells.buttons.matching(NSPredicate(format: "label CONTAINS ' · ' AND label CONTAINS 'Exit'")).firstMatch
        XCTAssertTrue(near.waitForExistence(timeout: 5), "명소 카드에 가까운 역 · 출구")
        let station = near.label.components(separatedBy: ",")[0]
        QA.dump(app, "place-search")
        near.tap()
        XCTAssertTrue(app.buttons["journey.start"].waitForExistence(timeout: 10), "명소의 역으로 경로")
        XCTAssertTrue(app.staticTexts.allElementsBoundByIndex.contains { $0.label.contains("(\(station))") }, station)
    }

    // MARK: 탑승 뒤

    /// 지금 있는 역을 직접 고치면 남은 정거장이 그만큼 줄어든다.
    func testCorrectingPositionChangesStopsLeft() {
        let app = start()
        ride(app); board(app)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '7 stops to Sadang'")).firstMatch.waitForExistence(timeout: 5))
        app.buttons["Position off? Tap to correct"].firstMatch.tap()
        let samgakji = app.buttons["Samgakji, 삼각지"]
        XCTAssertTrue(samgakji.waitForExistence(timeout: 5), "역 고르기")
        samgakji.tap()
        if app.navigationBars["Correct my position"].exists { app.navigationBars.buttons["Done"].firstMatch.tap() }
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '5 stops to Sadang'")).firstMatch.waitForExistence(timeout: 8),
                      "삼각지로 고치면 사당까지 5정거장")
    }

    /// 환승을 밀면 2호선 구간으로 넘어가고, 안내를 끝내면 경로나 첫 화면으로 돌아온다.
    func testTransferThenSecondLegThenEnd() {
        let app = start()
        ride(app); board(app)
        XCTAssertTrue(app.buttons["slider.transfer"].waitForExistence(timeout: 5))
        QAFlow.slide(app, "slider.transfer")
        XCTAssertTrue(app.buttons["slider.transfer"].waitForNonExistence(timeout: 8), "밀면 환승돼야 한다")
        sleep(1)
        QA.dump(app, "second-leg")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Line 2' OR label CONTAINS 'Bangbae'")).count > 0, "2호선 구간(사당 다음 방배)")
        if app.buttons["slider.board"].exists { board(app); QA.dump(app, "second-leg-boarded") }
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '4 stops to Gangnam'")).firstMatch.waitForExistence(timeout: 5), "강남까지 4정거장")
        app.buttons["journey.end"].tap()
        QAFlow.confirmEnd(app)
        XCTAssertTrue(app.buttons["journey.start"].waitForExistence(timeout: 5) || app.buttons["card.departure"].waitForExistence(timeout: 2), "안내를 끝내면 돌아온다")
    }

    /// 마지막 구간에서 '안내 종료하기' 를 끝까지 밀면 도착 화면이 나오고, 거기서 첫 화면으로 돌아온다.
    func testSlidingEndGuidanceFinishesRide() {
        let app = start()
        ride(app, from: "Hapjeong", to: "Hongik Univ.")
        board(app)
        let alight = app.buttons["slider.alight"]
        XCTAssertTrue(alight.waitForExistence(timeout: 5), "한 노선 여정은 바로 마지막 구간이다")
        QAFlow.slide(app, "slider.alight")
        sleep(3)
        QA.dismissAlerts(app)
        QA.dump(app, "after-alight")
        XCTAssertTrue(alight.waitForNonExistence(timeout: 8), "밀면 안내가 끝나야 한다")
        XCTAssertTrue(app.staticTexts["Arrived!"].waitForExistence(timeout: 5), "도착 화면")
        XCTAssertTrue(app.staticTexts.allElementsBoundByIndex.contains { $0.label.contains("Hongik Univ.") }, "도착한 역 이름")
        app.buttons["Find another place"].tap()
        XCTAssertTrue(app.buttons["card.destination"].waitForExistence(timeout: 5), "도착 화면에서 첫 화면으로")
        XCTAssertTrue(app.buttons["card.destination"].isHittable, "첫 화면을 쓸 수 있어야 한다")
    }

    // MARK: 설정 줄

    /// 설정의 줄마다 눌러 새 화면이 열리고 되돌아올 수 있다(바깥 링크 · 결제 확정은 누르지 않는다).
    func testSettingsRowsOpenAndReturn() {
        continueAfterFailure = true
        let app = start()
        openSheet(app)
        for _ in 0..<5 { app.swipeUp() }
        QA.dump(app, "settings-bottom")
        for _ in 0..<7 { app.swipeDown() }
        if !app.buttons["日本語"].exists { openSheet(app) }
        let rows = ["Redeem Gift Code", "How to use Korea Navi", "Coming Features", "Send Feedback", "Siri & Shortcuts", "Where My Data Lives", "Backup & Restore"]
        for name in rows {
            let words = name.split(separator: " ").map(String.init)
            let row = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@ AND label CONTAINS[c] %@", words[0], words.last!)).firstMatch
            guard scrollTo(app, row) else { XCTFail("설정 줄 '\(name)' 을 못 찾음"); continue }
            let before = Set(app.staticTexts.allElementsBoundByIndex.map(\.label))
            row.tap(); sleep(2)
            let after = Set(app.staticTexts.allElementsBoundByIndex.map(\.label))
            QA.dump(app, "row-\(name)")
            XCTAssertFalse(after.subtracting(before).isEmpty, "'\(name)' 을 눌러도 화면이 그대로다")
            XCTAssertEqual(app.state, .runningForeground, name)
            app.terminate(); app.launch()
            XCTAssertTrue(app.buttons["card.departure"].waitForExistence(timeout: 10))
            openSheet(app)
        }
    }

    /// '새 디자인' 미리 써 보기를 켜면 다시 켠 뒤에도 켜져 있고, 그 화면으로도 경로 → 탑승까지 된다. 끝나면 끈다.
    func testNewDesignPreviewSurvivesRelaunchAndWorks() {
        let app = start()
        func openPreview() -> XCUIElement {
            openSheet(app)
            let row = app.buttons["Coming Features"]
            XCTAssertTrue(scrollTo(app, row))
            row.tap()
            let sw = app.switches.firstMatch
            XCTAssertTrue(sw.waitForExistence(timeout: 5), "켜고 끄는 스위치")
            return sw
        }
        func flip(_ sw: XCUIElement) {
            let inner = sw.switches.firstMatch
            (inner.exists ? inner : sw).tap(); sleep(1)
        }
        var sw = openPreview()
        if (sw.value as? String) == "1" { flip(sw) }
        flip(sw)
        XCTAssertEqual(sw.value as? String, "1", "누르면 켜진다")
        app.terminate(); app.launch()
        XCTAssertTrue(app.buttons["card.departure"].waitForExistence(timeout: 10))
        QA.dismissTip(app)
        QA.attach(app, "new-design-main")
        ride(app)
        QA.dump(app, "new-design-journey")
        board(app)
        QA.dump(app, "new-design-boarded")
        app.terminate(); app.launch()
        XCTAssertTrue(app.buttons["card.departure"].waitForExistence(timeout: 10))
        sw = openPreview()
        XCTAssertEqual(sw.value as? String, "1", "다시 켠 뒤에도 켜져 있어야 한다")
        flip(sw)
        XCTAssertEqual(sw.value as? String, "0", "다시 끌 수 있다")
    }

    /// 앱 안에서 고른 언어가 설정 시트에도 이어진다: 한국어 휴대폰에서 영어를 고르면 한글 줄이 남지 않는다(언어 이름과 시스템 시트 손잡이는 뺀다).
    func testChosenLanguageAppliesToWholeSettingsSheet() {
        let app = start(language: "english", device: "ko-KR", locale: "ko_KR")
        openSheet(app)
        var hangul = Set<String>()
        for _ in 0..<5 {
            for l in app.sheetsOrAll().map(\.label) where l.range(of: "\\p{Hangul}", options: .regularExpression) != nil { hangul.insert(l) }
            app.swipeUp()
        }
        QA.attach(app, "mixed-settings")
        let left = hangul.filter { !$0.contains("한국어") && !$0.contains("(") && $0 != "시트 손잡이" }
        XCTAssertTrue(left.isEmpty, "영어를 골랐는데 설정에 한글 줄: \(left.sorted())")
    }
}

private extension XCUIApplication {
    /// 지금 보이는 단추들(시트가 떠 있으면 시트의 것이 함께 든다).
    func sheetsOrAll() -> [XCUIElement] { buttons.allElementsBoundByIndex.filter { $0.exists && $0.isHittable } }
}

/// 앱을 새로 깐 바로 뒤에만 뜻이 있다(따로 한 번 돌린다).
final class QAFreshInstallTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    private func freeText(_ app: XCUIApplication) -> String {
        app.buttons["card.departure"].press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["日本語"].waitForExistence(timeout: 5))
        let t = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'free'")).allElementsBoundByIndex.map(\.label).joined(separator: " | ")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.buttons["日本語"].waitForNonExistence(timeout: 5))
        return t
    }

    /// 아무것도 덮어쓰지 않고: 처음 안내 → 첫 화면, 다시 켜면 안내가 또 나오지 않는다.
    /// 이어서 무료 안내 세 번이 줄어들고, 다 쓴 뒤에도 경로 · 타는 방향 · 정거장 셈은 계속 된다.
    func testFirstRunThenThreeFreeRides() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en-US)", "-AppleLocale", "en_US", "-KoreaNaviUITest"]
        app.launch()
        let next = app.buttons["onboarding.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 10), "새로 깔면 처음 안내가 떠야 한다")
        for _ in 0..<5 where next.exists { next.tap(); sleep(1) }
        QA.dismissAlerts(app)
        XCTAssertTrue(app.buttons["card.departure"].waitForExistence(timeout: 10))
        app.terminate(); app.launch()
        XCTAssertTrue(app.buttons["card.departure"].waitForExistence(timeout: 10))
        XCTAssertFalse(next.waitForExistence(timeout: 3), "다시 켜면 처음 안내가 또 나오지 않아야 한다")
        QA.dismissTip(app)

        var texts = [freeText(app)]
        XCTAssertTrue(QAFlow.pick(app, card: "card.departure", query: "Seoul Station", name: "Seoul Station"))
        for n in 1...4 {
            if app.buttons["journey.start"].exists == false {
                XCTAssertTrue(QAFlow.pick(app, card: "card.destination", query: "Gangnam", name: "Gangnam"))
            }
            XCTAssertTrue(app.buttons["journey.start"].waitForExistence(timeout: 10))
            app.buttons["journey.start"].tap()
            QA.dismissAlerts(app)
            XCTAssertTrue(app.buttons["slider.board"].waitForExistence(timeout: 10), "\(n)번째 여정도 시작돼야 한다")
            QAFlow.slide(app)
            XCTAssertTrue(app.buttons["slider.board"].waitForNonExistence(timeout: 8))
            QA.dismissAlerts(app)
            QA.dump(app, "ride\(n)")
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '7 stops to Sadang'")).firstMatch.waitForExistence(timeout: 5), "\(n)번째에도 정거장을 센다")
            app.terminate(); app.launch()
            XCTAssertTrue(app.buttons["card.departure"].waitForExistence(timeout: 10), "\(n)번째 여정 뒤 다시 켜면 첫 화면")
            QA.dismissTip(app)
            texts.append(freeText(app))
        }
        print("QA-FREE", texts)
        XCTAssertNotEqual(texts[0], texts[3], "세 번 타면 무료 안내 문구가 바뀌어야 한다")
        XCTAssertTrue(texts[3].contains("used all") || texts[3].contains("used up"), "세 번 뒤: \(texts[3])")
        XCTAssertFalse(texts[2].contains("used all") || texts[2].contains("used up"), "두 번 뒤엔 아직 남아야 한다: \(texts[2])")
    }
}

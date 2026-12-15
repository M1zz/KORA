//
//  QALocaleTests.swift
//  기기 언어를 바꿔 켜고 주요 화면을 돈다. 문구가 아니라 자리 · 식별자로 찾는다.
//  ① 번역 키가 그대로 보이면 실패 ② 다른 글자 섞임은 목록으로 남겨 사람이 가른다(역 이름 한글 병기는 설계)
//  ③ 화면마다 스크린샷을 남긴다(잘림 · 겹침은 사람이 본다).
//

import XCTest

final class QALocaleTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = true
    }

    func testKorean() { tour(lang: "ko", locale: "ko_KR", query: "서울역", dest: "강남", expectHangul: true) }
    func testEnglishUS() { tour(lang: "en-US", locale: "en_US", query: "Seoul Station", dest: "Gangnam", expectHangul: false) }

    private func labels(_ app: XCUIApplication) -> [String] {
        let texts = app.staticTexts.allElementsBoundByIndex.map(\.label)
        let buttons = app.buttons.allElementsBoundByIndex.map(\.label)
        return Array(Set(texts + buttons)).filter { !$0.isEmpty }.sorted()
    }

    private func hasHangul(_ s: String) -> Bool { s.range(of: "\\p{Hangul}", options: .regularExpression) != nil }
    private func hasLatinWord(_ s: String) -> Bool { s.range(of: "[A-Za-z]{3,}", options: .regularExpression) != nil }

    /// 화면 하나를 검사한다: 키 노출은 실패, 섞인 글자는 출력.
    private func check(_ app: XCUIApplication, _ screen: String, lang: String, expectHangul: Bool) {
        sleep(1)
        QA.attach(app, "\(lang)-\(screen)")
        let all = labels(app)
        let keyLike = all.filter { $0.range(of: "^[a-z][a-z0-9]*([._][a-z0-9]+)+$", options: .regularExpression) != nil }
        XCTAssertTrue(keyLike.isEmpty, "[\(lang)/\(screen)] 번역 키가 그대로 보인다: \(keyLike)")
        let mixed = expectHangul
            ? all.filter { hasLatinWord($0) && !hasHangul($0) }
            : all.filter { hasHangul($0) }
        print("QA-MIXED [\(lang)/\(screen)] \(mixed)")
    }

    private func tour(lang: String, locale: String, query: String, dest: String, expectHangul: Bool) {
        // 1. 처음 안내
        var app = QA.launch(language: nil, onboardingDone: false, appleLanguage: lang, appleLocale: locale)
        let next = app.buttons["onboarding.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 10), "[\(lang)] 처음 안내가 떠야 한다")
        for i in 0..<3 where next.exists {
            check(app, "onboarding\(i + 1)", lang: lang, expectHangul: expectHangul)
            next.tap()
        }
        QA.dismissAlerts(app)

        // 2. 첫 화면 — 카드 제목 글자가 그 언어인가
        let destCard = app.buttons["card.destination"]
        XCTAssertTrue(destCard.waitForExistence(timeout: 10), "[\(lang)] 첫 화면")
        sleep(2)
        check(app, "main-tip", lang: lang, expectHangul: expectHangul)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        sleep(1)
        XCTAssertEqual(hasHangul(destCard.label), expectHangul, "[\(lang)] 목적지 카드 글자: \(destCard.label)")

        // 3. 언어 고르기 시트
        app.buttons["card.departure"].press(forDuration: 1.2)
        sleep(1)
        check(app, "language-sheet", lang: lang, expectHangul: expectHangul)
        app.buttons.matching(NSPredicate(format: "label == 'Done' OR label == '완료'")).firstMatch.tap()
        sleep(1)

        // 4. 역 검색 · 없는 이름
        app.buttons["card.departure"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("Zzqx")
        sleep(1)
        check(app, "search-empty", lang: lang, expectHangul: expectHangul)
        search.buttons.firstMatch.tap()
        search.typeText(query)
        sleep(1)
        check(app, "search-results", lang: lang, expectHangul: expectHangul)
        let firstCell = app.cells.containing(.staticText, identifier: query).firstMatch
        XCTAssertTrue(firstCell.waitForExistence(timeout: 5), "[\(lang)] '\(query)' 검색 결과")
        firstCell.tap()
        sleep(1)

        // 5. 경로
        app.buttons["card.destination"].tap()
        let s2 = app.searchFields.firstMatch
        XCTAssertTrue(s2.waitForExistence(timeout: 5))
        s2.tap(); s2.typeText(dest)
        let cell2 = app.cells.containing(.staticText, identifier: dest).firstMatch
        XCTAssertTrue(cell2.waitForExistence(timeout: 5), "[\(lang)] '\(dest)' 검색 결과")
        cell2.tap()
        let startButton = app.buttons["journey.start"]
        XCTAssertTrue(startButton.waitForExistence(timeout: 10), "[\(lang)] 경로 화면")
        check(app, "route", lang: lang, expectHangul: expectHangul)
        app.swipeUp()
        check(app, "route-bottom", lang: lang, expectHangul: expectHangul)

        // 6. Pro 안내(출구 안내)
        let exitGuide = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Exit guide' OR label BEGINSWITH '출구 안내'")).firstMatch
        if exitGuide.exists {
            exitGuide.tap()
            sleep(2)
            check(app, "pro", lang: lang, expectHangul: expectHangul)
            let close = app.buttons["xmark.circle.fill"]
            if close.exists { close.tap() } else { app.swipeDown() }
            sleep(1)
        } else {
            XCTFail("[\(lang)] 출구 안내 단추를 못 찾음: \(labels(app).prefix(40))")
        }

        // 7. 여정 · 탑승 후
        if startButton.waitForExistence(timeout: 5) {
            startButton.tap()
            QA.dismissAlerts(app)
            sleep(2)
            check(app, "journey", lang: lang, expectHangul: expectHangul)
            let tipClose = app.buttons["xmark.circle.fill"]
            if tipClose.exists { tipClose.tap() }
            let slider = app.buttons["slider.board"]
            if slider.waitForExistence(timeout: 5) {
                slider.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5))
                    .press(forDuration: 0.3, thenDragTo: slider.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5)))
                sleep(3)
                QA.dismissAlerts(app)
                check(app, "boarded", lang: lang, expectHangul: expectHangul)
            }
        }
        app.terminate()
        app = XCUIApplication()
    }
}

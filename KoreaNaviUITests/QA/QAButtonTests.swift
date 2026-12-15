//
//  QAButtonTests.swift
//  주요 화면의 누를 수 있는 것을 눌러, 반응 없음 · 죽음 · 막다른 화면을 잡는다(영어 표시).
//  결제 확정 · 바깥 링크는 누르지 않는다.
//

import XCTest

final class QAButtonTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = true
    }

    private func start() -> XCUIApplication {
        let app = QA.launch(language: "english")
        QA.dismissAlerts(app)
        XCTAssertTrue(app.buttons["card.departure"].waitForExistence(timeout: 10))
        QA.dismissTip(app)
        return app
    }

    /// 목록 앞쪽 줄들의 첫 글자(역 이름).
    private func cellNames(_ app: XCUIApplication) -> [String] {
        app.cells.allElementsBoundByIndex.prefix(6).map { $0.staticTexts.firstMatch.exists ? $0.staticTexts.firstMatch.label : "" }
    }

    private func alive(_ app: XCUIApplication, _ step: String) {
        XCTAssertEqual(app.state, .runningForeground, "[\(step)] 앱이 앞에서 돌아야 한다(죽음?)")
    }

    /// 검색 시트: 지역 칩 · 노선 칩이 목록을 바꾸고, Done 으로 닫힌다. 지도는 뒤로 돌아온다.
    func testSearchSheetControls() {
        let app = start()
        app.buttons["card.destination"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))

        app.buttons["Daegu"].tap()
        sleep(1)
        let daeguCells = cellNames(app)
        app.buttons["Seoul/Gyeonggi"].tap()
        sleep(1)
        let seoulCells = cellNames(app)
        XCTAssertNotEqual(daeguCells, seoulCells, "지역 칩을 바꾸면 목록이 바뀌어야 한다")

        let line2 = app.buttons["2, Line 2"]
        if line2.exists {
            line2.tap(); sleep(1)
            let line2Cells = cellNames(app)
            XCTAssertNotEqual(line2Cells, seoulCells, "노선 칩을 누르면 목록이 바뀌어야 한다")
            app.buttons["All lines"].tap()
        }
        alive(app, "chips")

        app.buttons["search.map"].tap()
        let back = app.buttons["BackButton"]
        XCTAssertTrue(back.waitForExistence(timeout: 5), "지도에서 돌아갈 길")
        back.tap()
        XCTAssertTrue(search.waitForExistence(timeout: 5), "지도에서 뒤로 가면 검색으로")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.buttons["card.destination"].waitForExistence(timeout: 5))
        let gone = NSPredicate(format: "exists == false")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: gone, object: search)], timeout: 5), .completed, "Done 으로 시트가 닫혀야 한다")
        alive(app, "search-sheet")
    }

    /// 경로 화면: 목적지 다시 선택 · 짐 모드(무료면 Pro 안내) · 카메라 단추.
    func testRouteScreenControls() {
        let app = start()
        XCTAssertTrue(QAFlow.pick(app, card: "card.departure", query: "Seoul Station", name: "Seoul Station"))
        XCTAssertTrue(QAFlow.pick(app, card: "card.destination", query: "Gangnam", name: "Gangnam"))
        XCTAssertTrue(app.buttons["journey.start"].waitForExistence(timeout: 10))

        // 짐 모드
        let luggage = app.switches.firstMatch
        if luggage.exists {
            luggage.switches.firstMatch.tap()
            sleep(2)
            QA.dump(app, "luggage-tap")
            let pro = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Unlock'")).firstMatch
            let reacted = pro.exists || (luggage.value as? String) == "1"
            XCTAssertTrue(reacted, "짐 모드를 누르면 켜지거나 Pro 안내가 나와야 한다")
            if app.buttons["Not Now"].exists { app.buttons["Not Now"].tap(); sleep(1) }
        }
        alive(app, "luggage")

        // 목적지 다시 선택
        app.swipeUp()
        let change = app.buttons["Change destination"]
        XCTAssertTrue(change.waitForExistence(timeout: 5))
        change.tap()
        sleep(1)
        QA.dump(app, "change-destination")
        let reacted = app.searchFields.firstMatch.exists || app.buttons["card.destination"].label.hasPrefix("Where to")
        XCTAssertTrue(reacted, "목적지 다시 선택을 누르면 검색이 열리거나 목적지가 비어야 한다")
        if app.buttons["Done"].exists { app.buttons["Done"].firstMatch.tap() }
        alive(app, "change-destination")
    }

    /// 여정 화면: 카메라를 열고 닫을 수 있고, 여정을 끝내고 첫 화면으로 돌아갈 길이 있다.
    func testJourneyScreenHasWayOut() {
        let app = start()
        XCTAssertTrue(QAFlow.pick(app, card: "card.departure", query: "Seoul Station", name: "Seoul Station"))
        XCTAssertTrue(QAFlow.pick(app, card: "card.destination", query: "Gangnam", name: "Gangnam"))
        app.buttons["journey.start"].tap()
        QA.dismissAlerts(app)
        XCTAssertTrue(app.buttons["slider.board"].waitForExistence(timeout: 10))
        if app.buttons["xmark.circle.fill"].exists { app.buttons["xmark.circle.fill"].tap() }

        // 카메라
        app.buttons["camera.open"].tap()
        sleep(2)
        QA.dismissAlerts(app)
        sleep(1)
        QA.dump(app, "camera")
        alive(app, "camera")
        let closeNames = ["Close", "Done", "Cancel", "xmark", "xmark.circle.fill"]
        var closed = false
        for n in closeNames where app.buttons[n].firstMatch.exists {
            app.buttons[n].firstMatch.tap(); closed = true; break
        }
        if !closed { app.swipeDown(); sleep(1) }
        XCTAssertTrue(app.buttons["slider.board"].waitForExistence(timeout: 5), "카메라를 닫으면 여정 화면으로 돌아와야 한다")

        // 여정 끝내기 — 첫 화면(출발 카드)으로 돌아갈 길
        QA.dump(app, "journey-way-out")
        let endCandidates = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'End' OR label CONTAINS[c] 'Stop' OR label CONTAINS[c] 'Cancel' OR label CONTAINS[c] 'Back' OR label == 'Close'"))
        if endCandidates.firstMatch.exists {
            print("QA-END:", endCandidates.firstMatch.label)
            endCandidates.firstMatch.tap()
            sleep(1)
            for n in ["End", "End Journey", "Stop"] where app.buttons[n].exists { app.buttons[n].firstMatch.tap(); break }
        } else {
            app.swipeDown()
            sleep(1)
        }
        XCTAssertTrue(app.buttons["card.departure"].waitForExistence(timeout: 5) || app.buttons["journey.start"].waitForExistence(timeout: 2),
                      "여정 화면에서 첫 화면 · 경로 화면으로 돌아갈 길이 있어야 한다")
        alive(app, "way-out")
    }
}

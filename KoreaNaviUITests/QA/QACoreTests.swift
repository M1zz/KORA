//
//  QACoreTests.swift
//  스토어 설명이 약속한 핵심 기능을 첫 화면부터 결과가 보일 때까지 따라간다(영어 표시로 고정).
//

import XCTest

final class QACoreTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    private func start() -> XCUIApplication {
        let app = QA.launch(language: "english")
        QA.dismissAlerts(app)
        XCTAssertTrue(app.buttons["card.departure"].waitForExistence(timeout: 10))
        QA.dismissTip(app)
        return app
    }

    /// 경로 화면의 역 줄('서울역 (Seoul Station)' 처럼 한글 원문 + 괄호 이름)을 모은다.
    private func routeStations(_ app: XCUIApplication) -> [String] {
        app.staticTexts.allElementsBoundByIndex
            .map(\.label)
            .filter { $0.contains("(") && $0.hasSuffix(")") }
    }

    /// 출발 · 도착을 고르면 경로 · 환승 · 정거장 수 · 걸리는 시간이 보이고, 다른 길로 바꿀 수 있다.
    func testRouteShowsTransfersTimeAndAlternative() {
        let app = start()
        XCTAssertTrue(QAFlow.pick(app, card: "card.departure", query: "Seoul Station", name: "Seoul Station"))
        XCTAssertTrue(QAFlow.pick(app, card: "card.destination", query: "Gangnam", name: "Gangnam"))

        XCTAssertTrue(app.buttons["journey.start"].waitForExistence(timeout: 10), "경로를 찾으면 여정 시작 단추가 보여야 한다")
        let stations = routeStations(app)
        XCTAssertTrue(stations.contains { $0.contains("Seoul Station") }, "경로에 출발역: \(stations)")
        XCTAssertTrue(stations.contains { $0.contains("Gangnam") }, "경로에 도착역: \(stations)")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[0-9]+ stops?")).count >= 1, "정거장 수")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "~[0-9]+ min")).count >= 1, "걸리는 시간")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[0-9]+ transfers?")).count >= 1, "환승 수")

        // 여러 경로 중 다른 길을 고르면 선택이 옮겨 가고 경로 그림도 바뀐다.
        let choices = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Another way' OR label BEGINSWITH 'Fewest transfers'"))
        XCTAssertTrue(choices.firstMatch.waitForExistence(timeout: 5), "두 번째 경로 선택지")
        let before = routeStations(app)
        let other = choices.firstMatch
        other.tap()
        sleep(1)
        XCTAssertTrue(other.isSelected, "누른 경로가 선택돼야 한다")
        let after = routeStations(app)
        XCTAssertNotEqual(before, after, "다른 길을 고르면 경로 그림이 바뀌어야 한다")
    }

    /// 여정을 시작하면 타는 방향(행선)과 다음 역을 보여 주고, 탔다고 밀면 남은 정거장을 센다.
    func testJourneyShowsBoardingDirectionThenCountsStops() {
        let app = start()
        XCTAssertTrue(QAFlow.pick(app, card: "card.departure", query: "Seoul Station", name: "Seoul Station"))
        XCTAssertTrue(QAFlow.pick(app, card: "card.destination", query: "Gangnam", name: "Gangnam"))
        let startButton = app.buttons["journey.start"]
        XCTAssertTrue(startButton.waitForExistence(timeout: 10))
        startButton.tap()
        QA.dismissAlerts(app)

        XCTAssertTrue(app.staticTexts["Seoul Station → Gangnam"].waitForExistence(timeout: 10), "여정 제목")
        let toward = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Toward'"))
        XCTAssertTrue(toward.firstMatch.exists, "타는 방향(행선)이 보여야 한다")
        XCTAssertTrue(app.staticTexts["Sookmyung Women's Univ."].exists, "4호선 서울역 다음 역(숙대입구)")
        QA.dump(app, "journey-before")

        if app.buttons["Close"].exists { app.buttons["Close"].firstMatch.tap() }   // 다음 역 확인 팁
        let slider = app.buttons["slider.board"]
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        let a = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5))
        let b = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5))
        a.press(forDuration: 0.3, thenDragTo: b)
        sleep(3)
        QA.dismissAlerts(app)
        QA.dump(app, "journey-boarded")
        XCTAssertFalse(slider.exists, "밀어서 탑승한 뒤에는 탑승 단추가 사라져야 한다")
        XCTAssertTrue(app.staticTexts["Until you get off"].exists, "내릴 때까지 남은 것")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "7 stops to Sadang.*")).count > 0, "서울역→사당 7정거장을 센다")
    }

    /// 지역 칩으로 부산을 골라 부산 안의 경로를 찾는다.
    func testBusanRouteViaRegionChip() {
        let app = start()
        app.buttons["card.departure"].tap()
        let busan = app.buttons["Busan"]
        XCTAssertTrue(busan.waitForExistence(timeout: 5))
        busan.tap()
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("Seomyeon")
        let cell = app.cells.containing(.staticText, identifier: "Seomyeon").firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 5), "부산 서면이 검색돼야 한다")
        cell.tap()
        XCTAssertTrue(QAFlow.pick(app, card: "card.destination", query: "Haeundae", name: "Haeundae"))
        XCTAssertTrue(app.buttons["journey.start"].waitForExistence(timeout: 10), "부산 경로")
        let stations = routeStations(app)
        XCTAssertTrue(stations.contains { $0.contains("Seomyeon") } && stations.contains { $0.contains("Haeundae") }, "\(stations)")
    }

    /// 지도에서 역을 눌러 목적지로 고른다.
    func testPickDestinationOnMap() {
        let app = start()
        XCTAssertTrue(QAFlow.pick(app, card: "card.departure", query: "Hapjeong", name: "Hapjeong"))
        app.buttons["card.destination"].tap()
        let map = app.buttons["search.map"]
        XCTAssertTrue(map.waitForExistence(timeout: 5))
        app.buttons["Seoul/Gyeonggi"].tap()   // 앞 시험이 고른 지역에 기대지 않게
        map.tap()
        let mapView = app.maps.firstMatch
        XCTAssertTrue(mapView.waitForExistence(timeout: 10))
        sleep(2)
        QA.dump(app, "map")
        // 지도 위 역 표시(서울역)를 누른다.
        let picked = "Seoul Station"
        let pin = app.buttons.matching(NSPredicate(format: "label == %@ AND identifier == ''", picked)).firstMatch
        XCTAssertTrue(pin.waitForExistence(timeout: 5), "지도에 서울역 표시")
        pin.tap()
        sleep(2)
        QA.dump(app, "map-after-tap")
        let choose = app.buttons["Choose this station"]
        XCTAssertTrue(choose.waitForExistence(timeout: 5), "역을 누르면 '이 역 고르기' 가 나와야 한다")
        choose.tap()
        XCTAssertTrue(app.buttons["journey.start"].waitForExistence(timeout: 10), "지도에서 고른 역으로 경로가 나와야 한다")
        XCTAssertTrue(routeStations(app).contains { $0.contains(picked) }, "경로 도착역이 지도에서 고른 \(picked) 여야 한다: \(routeStations(app))")
    }

    /// 무료 사용자에게 출구 안내는 Pro 안내(가격 · 복원 · 닫기)로 이어지고, 닫으면 경로 화면으로 돌아온다.
    func testExitGuideOffersProForFreeUser() {
        let app = start()
        XCTAssertTrue(QAFlow.pick(app, card: "card.departure", query: "Seoul Station", name: "Seoul Station"))
        XCTAssertTrue(QAFlow.pick(app, card: "card.destination", query: "Gangnam", name: "Gangnam"))
        XCTAssertTrue(app.buttons["journey.start"].waitForExistence(timeout: 10))
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Exit guide'")).firstMatch.tap()
        sleep(2)
        QA.dump(app, "exit-guide")
        let unlock = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Unlock'")).firstMatch
        if unlock.waitForExistence(timeout: 5) {
            XCTAssertTrue(app.buttons["Restore Purchase"].exists, "구매 복원")
            app.buttons["Not Now"].tap()
            XCTAssertTrue(app.buttons["journey.start"].waitForExistence(timeout: 5), "닫으면 경로 화면으로")
        } else {
            // Pro 인 기기면 출구 안내가 바로 보여야 한다.
            XCTAssertTrue(app.staticTexts["Exit 1"].exists || app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Exit 1'")).count > 0, "출구 안내 내용")
        }
    }
}

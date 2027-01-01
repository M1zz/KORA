//
//  QAHelpers.swift
//  QA 시험이 함께 쓰는 도움 함수.
//

import XCTest

enum QA {
    /// 앱을 켠다. language 는 앱 안 표시 언어("english" · "korean"), locale 은 기기 언어 인자.
    static func launch(language: String?,
                       onboardingDone: Bool = true,
                       appleLanguage: String? = nil,
                       appleLocale: String? = nil,
                       extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        var args = [
            "-kora.hasCompletedOnboarding", onboardingDone ? "YES" : "NO",
            "-kora.whatsNew.lastSeenVersion", "9999",
            "-KoreaNaviUITest",
        ]
        if let language { args += ["-kora.display_language", language] }
        if let appleLanguage { args += ["-AppleLanguages", "(\(appleLanguage))"] }
        if let appleLocale { args += ["-AppleLocale", appleLocale] }
        app.launchArguments += args + extra
        app.launch()
        return app
    }

    /// 다시 켤 때: 저장 유지 시험은 언어 인자 말고는 아무것도 덮어쓰지 않는다.
    static func relaunchPlain(_ app: XCUIApplication) {
        app.terminate()
        app.launch()
    }

    /// 시스템 권한 알림(위치 · 알림 등)을 닫는다 — 허용하지 않는 쪽으로.
    static func dismissAlerts(_ app: XCUIApplication, timeout: TimeInterval = 2) {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for _ in 0..<3 {
            let alert = springboard.alerts.firstMatch
            guard alert.waitForExistence(timeout: timeout) else { return }
            let candidates = ["Don’t Allow", "Don't Allow", "허용 안 함", "Allow Once", "한 번 허용"]
            var tapped = false
            for c in candidates where alert.buttons[c].firstMatch.exists {
                print("QA-ALERT:", alert.label, "→", c)
                alert.buttons[c].firstMatch.tap(); tapped = true; break
            }
            sleep(1)
            if !tapped { alert.buttons.element(boundBy: 0).tap() }
        }
    }

    /// 첫 화면의 팁 말풍선을 빈 곳을 눌러 닫는다.
    static func dismissTip(_ app: XCUIApplication) {
        let popovers = app.otherElements["PopoverDismissRegion"]
        if popovers.exists { popovers.tap(); return }
        let tip = app.staticTexts["Switch language"]
        let tipKo = app.staticTexts["언어 바꾸기"]
        if tip.waitForExistence(timeout: 3) || tipKo.exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
            sleep(1)
        }
    }

    static func dump(_ app: XCUIApplication, _ name: String) {
        print("QADUMP-BEGIN \(name)\n\(app.debugDescription)\nQADUMP-END \(name)")
        attach(app, name)
    }

    static func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        XCTContext.runActivity(named: "shot \(name)") { $0.add(shot) }
    }
}

/// 사용자 흐름 도움 함수(영어 표시 기준).
enum QAFlow {
    /// 카드를 눌러 역 검색 시트를 열고, 검색어를 친 뒤 그 이름의 첫 줄을 고른다.
    @discardableResult
    static func pick(_ app: XCUIApplication, card: String, query: String, name: String) -> Bool {
        let c = app.buttons[card]
        guard c.waitForExistence(timeout: 10) else { return false }
        c.tap()
        let search = app.searchFields.firstMatch
        guard search.waitForExistence(timeout: 5) else { return false }
        search.tap()
        search.typeText(query)
        guard let row = row(app, name: name) else { return false }
        row.tap()
        // 시트가 닫힐 때까지
        let gone = NSPredicate(format: "exists == false")
        let exp = XCTNSPredicateExpectation(predicate: gone, object: search)
        _ = XCTWaiter.wait(for: [exp], timeout: 5)
        return true
    }

    /// 검색 결과에서 그 역의 줄('Haeundae, 해운대, Busan Line 2' 꼴 단추). 명소 카드('… Exit 5 · …')와 최근 칩은 뺀다.
    static func row(_ app: XCUIApplication, name: String) -> XCUIElement? {
        let list = app.cells.buttons
        let notPlace = "NOT label CONTAINS ' · ' AND identifier != 'chip.recent'"
        let byName = list.matching(NSPredicate(format: "(label BEGINSWITH %@ OR label CONTAINS %@) AND \(notPlace)", name + ", ", ", " + name + ", ")).firstMatch
        return byName.waitForExistence(timeout: 5) ? byName : nil
    }

    /// 여정을 끝낼지 되묻는 창이 뜨면 끝내기를 누른다.
    static func confirmEnd(_ app: XCUIApplication) {
        let confirm = app.buttons.matching(NSPredicate(format: "label == 'End guidance' AND identifier != 'journey.end' AND NOT identifier BEGINSWITH 'slider.'")).firstMatch
        if confirm.waitForExistence(timeout: 2) { confirm.tap() }
    }

    /// 탑승 전 화면의 말풍선을 닫고 탑승 단추를 끝까지 민다.
    static func slide(_ app: XCUIApplication, _ id: String = "slider.board") {
        let tip = app.buttons["xmark.circle.fill"].firstMatch
        if tip.waitForExistence(timeout: 2) { tip.tap(); sleep(1) }
        let slider = app.buttons[id]
        slider.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5))
            .press(forDuration: 0.3, thenDragTo: slider.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5)))
    }
}

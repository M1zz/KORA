//
//  KoreaNaviTests.swift
//  KoreaNaviTests
//
//  핵심 로직 시험 — 길찾기 · 막차 시각 표기 · 새로 생긴 것/사용법 안내 노출 규칙 · LeeoKit 계약 · 명소 → 역.
//

import XCTest
import UIKit
import LeeoKit
import TrainBoardKit
import CoreLocation
import CoreSpotlight
@testable import KoreaNavi

final class KoreaNaviSpecTests: XCTestCase {
    /// 부트스트랩의 DEBUG 감사와 별개로, 계약이 배포 가능한 상태인지 시험이 지킨다.
    func testPreflightIsReleasable() {
        let report = LeeoPreflight.audit(KoreaNaviSpec.self)
        XCTAssertTrue(report.isReleasable, "\(report)")
    }

    func testRemoteFlagNamesAreUnique() {
        let names = KoreaNaviFlag.allCases.map(\.rawValue)
        XCTAssertEqual(Set(names).count, names.count)
    }
}

final class FirstRideGuideTests: XCTestCase {
    /// 안내는 여섯 단계이고, 제목과 단계 문구가 모든 언어에 채워져 있다.
    func testSixStepsFilledInEveryLanguage() {
        XCTAssertEqual(FirstRideGuide.steps.count, 6)
        XCTAssertEqual(Set(FirstRideGuide.steps.map(\.id)).count, 6)
        let texts = [NavLoc.firstRideTitle] + FirstRideGuide.steps.flatMap { [$0.title, $0.detail] }
        for lang in StationLanguage.allCases {
            for text in texts {
                let value = text.resolved(lang).trimmingCharacters(in: .whitespacesAndNewlines)
                XCTAssertFalse(value.isEmpty, "\(lang) \(text.ko)")
            }
        }
    }
}

final class RouteFindingTests: XCTestCase {
    func testDirectRouteOnOneLine() throws {
        // 2호선 한 줄: 홍대입구 → 강남
        let journeys = MetroLineData.findAnyJourneys(from: "홍대입구", to: "강남")
        let first = try XCTUnwrap(journeys.first)
        XCTAssertEqual(first.segments.first?.stations.first, "홍대입구")
        XCTAssertEqual(first.segments.last?.stations.last, "강남")
    }

    func testRouteWithTransferEndsAtDestination() throws {
        // 갈아타야 하는 길: 김포공항 → 명동
        let journeys = MetroLineData.findAnyJourneys(from: "김포공항", to: "명동")
        XCTAssertFalse(journeys.isEmpty)
        for j in journeys {
            XCTAssertEqual(j.segments.first?.stations.first, "김포공항")
            XCTAssertEqual(j.segments.last?.stations.last, "명동")
            // 구간이 이어진다 — 앞 구간의 내린 역이 다음 구간의 탄 역.
            for (a, b) in zip(j.segments, j.segments.dropFirst()) {
                XCTAssertEqual(a.stations.last, b.stations.first)
            }
        }
    }

    /// 2호선은 배열의 끝과 처음이 이어져 있다. 이음매(시청 ↔ 충정로)를 넘는 짧은 쪽으로 가야 한다.
    func testLine2LoopTakesTheShortWayAcrossTheSeam() throws {
        let oneStop = try XCTUnwrap(MetroLineData.findAnyJourneys(from: "시청", to: "충정로").first)
        XCTAssertEqual(oneStop.segments.first?.stations, ["시청", "충정로"])
        let short = try XCTUnwrap(MetroLineData.findAnyJourneys(from: "홍대입구", to: "시청").first)
        XCTAssertEqual(short.segments.count, 1)
        XCTAssertLessThan(short.segments[0].stations.count, 10)
        XCTAssertEqual(short.segments[0].stations.last, "시청")
    }

    func testSameStationHasNoRoute() {
        XCTAssertTrue(MetroLineData.findAnyJourneys(from: "서울역", to: "서울역").isEmpty)
    }

    func testLine1RunsThroughJongnoAndCityHall() throws {
        // 1호선 서울역 → 동대문은 시청·종각·종로3가·종로5가를 지난다 (예전에는 세 역이 빠져 있었다).
        let route = try XCTUnwrap(MetroLineData.line1.routes.first)
        let i = try XCTUnwrap(route.stations.firstIndex(of: "동대문"))
        XCTAssertEqual(Array(route.stations[i...(i + 5)]), ["동대문", "종로5가", "종로3가", "종각", "시청", "서울역"])
        // 시청에서 1호선과 2호선이 만난다.
        XCTAssertTrue(MetroLineData.linesContaining("시청").contains(1))
    }
}

final class LastTrainClockTests: XCTestCase {
    /// 서울 0시 46분 — 언어마다 그 나라 시각 표기로.
    private var deadline: LastTrainService.Deadline {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Seoul")!
        let date = c.date(from: DateComponents(year: 2026, month: 10, day: 18, hour: 0, minute: 46))!
        return LastTrainService.Deadline(station: "강남", date: date)
    }

    func testEnglishUsesTwelveHourClock() {
        let s = deadline.clock(.english)
        XCTAssertTrue(s.contains("12:46"), s)
        XCTAssertTrue(s.contains("AM"), s)
    }

    func testGermanUsesTwentyFourHourClock() {
        let s = deadline.clock(.german)
        XCTAssertTrue(s.hasSuffix("0:46"), s)
        XCTAssertFalse(s.contains("AM") || s.contains("12:46"), s)
    }

    func testClockIsSeoulTimeWhateverTheDeviceZone() {
        // 기기 시간대와 관계없이 서울 시각이어야 한다(여행자 폰이 고향 시간대여도).
        XCTAssertTrue(deadline.clock(.korean).contains("12:46") || deadline.clock(.korean).contains("0:46"),
                      deadline.clock(.korean))
    }
}

final class FirstRunTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "KoreaNaviTests.firstRun"

    override func setUp() {
        super.setUp()
        UserDefaults().removePersistentDomain(forName: suite)
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        UserDefaults().removePersistentDomain(forName: suite)
        super.tearDown()
    }

    private let notes: [String: [KoreaNaviWhatsNew.Item]] = [
        "2.0.0": [KoreaNaviWhatsNew.Item(symbol: "star", text: .whatsNew1)],
    ]

    func testFirstInstallDoesNotShowWhatsNew() {
        XCTAssertFalse(KoreaNaviWhatsNew.shouldPresent(isFirstLaunch: true, defaults: defaults,
                                                  version: "2.0.0", notes: notes))
        // 같은 버전으로 다시 열어도 뜨지 않는다.
        XCTAssertFalse(KoreaNaviWhatsNew.shouldPresent(isFirstLaunch: false, defaults: defaults,
                                                  version: "2.0.0", notes: notes))
    }

    func testUpdateShowsOnceUntilSeen() {
        defaults.set("1.9.0", forKey: KoreaNaviWhatsNew.lastSeenKey)
        XCTAssertTrue(KoreaNaviWhatsNew.shouldPresent(isFirstLaunch: false, defaults: defaults,
                                                 version: "2.0.0", notes: notes))
        KoreaNaviWhatsNew.markSeen(defaults: defaults, version: "2.0.0")
        XCTAssertFalse(KoreaNaviWhatsNew.shouldPresent(isFirstLaunch: false, defaults: defaults,
                                                  version: "2.0.0", notes: notes))
    }

    func testVersionWithoutNotesShowsNothing() {
        defaults.set("1.9.0", forKey: KoreaNaviWhatsNew.lastSeenKey)
        XCTAssertFalse(KoreaNaviWhatsNew.shouldPresent(isFirstLaunch: false, defaults: defaults,
                                                  version: "2.0.1", notes: notes))
    }

    func testExistingUsersSkipOnboarding() {
        KoreaNaviOnboarding.markDoneForExistingUsers(launchCount: 5, defaults: defaults)
        XCTAssertTrue(defaults.bool(forKey: KoreaNaviOnboarding.completedKey))
    }

    func testNewUsersStillSeeOnboarding() {
        KoreaNaviOnboarding.markDoneForExistingUsers(launchCount: 1, defaults: defaults)
        XCTAssertNil(defaults.object(forKey: KoreaNaviOnboarding.completedKey))
    }
}

final class TrainBoardJudgeTests: XCTestCase {
    /// 9호선: 신논현 → 노량진 (서쪽, 김포공항·개화 방향). 둘 다 급행역.
    private func judge(from boarding: String, to destination: String) -> TrainBoardJudge {
        let stations = MetroLineData.line9.routes[0].stations
        let bi = stations.firstIndex(of: boarding)!, di = stations.firstIndex(of: destination)!
        let forward = di < bi ? Set(stations[...di]) : Set(stations[di...])
        let backward = Set(stations).subtracting(forward).subtracting([boarding])
        return TrainBoardJudge(forward: forward, backward: backward,
                               boarding: boarding, destination: destination,
                               services: [MetroLineData.line9Express])
    }

    func testLocalTrainBoardsAnywhere() {
        let j = judge(from: "신논현", to: "흑석")
        XCTAssertEqual(j.judge(row: "일반 개화행"), .board(matched: "개화"))
    }

    func testExpressBetweenExpressStopsBoards() {
        let j = judge(from: "신논현", to: "노량진")
        XCTAssertEqual(j.judge(row: "급행 김포공항"), .board(matched: "김포공항"))
    }

    func testExpressSkippingDestinationIsCaught() {
        // 흑석은 급행이 서지 않는다.
        let j = judge(from: "신논현", to: "흑석")
        XCTAssertEqual(j.judge(row: "급행 김포공항행"), .skipsStop(serviceWord: "급행", station: "흑석"))
    }

    func testExpressSkippingBoardingIsCaught() {
        let j = judge(from: "언주", to: "노량진")
        XCTAssertEqual(j.judge(row: "급행 김포공항"), .skipsStop(serviceWord: "급행", station: "언주"))
    }

    func testWrongDirectionStaysWrongEvenForExpress() {
        let j = judge(from: "신논현", to: "흑석")
        XCTAssertEqual(j.judge(row: "급행 중앙보훈병원"), .wrongDirection(matched: "중앙보훈병원"))
    }

    func testExpressBusTerminalIsNotAnExpressTrain() {
        // 고속터미널의 영어 이름에 Express 가 들어 있어도 급행으로 보지 않는다.
        let j = judge(from: "신논현", to: "흑석")
        XCTAssertEqual(j.judge(row: "Express Bus Terminal 고속터미널 개화"), .board(matched: "개화"))
    }

    func testTopRowOfTheBoardDecides() {
        // 전광판 첫 줄이 다음 열차다. 첫 줄 급행(흑석 통과), 둘째 줄 일반.
        let boxes: [TrainBoardJudge.TextBox] = [
            .init(text: "일반", minY: 0.40, maxY: 0.50, minX: 0.1),
            .init(text: "김포공항", minY: 0.41, maxY: 0.49, minX: 0.3),
            .init(text: "김포공항", minY: 0.61, maxY: 0.69, minX: 0.3),
            .init(text: "급행", minY: 0.60, maxY: 0.70, minX: 0.1),
        ]
        let rows = TrainBoardJudge.rows(from: boxes)
        XCTAssertEqual(rows, ["급행 김포공항", "일반 김포공항"])
        let j = judge(from: "신논현", to: "흑석")
        XCTAssertEqual(j.judge(rows: rows), .skipsStop(serviceWord: "급행", station: "흑석"))
        XCTAssertEqual(j.judge(rows: Array(rows.dropFirst())), .board(matched: "김포공항"))
    }

    /// 수인분당선 미금 → 도곡(대치동 가는 길). 방면 표지판에는 "왕십리 · 수내 · 서현" 이 함께 적혀 있다:
    /// 종점만이 아니라 가는 길의 역 이름도 맞는 방향이다. (사용자 제보, 2026-12)
    func testStationsOnTheWayAreTheRightDirection() throws {
        let journeys = MetroLineData.findAnyJourneys(from: "미금", to: "도곡")
        let seg = try XCTUnwrap(journeys.first { $0.segments.count == 1 }?.segments[0])
        let m = seg.directionMarkers
        let judge = TrainBoardJudge(forward: m.forward, backward: m.backward, nextStop: m.nextStop,
                                    boarding: "미금", destination: "도곡")
        XCTAssertEqual(judge.judge(row: "왕십리 수내 서현"), .board(matched: "왕십리"))
        XCTAssertEqual(judge.judge(row: "왕십리"), .board(matched: "왕십리"))
        XCTAssertEqual(judge.judge(row: "수내"), .board(matched: "수내"))
        XCTAssertEqual(judge.judge(row: "서현 방면"), .board(matched: "서현"))
        XCTAssertEqual(judge.judge(row: "정자"), .board(matched: "정자"))
        // 반대쪽
        if case .wrongDirection? = judge.judge(row: "오리 죽전 수원") {} else { XCTFail("반대쪽 역을 알아채지 못했다") }
        XCTAssertEqual(judge.judge(row: "인천"), .wrongDirection(matched: "인천"))
        // 사이 역에서 끝나는 열차는 내릴 역까지 안 간다
        XCTAssertEqual(judge.judge(row: "수내행"), .wrongDirection(matched: "수내행"))
        // 역 이름 표지판: 양쪽 이웃이 다 적혀 있으면 가릴 수 없다
        XCTAssertEqual(judge.judge(row: "오리 미금 정자"), .ambiguous)
    }

    func testStationSignNamingBothNeighboursIsAmbiguous() {
        let j = TrainBoardJudge(forward: ["개화"], backward: ["언주", "중앙보훈병원"], nextStop: ["사평"])
        XCTAssertEqual(j.judge(row: "← 사평 | 신논현 | 언주 →"), .ambiguous)
    }
}

final class AttractionDataTests: XCTestCase {
    private let all = KoreaNaviAttractions.all

    func testDataLoads() {
        XCTAssertGreaterThanOrEqual(all.count, 60)
        let ids = all.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count, "id 가 겹친다")
    }

    func testEveryStationExistsInLineData() {
        let names = Set(MetroLineData.allStationNames)
        for a in all {
            XCTAssertFalse(a.stations.isEmpty, a.id)
            for s in a.stations {
                XCTAssertTrue(names.contains(s.station), "\(a.id): 노선 데이터에 없는 역 \(s.station)")
                XCTAssertNotNil(MetroLineData.stationCoordinates[s.station], "\(a.id): 좌표 없는 역 \(s.station)")
            }
        }
    }

    func testStationsBelongToTheAttractionsRegion() {
        for a in all {
            for s in a.stations {
                let regions = Set(MetroLineData.linesContaining(s.station).compactMap { num in
                    MetroLineData.seoulLines.first { $0.number == num }?.region
                })
                XCTAssertTrue(regions.contains(a.region.region), "\(a.id): \(s.station) 은 다른 권역")
            }
        }
    }

    func testCoordinatesAreInKoreaAndNearTheirStations() {
        for a in all {
            XCTAssertTrue((33.0...38.7).contains(a.lat) && (124.5...131.0).contains(a.lng), "\(a.id): 한국 밖 좌표")
            for s in a.stations {
                guard let c = MetroLineData.stationCoordinates[s.station] else { continue }
                // 태종대·해동용궁사처럼 역에서 버스를 타는 곳도 있어 넉넉하게. 위도·경도를 바꿔 적은 실수는 잡는다.
                XCTAssertLessThan(meters(a.lat, a.lng, c.lat, c.lng), 8000, "\(a.id): \(s.station) 에서 너무 멀다")
            }
        }
    }

    func testNamesAndExits() {
        let exitPattern = try? NSRegularExpression(pattern: "^[0-9]+(-[0-9]+)?$")
        for a in all {
            for key in ["ko", "ja", "en", "zh-Hans", "zh-Hant"] {
                let name = a.name[key] ?? ""
                XCTAssertFalse(name.isEmpty, "\(a.id): \(key) 이름 없음")
                XCTAssertFalse(name.contains("—") || name.contains(" - "), "\(a.id): 엠대시")
            }
            XCTAssertFalse(a.sources.isEmpty, "\(a.id): 출처 없음")
            for s in a.stations {
                for e in s.exits ?? [] {
                    let range = NSRange(e.startIndex..., in: e)
                    XCTAssertNotNil(exitPattern?.firstMatch(in: e, range: range), "\(a.id): 출구 번호 \(e)")
                }
                if let w = s.walk { XCTAssertTrue((1...30).contains(w), "\(a.id): 도보 \(w)분") }
            }
        }
    }

    private func meters(_ lat1: Double, _ lng1: Double, _ lat2: Double, _ lng2: Double) -> Double {
        CLLocation(latitude: lat1, longitude: lng1).distance(from: CLLocation(latitude: lat2, longitude: lng2))
    }
}

final class AttractionSearchTests: XCTestCase {
    func testCoexLeadsToSamseongAndBongeunsa() throws {
        for q in ["코엑스", "COEX", "coex", "コエックス", "별마당도서관"] {
            let coex = try XCTUnwrap(KoreaNaviAttractions.search(q).first, q)
            XCTAssertEqual(coex.id, "coex", q)
            let stations = coex.stations.map(\.station)
            XCTAssertTrue(stations.contains("삼성"), q)
            XCTAssertTrue(stations.contains("봉은사"), q)
        }
    }

    func testGyeongbokgungInEveryScript() {
        for q in ["경복궁", "Gyeongbokgung", "gyeongbokgung palace", "景福宮", "景福宫"] {
            XCTAssertTrue(KoreaNaviAttractions.search(q).contains { $0.id == "gyeongbokgung" }, q)
        }
    }

    func testIgnoresSpacesAndHyphens() {
        XCTAssertTrue(KoreaNaviAttractions.search("N 서울 타워").contains { $0.id == "n-seoul-tower" })
        XCTAssertTrue(KoreaNaviAttractions.search("myeong-dong").contains { $0.id == "myeongdong" })
    }

    func testSingleLatinLetterFindsNoPlace() {
        XCTAssertTrue(KoreaNaviAttractions.search("a").isEmpty)
        XCTAssertTrue(KoreaNaviAttractions.search("  ").isEmpty)
    }

    func testDetailLine() {
        let access = Attraction.Access(station: "삼성", exits: ["5", "6"], walk: 3)
        XCTAssertEqual(AttractionCard.detail(access, .korean), "5·6번 출구 · 도보 약 3분")
        XCTAssertEqual(AttractionCard.detail(access, .english), "Exits 5·6 · About 3 min walk")
        XCTAssertEqual(AttractionCard.detail(Attraction.Access(station: "삼성", exits: ["5"], walk: nil), .japanese), "5番出口")
        XCTAssertNil(AttractionCard.detail(Attraction.Access(station: "삼성", exits: nil, walk: nil), .korean))
    }

    /// 명소에 적은 사진 이름은 모두 에셋에 있다 — 이름이 틀리면 카드 머리가 빈칸이 된다.
    func testAttractionPhotosExist() {
        let photos = KoreaNaviAttractions.all.compactMap(\.photo)
        XCTAssertGreaterThanOrEqual(photos.count, 20)
        for name in photos {
            XCTAssertNotNil(UIImage(named: name), name)
        }
    }
}

final class StationSearchTests: XCTestCase {
    /// "성수역"처럼 끝에 "역"을 붙여 쳐도 찾는다 (제보: "역"까지 치면 결과가 없었다).
    func testTrailingStationWordIsIgnored() {
        XCTAssertTrue(MetroLineData.stationMatches("성수", query: "성수역"))
        XCTAssertTrue(MetroLineData.stationMatches("성수", query: "성수"))
        XCTAssertTrue(MetroLineData.stationMatches("성수", query: "Seongsu Station"))
        XCTAssertTrue(MetroLineData.stationMatches("성수", query: " seongsu "))
        XCTAssertFalse(MetroLineData.stationMatches("성수", query: "강남역"))
    }

    /// 이름에 "역"이 든 역 · "역"으로 시작하는 역은 그대로 찾는다.
    func testStationWordInsideName() {
        XCTAssertTrue(MetroLineData.stationMatches("서울역", query: "서울역"))
        XCTAssertTrue(MetroLineData.stationMatches("역삼", query: "역"))
        XCTAssertTrue(MetroLineData.stationMatches("역삼", query: "역삼역"))
        XCTAssertFalse(MetroLineData.stationMatches("성수", query: "역"))
    }

    /// 조금이라도 걸리면 찾는다: 치는 중인 한글 · 초성 · 오타 · 옛 로마자 · 이름보다 긴 검색어.
    func testLooseMatches() {
        let all = MetroLineData.allStationNames
        func top(_ q: String, _ n: Int = 5) -> [String] { Array(StationSearch.rank(all, query: q).prefix(n)) }
        XCTAssertEqual(top("성수").first, "성수")
        XCTAssertTrue(top("성ㅅ").contains("성수"), "\(top("성ㅅ"))")
        XCTAssertTrue(top("성수여").contains("성수"))
        XCTAssertTrue(top("읻").contains("이대"))
        XCTAssertTrue(top("ㅎㄷㅇㄱ").contains("홍대입구"))
        XCTAssertTrue(top("선수").contains("성수"), "\(top("선수"))")
        XCTAssertTrue(top("간남").contains("강남"))
        XCTAssertTrue(top("성수동").contains("성수"))
        XCTAssertTrue(top("Kangnam").contains("강남"))   // 맨 위는 공식 표기가 Kangnam Univ. 인 강남대
        XCTAssertEqual(top("Chamsil").first, "잠실")
        XCTAssertTrue(top("gangnm").contains("강남"))
        XCTAssertTrue(top("Hongik University").contains("홍대입구"))
        XCTAssertTrue(top("ほんでいっく").contains("홍대입구"))
        XCTAssertTrue(top("江南").contains("강남"))
        XCTAssertTrue(StationSearch.rank(all, query: "zzzzqqq").isEmpty)
    }

    /// 검색 버튼: 이름이 똑같은 역이 하나면 비슷한 역이 더 있어도 바로 고른다.
    func testConfidentPick() {
        let all = MetroLineData.allStationNames
        XCTAssertEqual(StationSearch.confidentPick(StationSearch.rank(all, query: "성수역"), query: "성수역"), "성수")
        XCTAssertNil(StationSearch.confidentPick(StationSearch.rank(all, query: "서울"), query: "서울"))
    }

    /// 8호선 남위례(복정 ↔ 산성)가 노선 · 좌표 · 이름 표에 다 있다 (제보: 역이 없었다).
    func testNamwiryeIsOnLine8() throws {
        let stations = try XCTUnwrap(MetroLineData.line8.routes.first?.stations)
        let idx = try XCTUnwrap(stations.firstIndex(of: "남위례"))
        XCTAssertEqual(stations[idx - 1], "복정")
        XCTAssertEqual(stations[idx + 1], "산성")
        XCTAssertNotNil(MetroLineData.stationCoordinates["남위례"])
        XCTAssertEqual(MetroLineData.displayName(for: "남위례", language: .english), "Namwirye")
        XCTAssertFalse(MetroLineData.findAnyJourneys(from: "남위례", to: "잠실").isEmpty)
    }
}

final class DirectionScanDecisionTests: XCTestCase {
    /// 볼 순서: 지금 구간 → 뒤 구간들 → 지나온 구간들.
    func testOrderStartsAtPreferred() {
        XCTAssertEqual(DirectionScanDecision.order(count: 3, preferred: 1), [1, 2, 0])
        XCTAssertEqual(DirectionScanDecision.order(count: 3, preferred: 0), [0, 1, 2])
        XCTAssertEqual(DirectionScanDecision.order(count: 2, preferred: 9), [1, 0])
        XCTAssertTrue(DirectionScanDecision.order(count: 0, preferred: 0).isEmpty)
    }

    /// 환승역: 지금 구간에는 반대 방향으로, 다음 구간에는 맞는 방향으로 걸리면 맞는 구간을 고른다.
    func testBoardOnAnySegmentWins() {
        let d = DirectionScanDecision.decide([
            (0, .wrongDirection(matched: "서울역")),
            (1, .board(matched: "오이도")),
        ])
        XCTAssertEqual(d?.target, 1)
        XCTAssertEqual(d?.verdict, .board(matched: "오이도"))
    }

    /// 두 구간 다 맞으면 먼저 보는 구간(지금 구간).
    func testPreferredSegmentWinsATie() {
        let d = DirectionScanDecision.decide([
            (1, .board(matched: "사당")),
            (0, .board(matched: "사당")),
        ])
        XCTAssertEqual(d?.target, 1)
    }

    func testFallsBackToSkipsThenWrongThenAmbiguous() {
        XCTAssertEqual(DirectionScanDecision.decide([
            (0, .wrongDirection(matched: "개화")), (1, .skipsStop(serviceWord: "급행", station: "사평")),
        ])?.target, 1)
        XCTAssertEqual(DirectionScanDecision.decide([(0, nil), (1, .wrongDirection(matched: "개화"))])?.target, 1)
        XCTAssertEqual(DirectionScanDecision.decide([(0, .ambiguous), (1, nil)])?.verdict, .ambiguous)
        XCTAssertNil(DirectionScanDecision.decide([(0, nil), (1, nil)]))
    }
    /// 9호선 여의도 → 고속터미널: 급행이 두 역 다 서니 "급행도 타도 된다".
    /// 여의도 → 사평: 급행은 사평을 건너뛴다. 급행이 안 적힌 줄은 그냥 타세요.
    func testExpressOKWhenItStopsAtBoth() {
        let toward = ["고속터미널", "신논현", "중앙보훈병원"]
        let ok = TrainBoardJudge(forward: Set(toward), backward: ["개화", "김포공항"],
                                 boarding: "여의도", destination: "고속터미널",
                                 services: [MetroLineData.line9Express])
        let express = ok.judgeWithService(rows: ["급행 중앙보훈병원 전역출발"])
        XCTAssertEqual(express?.verdict, .board(matched: "중앙보훈병원"))
        XCTAssertEqual(express?.serviceWord, "급행")

        let local = ok.judgeWithService(rows: ["일반 중앙보훈병원 전역출발"])
        XCTAssertEqual(local?.verdict, .board(matched: "중앙보훈병원"))
        XCTAssertNil(local?.serviceWord)

        let skip = TrainBoardJudge(forward: ["사평", "중앙보훈병원"], backward: ["개화"],
                                   boarding: "여의도", destination: "사평",
                                   services: [MetroLineData.line9Express])
        XCTAssertEqual(skip.judgeWithService(rows: ["급행 중앙보훈병원"])?.verdict,
                       .skipsStop(serviceWord: "급행", station: "사평"))
        XCTAssertNil(skip.judgeWithService(rows: ["급행 중앙보훈병원"])?.serviceWord)
    }
}

/// Siri "강남까지 다음 열차 몇 분?" — 실시간이 없어도 시간표로 답한다.
final class SiriNextTrainTests: XCTestCase {
    func testSpokenOriginWins() {
        XCTAssertEqual(KoreaNaviNextTrain.origin(KoreaNaviStationEntity(id: "잠실")), "잠실")
    }

    func testTimetableAnswersForASeoulRoute() throws {
        let seg = try XCTUnwrap(MetroLineData.findAnyJourneys(from: "잠실", to: "강남").first?.segments.first)
        XCTAssertEqual(seg.stations.first, "잠실")
        let timing = try XCTUnwrap(SubwayScheduleService.timing(for: seg))
        XCTAssertGreaterThanOrEqual(timing.minutesUntilArrival, 0)
    }
}

final class SpotlightTests: XCTestCase {
    /// 최근에 간 역은 한글로도 영어로도 검색되고, 누르면 그 역이 나온다.
    func testRecentStationIsSearchableInEveryLanguage() {
        let item = KoreaNaviSpotlight.item(for: "강남", language: .english)
        XCTAssertTrue(item.attributeSet.keywords?.contains("강남") == true)
        XCTAssertTrue(item.attributeSet.keywords?.contains("Gangnam") == true)
        XCTAssertEqual(item.attributeSet.contentDescription?.isEmpty, false)

        let activity = NSUserActivity(activityType: CSSearchableItemActionType)
        activity.userInfo = [CSSearchableItemActivityIdentifier: item.uniqueIdentifier]
        XCTAssertEqual(KoreaNaviSpotlight.station(from: activity), "강남")
    }
}

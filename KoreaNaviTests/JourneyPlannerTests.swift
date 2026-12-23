import XCTest
import TrainBoardKit
@testable import KoreaNavi

/// 경로 찾기: 걸리는 시간으로 고르고, 고를 만한 다른 길을 함께 내놓는다.
final class JourneyPlannerTests: XCTestCase {
    private func check(_ j: TransferJourney, from: String, to: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(j.segments.first?.stations.first, from, file: file, line: line)
        XCTAssertEqual(j.segments.last?.stations.last, to, file: file, line: line)
        for (a, b) in zip(j.segments, j.segments.dropFirst()) {
            XCTAssertEqual(a.stations.last, b.stations.first, "끊긴 환승", file: file, line: line)
        }
    }

    /// 첫째가 가장 빠르고, 나머지는 시간순.
    func testSortedByTimeFastestFirst() throws {
        let js = MetroLineData.findAnyJourneys(from: "김포공항", to: "강남")
        XCTAssertGreaterThan(js.count, 1, "고를 길이 여럿 있어야 한다")
        for j in js { check(j, from: "김포공항", to: "강남") }
        XCTAssertEqual(js.map(\.estimatedMinutes), js.map(\.estimatedMinutes).sorted())
    }

    /// 갈아타지 않는 길이 있어도, 훨씬 빠른 환승 길이 있으면 그 길이 먼저.
    /// 2호선 홍대입구 → 잠실은 한 줄로 가지만, 거꾸로 도는 길처럼 먼 길을 고르지 않는다.
    func testDirectLineIsNotForcedWhenSlower() throws {
        let js = MetroLineData.findAnyJourneys(from: "시청", to: "충정로")
        XCTAssertEqual(js.first?.segments.first?.stations, ["시청", "충정로"])
    }

    /// 세 번 갈아타야 닿는 곳도 찾는다 (예전에는 두 번까지만 찾았다).
    func testFindsRoutesNeedingManyTransfers() {
        let names = MetroLineData.seoulLines.filter { $0.region == .capital }.flatMap { $0.routes.flatMap(\.stations) }
        let unique = Array(Set(names)).sorted()
        var rng = SeededRandom(seed: 7)
        var failures: [String] = []
        for _ in 0..<400 {
            let a = unique[Int(rng.next() % UInt64(unique.count))], b = unique[Int(rng.next() % UInt64(unique.count))]
            guard a != b else { continue }
            let js = MetroLineData.findAnyJourneys(from: a, to: b)
            if js.isEmpty { failures.append("\(a)→\(b)"); continue }
            for j in js { check(j, from: a, to: b) }
        }
        XCTAssertTrue(failures.isEmpty, "길을 못 찾음: \(failures.prefix(10))")
    }
}

/// 1호선 급행 · 공항철도 직통: 서는 역 이름이 노선 자료와 맞고, 타도 되는지를 맞게 가른다.
final class ExpressServiceTests: XCTestCase {
    func testEveryExpressStopIsOnItsRoute() {
        for line in MetroLineData.seoulLines {
            for route in line.routes {
                for service in route.services {
                    // 앱의 노선 자료에 아직 없는 역은 여기서 걸린다.
                    XCTAssertEqual(service.stops.subtracting(route.stations), [], "\(line.name) \(route.label)")
                }
            }
        }
    }

    private func judge(_ service: TrainService, from: String, to: String, toward: String) -> TrainBoardJudge {
        TrainBoardJudge(forward: [to, toward], backward: [], boarding: from, destination: to, services: [service])
    }

    func testLine1Express() {
        let ok = judge(MetroLineData.line1IncheonExpress, from: "용산", to: "부평", toward: "동인천")
        XCTAssertEqual(ok.judgeWithService(rows: ["급행 동인천"])?.serviceWord, "급행")
        let skip = judge(MetroLineData.line1IncheonExpress, from: "용산", to: "부개", toward: "동인천")
        XCTAssertEqual(skip.judge(rows: ["급행 동인천"]), .skipsStop(serviceWord: "급행", station: "부개"))
        let suwon = judge(MetroLineData.line1SinchangExpress, from: "서울역", to: "수원", toward: "천안")
        XCTAssertEqual(suwon.judge(rows: ["천안 급행"]), .board(matched: "천안"))
        // 일부 급행만 서는 역은 선다고 하지 않는다.
        let maybe = judge(MetroLineData.line1SinchangExpress, from: "서울역", to: "의왕", toward: "천안")
        XCTAssertEqual(maybe.judge(rows: ["천안 급행"]), .skipsStop(serviceWord: "급행", station: "의왕"))
    }

    func testAirportDirectTrain() {
        let ok = judge(MetroLineData.line10Direct, from: "서울역", to: "인천공항1터미널", toward: "인천공항2터미널")
        XCTAssertEqual(ok.judgeWithService(rows: ["직통 인천공항2터미널"])?.serviceWord, "직통")
        let skip = judge(MetroLineData.line10Direct, from: "홍대입구", to: "인천공항1터미널", toward: "인천공항2터미널")
        XCTAssertEqual(skip.judge(rows: ["직통 인천공항2터미널"]), .skipsStop(serviceWord: "직통", station: "홍대입구"))
    }
}

/// 교통카드 요금 어림.
final class TransitFareTests: XCTestCase {
    private func fare(_ from: String, _ to: String) -> Int? {
        let js = MetroLineData.findAnyJourneys(from: from, to: to)
        return js.first.flatMap { TransitFare.won(for: $0, among: js) }
    }

    func testBaseByDistance() {
        XCTAssertEqual(TransitFare.base(km: 10), 1_550)
        XCTAssertEqual(TransitFare.base(km: 10.1), 1_650)
        XCTAssertEqual(TransitFare.base(km: 50), 2_350)
        XCTAssertEqual(TransitFare.base(km: 58.1), 2_550)
    }

    func testKnownFares() {
        XCTAssertEqual(fare("서울역", "종각"), 1_550)
        XCTAssertEqual(fare("신사", "광교"), 4_250, "신분당선 끝에서 끝")
        XCTAssertEqual(fare("서울역", "인천공항1터미널"), 4_750)
        XCTAssertEqual(fare("서울역", "인천공항2터미널"), 5_350)
    }

    func testSaysNothingWhenRulesAreUnknown() {
        XCTAssertNil(fare("서면", "해운대"))
        XCTAssertNil(fare("서울역", "천안"))
        XCTAssertNil(fare("서울역", "운서"))
    }
}

private struct SeededRandom {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}


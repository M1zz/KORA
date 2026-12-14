import XCTest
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


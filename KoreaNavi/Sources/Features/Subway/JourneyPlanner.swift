import Foundation

/// 경로 찾기: 역마다 노선별로 점을 두고, 한 정거장 가는 데 걸리는 시간과 갈아타는 데
/// 드는 시간을 더해 가장 빨리 닿는 길을 찾는다 (다익스트라).
///
/// 내놓는 길 (시간순, 최대 4개):
/// - 가장 빠른 길
/// - 환승이 적은 길 (갈아타기를 무겁게 쳐서 다시 찾는다)
/// - 가장 오래 타는 노선을 뺀 다른 길 (너무 돌아가지 않을 때만)
/// - 갈아타지 않고 한 노선으로 가는 길 (있고, 너무 느리지 않을 때)
enum JourneyPlanner {
    /// 갈아타기 한 번: 걷고 기다리는 시간.
    static let transferMinutes: Double = 8
    /// 같은 노선의 다른 갈래로 옮겨 타기 (5호선 강동에서 마천행 ↔ 하남행): 같은 승강장이라 짧다.
    static let branchChangeMinutes: Double = 3
    /// 다른 길은 가장 빠른 길보다 이만큼까지만 느려도 보여 준다.
    static let detourMinutes = 15

    static func journeys(from: String, to: String) -> [TransferJourney] {
        guard from != to else { return [] }
        let graph = Graph.shared
        var result: [TransferJourney] = []
        func add(_ j: TransferJourney?) {
            if let j, !result.contains(where: { $0.id == j.id }) { result.append(j) }
        }
        guard let fastest = graph.shortest(from: from, to: to, transferCost: transferMinutes) else { return [] }
        add(fastest)
        add(graph.shortest(from: from, to: to, transferCost: 30))
        if let main = fastest.segments.max(by: { $0.rideMinutes < $1.rideMinutes }),
           let other = graph.shortest(from: from, to: to, transferCost: transferMinutes, avoiding: [main.line.number]),
           other.estimatedMinutes <= fastest.estimatedMinutes + detourMinutes {
            add(other)
        }
        if result.count < 4, fastest.transferCount > 0,
           let direct = graph.shortest(from: from, to: to, transferCost: 10_000),
           direct.transferCount == 0,
           direct.estimatedMinutes <= fastest.estimatedMinutes + detourMinutes {
            add(direct)
        }
        return result
            .sorted { ($0.estimatedMinutes, $0.transferCount, $0.id) < ($1.estimatedMinutes, $1.transferCount, $1.id) }
            .prefix(4)
            .map { $0 }
    }

    /// 한 정거장(a → b) 걸리는 분. 서서 30초, 처음 1.5km 는 시속 36km, 그 뒤 시속 80km 남짓.
    /// 좌표가 없거나 이름이 같은 다른 도시 역이라 멀리 찍히면 2분으로 친다.
    static func hopMinutes(_ a: String, _ b: String) -> Double {
        let meters = hopMeters(a, b)
        guard meters > 0, meters < 40_000 else { return 2 }
        return 0.5 + min(meters, 1500) / 600 + max(meters - 1500, 0) / 1350
    }

    /// 두 역 좌표 사이의 직선 거리. 좌표가 없으면 0.
    static func hopMeters(_ a: String, _ b: String) -> Double {
        guard let p = MetroLineData.stationCoordinates[a], let q = MetroLineData.stationCoordinates[b] else { return 0 }
        return haversine(p.lat, p.lng, q.lat, q.lng)
    }

    private static func haversine(_ lat1: Double, _ lng1: Double, _ lat2: Double, _ lng2: Double) -> Double {
        let r = 6_371_000.0, rad = Double.pi / 180
        let dLat = (lat2 - lat1) * rad, dLng = (lng2 - lng1) * rad
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(lat1 * rad) * cos(lat2 * rad) * sin(dLng / 2) * sin(dLng / 2)
        return 2 * r * asin(min(1, sqrt(h)))
    }

    // MARK: - Graph

    private struct Node: Hashable {
        let line: Int    // seoulLines 의 자리
        let route: Int   // 그 노선의 routes 자리 (갈래)
        let index: Int   // 그 갈래의 stations 자리
    }

    private final class Graph {
        static let shared = Graph()

        let lines = MetroLineData.seoulLines
        /// 역 이름 → 그 역이 있는 모든 점.
        private var nodesByName: [String: [Node]] = [:]

        private init() {
            for (li, line) in lines.enumerated() {
                for (ri, route) in line.routes.enumerated() {
                    for (si, name) in route.stations.enumerated() {
                        nodesByName[name, default: []].append(Node(line: li, route: ri, index: si))
                    }
                }
            }
        }

        private func name(_ n: Node) -> String { lines[n.line].routes[n.route].stations[n.index] }

        private func neighbours(_ n: Node, transferCost: Double, avoiding: Set<Int>) -> [(Node, Double)] {
            let route = lines[n.line].routes[n.route]
            let count = route.stations.count
            let here = route.stations[n.index]
            var out: [(Node, Double)] = []
            for d in [-1, 1] {
                var j = n.index + d
                if route.isCircular { j = (j + count) % count }
                guard j >= 0, j < count, j != n.index else { continue }
                out.append((Node(line: n.line, route: n.route, index: j), JourneyPlanner.hopMinutes(here, route.stations[j])))
            }
            // 같은 이름의 역, 같은 권역에서만 (부산 시청 ↔ 서울 시청은 다른 역).
            let region = lines[n.line].region
            for m in nodesByName[here] ?? [] where m != n {
                let other = lines[m.line]
                guard other.region == region, !avoiding.contains(other.number) else { continue }
                if m.line == n.line {
                    guard m.route != n.route else { continue }
                    out.append((m, JourneyPlanner.branchChangeMinutes))
                } else {
                    out.append((m, transferCost))
                }
            }
            return out
        }

        func shortest(from: String, to: String, transferCost: Double, avoiding: Set<Int> = []) -> TransferJourney? {
            let usable: (Node) -> Bool = { !avoiding.contains(self.lines[$0.line].number) }
            let starts = (nodesByName[from] ?? []).filter(usable)
            let goals = Set((nodesByName[to] ?? []).filter(usable))
            guard !starts.isEmpty, !goals.isEmpty else { return nil }

            var dist: [Node: Double] = [:]
            var prev: [Node: Node] = [:]
            var heap = MinHeap<Node>()
            for s in starts {
                dist[s] = 0
                heap.push(s, 0)
            }
            var done = Set<Node>()
            var reached: Node?
            while let (d, n) = heap.pop() {
                guard done.insert(n).inserted else { continue }
                if goals.contains(n) { reached = n; break }
                for (m, w) in neighbours(n, transferCost: transferCost, avoiding: avoiding) where !done.contains(m) {
                    let nd = d + w
                    if nd < dist[m, default: .infinity] {
                        dist[m] = nd
                        prev[m] = n
                        heap.push(m, nd)
                    }
                }
            }
            guard var cur = reached else { return nil }
            var path = [cur]
            while let p = prev[cur] {
                path.append(p)
                cur = p
            }
            path.reverse()
            return journey(of: path)
        }

        /// 점의 길을 구간으로: 한 갈래를 이어 탄 점들이 한 구간. 갈아타는 이음은 구간이 되지 않는다.
        private func journey(of path: [Node]) -> TransferJourney? {
            var runs: [[Node]] = []
            for n in path {
                if let last = runs.last?.last, last.line == n.line, last.route == n.route {
                    runs[runs.count - 1].append(n)
                } else {
                    runs.append([n])
                }
            }
            var segments: [JourneySegment] = []
            for run in runs where run.count >= 2 {
                let line = lines[run[0].line]
                guard let seg = MetroLineData.findSegment(from: name(run[0]), to: name(run[run.count - 1]), lineNumber: line.number)
                else { return nil }
                // 같은 노선을 이어 탄 두 구간(갈래 바꿔 타기)이 한 열차로 가는 길이면 하나로 합친다.
                if let last = segments.last, last.line.number == line.number,
                   let merged = MetroLineData.findSegment(from: last.stations[0], to: seg.stations[seg.stations.count - 1], lineNumber: line.number),
                   merged.stations.count == last.stations.count + seg.stations.count - 1 {
                    segments[segments.count - 1] = merged
                } else {
                    segments.append(seg)
                }
            }
            return segments.isEmpty ? nil : TransferJourney(segments: segments)
        }
    }
}

extension JourneySegment {
    /// 이 구간을 타는 분 (모든 역에 서는 열차 기준).
    var rideMinutes: Double {
        zip(stations, stations.dropFirst()).reduce(0) { $0 + JourneyPlanner.hopMinutes($1.0, $1.1) }
    }
}

extension TransferJourney {
    /// 대략 걸리는 분: 타는 시간 + 갈아타기마다 걷고 기다리는 시간.
    var estimatedMinutes: Int {
        Int((segments.reduce(0) { $0 + $1.rideMinutes } + Double(transferCount) * JourneyPlanner.transferMinutes).rounded())
    }
}

// MARK: - 요금

/// 교통카드로 낼 어른 요금 어림. 2026-12-23 확인한 수도권 통합 요금(2025-06-28 부터):
/// 10km 까지 1,550원, 50km 까지 5km 마다 100원, 그 뒤 8km 마다 100원. 신분당선은 구간마다 별도 운임이 붙는다.
/// 규칙을 확인하지 못한 곳(다른 도시 · GTX-A · 의정부경전철 · 용인에버라인 · 수도권 밖 역 · 영종도 안)은 말하지 않는다.
enum TransitFare {
    /// 역 좌표를 이은 거리 → 실제 선로 거리. 1호선 62.4km · 27.0km 구간과 신분당선 33.4km 에 맞춘 값.
    private static let trackFactor = 1.05
    private static let unknownLines: Set<Int> = [14, 21, 22]
    private static let outsideCapital: Set<String> = [
        "성환", "직산", "두정", "천안", "봉명", "쌍용", "아산", "탕정", "배방", "온양온천", "신창",
        "굴봉산", "백양리", "강촌", "김유정", "남춘천", "춘천",
    ]
    /// 청라국제도시를 지나 공항까지 더 내는 돈 (서울역에서 4,750원 · 5,350원이 되게).
    private static let airportExtra = ["인천공항1터미널": 2_700, "인천공항2터미널": 3_300]
    private static let islandStops: Set<String> = ["영종", "운서", "공항화물청사", "인천공항1터미널", "인천공항2터미널"]

    /// 길마다의 요금. 교통카드는 어느 길로 갔는지 모르므로 거리는 가장 짧은 길로 세고, 별도 운임만 길마다 다르다.
    static func won(for journey: TransferJourney, among all: [TransferJourney]) -> Int? {
        guard let extra = extra(journey) else { return nil }
        let km = ([journey] + all).map(distance).min() ?? 0
        return base(km: km) + extra
    }

    static func base(km: Double) -> Int {
        let near = max(0, min(km, 50) - 10), far = max(0, km - 50)
        return 1_550 + Int((near / 5).rounded(.up)) * 100 + Int((far / 8).rounded(.up)) * 100
    }

    /// 섬 안 구간은 따로 받으므로 통합 요금 거리에서 뺀다.
    private static func distance(_ j: TransferJourney) -> Double {
        j.segments.reduce(0) { sum, seg in
            sum + zip(seg.stations, seg.stations.dropFirst())
                .filter { !islandStops.contains($0) && !islandStops.contains($1) }
                .reduce(0) { $0 + JourneyPlanner.hopMeters($1.0, $1.1) }
        } / 1000 * trackFactor
    }

    private static func extra(_ j: TransferJourney) -> Int? {
        var won = 0
        for seg in j.segments {
            guard seg.line.region == .capital, !unknownLines.contains(seg.line.number),
                  outsideCapital.isDisjoint(with: seg.stations) else { return nil }
            if seg.line.number == 11 { won += shinbundang(seg.stations) }
        }
        let ends = [j.segments.first?.stations.first, j.segments.last?.stations.last].compactMap { $0 }
        let island = ends.filter(islandStops.contains)
        guard island.count < 2 else { return nil }
        if let stop = island.first {
            guard let airport = airportExtra[stop] else { return nil }
            won += airport
        }
        return won
    }

    /// 신사~강남 700원, 강남~정자 1,000원, 정자~광교 1,000원 (뒤의 둘을 이어 타면 1,500원).
    private static func shinbundang(_ stations: [String]) -> Int {
        let hops = zip(stations, stations.dropFirst()).map { Set([$0, $1]) }
        func rides(_ zone: [String]) -> Bool {
            zip(zone, zone.dropFirst()).contains { hops.contains(Set([$0, $1])) }
        }
        let north = rides(["신사", "논현", "신논현", "강남"])
        let middle = rides(["강남", "양재", "양재시민의숲", "청계산입구", "판교", "정자"])
        let south = rides(["정자", "미금", "동천", "수지구청", "성복", "상현", "광교중앙", "광교"])
        return (north ? 700 : 0) + (middle && south ? 1_500 : middle || south ? 1_000 : 0)
    }
}

// MARK: - Min-heap

private struct MinHeap<Element> {
    private var items: [(cost: Double, element: Element)] = []

    mutating func push(_ element: Element, _ cost: Double) {
        items.append((cost, element))
        var i = items.count - 1
        while i > 0 {
            let parent = (i - 1) / 2
            guard items[i].cost < items[parent].cost else { break }
            items.swapAt(i, parent)
            i = parent
        }
    }

    mutating func pop() -> (Double, Element)? {
        guard !items.isEmpty else { return nil }
        items.swapAt(0, items.count - 1)
        let top = items.removeLast()
        var i = 0
        while true {
            let l = 2 * i + 1, r = l + 1
            var m = i
            if l < items.count, items[l].cost < items[m].cost { m = l }
            if r < items.count, items[r].cost < items[m].cost { m = r }
            guard m != i else { break }
            items.swapAt(i, m)
            i = m
        }
        return (top.cost, top.element)
    }
}

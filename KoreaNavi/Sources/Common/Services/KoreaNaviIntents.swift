//
//  KoreaNaviIntents.swift
//  KoreaNavi
//
//  Siri · 단축어로 길 안내를 시작한다.
//
//  - "Korea Navi, route to Gangnam": 말한 역을 도착역으로, 지금 위치에서 가까운 역을 출발역으로 연다.
//  - "Korea Navi nearest station": 가장 가까운 역과 거리를 알려 준다.
//  - "Korea Navi, next train to Gangnam": 앱을 열지 않고 강남 가는 첫 열차가 몇 분 뒤에 오는지 말한다
//    (실시간 도착이 있으면 그것, 없으면 시간표 추정).
//  - "Korea Navi, alert me at Gangnam": 강남을 도착역으로 열고 지금 열차에 탄 것으로 안내 탑승을 켠다
//    — 잠금 화면 진행 · 안내방송 인식 · 하차 진동. 앱의 [탔어요] 와 같아 무료 안내 탑승 횟수도 똑같이 센다.
//
//  역 이름은 앱이 아는 모든 언어 표기(한국어 · 영어 · 일본어 · 중국어 …)로 찾는다.
//

import AppIntents
import CoreLocation
import CoreSpotlight
import Foundation

// MARK: - 앱 화면으로 넘기는 요청

@MainActor @Observable
final class KoreaNaviIntentRouter {
    static let shared = KoreaNaviIntentRouter()
    /// 도착역(한국어 정식 이름). 길 안내 화면이 받아 채우고 비운다.
    var destination: String?
    /// true 면 경로가 정해지는 대로 첫 열차에 탄 것으로 한다 (하차 알림). 화면이 쓰고 끈다.
    var boardWhenReady = false
}

// MARK: - 역

struct KoreaNaviStationEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(
        name: LocalizedStringResource("Station", comment: "Siri: a subway station")
    )
    static let defaultQuery = KoreaNaviStationQuery()

    /// 한국어 정식 이름("강남"). 앱 안에서 역을 가리키는 값과 같다.
    let id: String

    var displayRepresentation: DisplayRepresentation {
        let language = StationLanguage.resolveFromSystemLocale()
        return DisplayRepresentation(title: "\(MetroLineData.displayBilingual(for: id, language: language))")
    }
}

struct KoreaNaviStationQuery: EntityStringQuery {
    private static var names: [String] { Array(MetroLineData.stationCoordinates.keys) }

    func entities(for identifiers: [String]) async throws -> [KoreaNaviStationEntity] {
        identifiers.filter { MetroLineData.stationCoordinates[$0] != nil }.map(KoreaNaviStationEntity.init)
    }

    /// 어느 언어 표기로 말해도 찾는다. 앞부분이 맞는 것이 먼저.
    func entities(matching string: String) async throws -> [KoreaNaviStationEntity] {
        let query = Self.fold(string)
        guard !query.isEmpty else { return [] }
        var prefix: [String] = []
        var contains: [String] = []
        for ko in Self.names {
            let spellings = [ko] + StationLanguage.allCases.map { MetroLineData.displayName(for: ko, language: $0) }
            let keys = spellings.map(Self.fold)
            if keys.contains(where: { $0.hasPrefix(query) }) { prefix.append(ko) }
            else if keys.contains(where: { $0.contains(query) }) { contains.append(ko) }
        }
        return (prefix.sorted() + contains.sorted()).prefix(20).map(KoreaNaviStationEntity.init)
    }

    /// 마지막으로 고른 두 역.
    func suggestedEntities() async throws -> [KoreaNaviStationEntity] {
        ["kora.destination_station", "kora.current_station"]
            .compactMap { UserDefaults.standard.string(forKey: $0) }
            .filter { MetroLineData.stationCoordinates[$0] != nil }
            .map(KoreaNaviStationEntity.init)
    }

    private static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .filter { !" -·.'’()역站駅".contains($0) }
    }
}

// MARK: - 아이폰 검색

/// 최근에 간 역을 아이폰 검색(Spotlight)에 싣는다. 누르면 그 역까지 가는 길이 열린다 (→ SubwayView).
enum KoreaNaviSpotlight {
    private static let domain = "recent-stations"

    /// 실려 있던 역을 지우고 지금 목록으로 바꾼다. 어느 언어 표기로 쳐도 찾는다.
    static func index(_ stations: [String], language: StationLanguage) async {
        let index = CSSearchableIndex.default()
        try? await index.deleteSearchableItems(withDomainIdentifiers: [domain])
        try? await index.indexSearchableItems(stations.map { item(for: $0, language: language) })
    }

    static func item(for ko: String, language: StationLanguage) -> CSSearchableItem {
        let attributes = CSSearchableItemAttributeSet(contentType: .content)
        attributes.title = MetroLineData.displayBilingual(for: ko, language: language)
        attributes.contentDescription = MetroLineData.linesContaining(ko)
            .map { MetroLineData.lineSpokenName($0, language) }
            .joined(separator: ", ")
        attributes.keywords = Array(Set([ko] + StationLanguage.allCases.map { MetroLineData.displayName(for: ko, language: $0) }))
        let item = CSSearchableItem(uniqueIdentifier: ko, domainIdentifier: domain, attributeSet: attributes)
        item.expirationDate = .distantFuture
        return item
    }

    /// 검색 결과를 눌러 들어왔을 때 그 역.
    static func station(from activity: NSUserActivity) -> String? {
        (activity.userInfo?[CSSearchableItemActivityIdentifier] as? String)
            .flatMap { MetroLineData.stationCoordinates[$0] != nil ? $0 : nil }
    }
}

// MARK: - 인텐트

/// 그 역까지 가는 길을 연다.
struct KoreaNaviRouteIntent: AppIntent {
    static let title = LocalizedStringResource("Route to Station", comment: "Siri: start subway directions to a station")
    static let description = IntentDescription(
        LocalizedStringResource("Opens directions from the station nearest you to the station you choose.", comment: "Siri: route intent description")
    )
    static let openAppWhenRun = true

    @Parameter(title: LocalizedStringResource("Destination", comment: "Siri: destination station parameter"),
               description: LocalizedStringResource("The station you’re going to. Its name works in any language the app supports.", comment: "Siri: destination station parameter description"),
               requestValueDialog: IntentDialog(LocalizedStringResource("Which station are you going to?", comment: "Siri: ask destination")))
    var station: KoreaNaviStationEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        KoreaNaviIntentRouter.shared.destination = station.id
        return .result()
    }
}

/// 가장 가까운 역과 거리.
struct KoreaNaviNearestStationIntent: AppIntent {
    static let title = LocalizedStringResource("Nearest Station", comment: "Siri: nearest subway station")
    static let description = IntentDescription(
        LocalizedStringResource("Tells you the subway station closest to you.", comment: "Siri: nearest station description")
    )

    func perform() async throws -> some IntentResult & ReturnsValue<KoreaNaviStationEntity?> & ProvidesDialog {
        guard let here = CLLocationManager().location else {
            return .result(value: nil, dialog: IntentDialog(LocalizedStringResource("I don’t know where you are yet. Open Korea Navi once and allow location.", comment: "Siri: location unknown")))
        }
        guard let nearest = MetroLineData.nearestStation(latitude: here.coordinate.latitude, longitude: here.coordinate.longitude) else {
            return .result(value: nil, dialog: IntentDialog(LocalizedStringResource("There’s no station within 2 km.", comment: "Siri: no station nearby")))
        }
        let name = MetroLineData.displayBilingual(for: nearest.name, language: StationLanguage.resolveFromSystemLocale())
        let meters = Int(nearest.distanceMeters.rounded())
        return .result(
            value: KoreaNaviStationEntity(id: nearest.name),
            dialog: IntentDialog(LocalizedStringResource("The nearest station is \(name), \(meters) m away.", comment: "Siri: nearest station. Arguments: station name, meters"))
        )
    }
}

// MARK: - 다음 열차

/// Siri 가 읽어 주는 실패 이유
enum KoreaNaviIntentError: Error, CustomLocalizedStringResourceConvertible {
    case noOrigin, sameStation, noRoute, noTiming

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .noOrigin:
            return LocalizedStringResource("I don’t know where you are yet. Open Korea Navi once and allow location.", comment: "Siri: location unknown")
        case .sameStation:
            return LocalizedStringResource("You’re already at that station.", comment: "Siri: origin and destination are the same")
        case .noRoute:
            return LocalizedStringResource("I couldn’t find a subway route there.", comment: "Siri: no route between the stations")
        case .noTiming:
            return LocalizedStringResource("I don’t have train times for that line.", comment: "Siri: no realtime or timetable for the line")
        }
    }
}

enum KoreaNaviNextTrain {
    /// 출발역: 말한 역 → 지금 위치에서 가까운 역 → 앱에서 마지막으로 쓴 출발역
    static func origin(_ spoken: KoreaNaviStationEntity?) -> String? {
        if let spoken { return spoken.id }
        if let here = CLLocationManager().location,
           let nearest = MetroLineData.nearestStation(latitude: here.coordinate.latitude, longitude: here.coordinate.longitude) {
            return nearest.name
        }
        return UserDefaults.standard.string(forKey: "kora.current_station")
            .flatMap { MetroLineData.stationCoordinates[$0] != nil ? $0 : nil }
    }

    /// 이 구간의 첫 역에 다음 열차가 오기까지 분. 실시간 도착(같은 방향)이 먼저, 없으면 시간표.
    static func minutes(for seg: JourneySegment) async -> Int? {
        if let boarding = seg.stations.first,
           let arrivals = try? await RealtimeArrivalService.fetch(station: boarding, lineNumber: seg.line.number) {
            let termini = ([seg.terminus] + seg.alternativeTermini).map { $0.hasSuffix("역") ? String($0.dropLast()) : $0 }
            let live = arrivals
                .filter { info in termini.contains { info.terminusName.contains($0) || info.direction.contains($0) } }
                .compactMap(\.minutesUntilArrival)
                .min()
            if let live { return live }
        }
        return SubwayScheduleService.timing(for: seg)?.minutesUntilArrival
    }
}

/// "강남까지 다음 열차 몇 분?" — 앱을 열지 않고 첫 열차가 몇 분 뒤에 오는지 말한다. 분을 돌려준다.
struct KoreaNaviNextTrainIntent: AppIntent {
    static let title = LocalizedStringResource("Next Train", comment: "Siri: minutes until the next train toward a station")
    static let description = IntentDescription(
        LocalizedStringResource("Tells you how many minutes until the next train toward the station you choose.", comment: "Siri: next train description")
    )

    @Parameter(title: LocalizedStringResource("Destination", comment: "Siri: destination station parameter"),
               description: LocalizedStringResource("The station you’re going to. Its name works in any language the app supports.", comment: "Siri: destination station parameter description"),
               requestValueDialog: IntentDialog(LocalizedStringResource("Which station are you going to?", comment: "Siri: ask destination")))
    var station: KoreaNaviStationEntity

    @Parameter(title: LocalizedStringResource("From", comment: "Siri: origin station parameter"),
               description: LocalizedStringResource("Leave empty to start from the station nearest you.", comment: "Siri: origin station parameter description"))
    var from: KoreaNaviStationEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Next train to \(\.$station)") {
            \.$from
        }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        guard let origin = KoreaNaviNextTrain.origin(from) else { throw KoreaNaviIntentError.noOrigin }
        guard origin != station.id else { throw KoreaNaviIntentError.sameStation }
        guard let seg = MetroLineData.findAnyJourneys(from: origin, to: station.id).first?.segments.first else {
            throw KoreaNaviIntentError.noRoute
        }
        guard let minutes = await KoreaNaviNextTrain.minutes(for: seg) else { throw KoreaNaviIntentError.noTiming }
        let lang = StationLanguage.resolveFromSystemLocale()
        let boarding = MetroLineData.displayName(for: origin, language: lang)
        let line = seg.line.localizedName(lang)
        let toward = MetroLineData.displayName(for: seg.terminus, language: lang)
        return .result(value: minutes, dialog: IntentDialog(LocalizedStringResource(
            "At \(boarding), the next \(line) train toward \(toward) comes in \(minutes) min.",
            comment: "Siri: next train. Arguments: boarding station, line name, train's final stop, minutes")))
    }
}

/// "강남에서 내릴 때 알려 줘" — 강남을 도착역으로 열고, 지금 열차에 탄 것으로 안내 탑승을 켠다.
/// 안내 탑승(잠금 화면 · 안내방송 인식 · 하차 진동)은 위치와 마이크를 쓰는 앱 화면이 하므로 앱을 연다.
struct KoreaNaviAlightAlertIntent: AppIntent {
    static let title = LocalizedStringResource("Alert Me to Get Off", comment: "Siri: start a guided ride that alerts at the destination")
    static let description = IntentDescription(
        LocalizedStringResource("Say this once you’re on the train. It guides your ride and alerts you before your stop.", comment: "Siri: alight alert description")
    )
    static let openAppWhenRun = true

    @Parameter(title: LocalizedStringResource("Destination", comment: "Siri: destination station parameter"),
               description: LocalizedStringResource("The station you’re going to. Its name works in any language the app supports.", comment: "Siri: destination station parameter description"),
               requestValueDialog: IntentDialog(LocalizedStringResource("Where are you getting off?", comment: "Siri: ask the alighting station")))
    var station: KoreaNaviStationEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Alert me at \(\.$station)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let router = KoreaNaviIntentRouter.shared
        router.boardWhenReady = true
        router.destination = station.id
        return .result()
    }
}

// MARK: - Siri 문구

struct KoreaNaviShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: KoreaNaviRouteIntent(),
            phrases: [
                "How do I get to the station with \(.applicationName)",
                "Route to \(\.$station) with \(.applicationName)",
                "Get subway directions with \(.applicationName)"
            ],
            shortTitle: "Route to Station",
            systemImageName: "tram.fill"
        )
        AppShortcut(
            intent: KoreaNaviNextTrainIntent(),
            phrases: [
                "How long until the next train in \(.applicationName)",
                "Next train to \(\.$station) with \(.applicationName)",
                "When is the next train in \(.applicationName)"
            ],
            shortTitle: "Next Train",
            systemImageName: "clock"
        )
        AppShortcut(
            intent: KoreaNaviAlightAlertIntent(),
            phrases: [
                "Let me know when it’s my stop with \(.applicationName)",
                "Alert me at \(\.$station) with \(.applicationName)",
                "Tell me when to get off with \(.applicationName)"
            ],
            shortTitle: "Alert Me to Get Off",
            systemImageName: "bell.badge"
        )
        AppShortcut(
            intent: KoreaNaviNearestStationIntent(),
            phrases: [
                "Which station is closest to me in \(.applicationName)",
                "\(.applicationName) nearest station",
                "Find the nearest station with \(.applicationName)"
            ],
            shortTitle: "Nearest Station",
            systemImageName: "location.circle"
        )
    }
}

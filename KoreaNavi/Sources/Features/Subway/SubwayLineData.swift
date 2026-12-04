import SwiftUI
import TrainBoardKit

// MARK: - Data Models

/// Geographic metro network a line belongs to. Journeys and transfers are
/// only computed between lines of the same region — a station name that
/// happens to exist in two regions (e.g. 시청) must never join two networks.
enum MetroRegion: String, CaseIterable {
    case capital    // 수도권 (서울·인천·경기)
    case busan      // 부산·울산·경남
    case daegu      // 대구·경북
    case gwangju    // 광주
    case daejeon    // 대전
}

/// User-facing region category for browsing lines/stations. Finer than
/// `MetroRegion`: the capital routing network is split into 서울/경기 and
/// 인천 for display, while journeys still work across the whole network.
/// The raw value is persisted (@AppStorage) — don't rename cases.
enum MetroCategory: String, CaseIterable, Codable {
    case seoulGyeonggi
    case incheon
    case busan
    case daegu
    case gwangju
    case daejeon

    /// Routing region this category belongs to.
    var region: MetroRegion {
        switch self {
        case .seoulGyeonggi, .incheon: return .capital
        case .busan:   return .busan
        case .daegu:   return .daegu
        case .gwangju: return .gwangju
        case .daejeon: return .daejeon
        }
    }

    func displayName(_ language: StationLanguage) -> String {
        // City names are proper nouns — non-sign languages use the romanized form.
        switch (self, language.stationNames) {
        case (.seoulGyeonggi, .korean):   return "서울/경기"
        case (.seoulGyeonggi, .japanese): return "ソウル/京畿"
        case (.seoulGyeonggi, .english):  return "Seoul/Gyeonggi"
        case (.seoulGyeonggi, .chinese):  return "首尔/京畿"
        case (.seoulGyeonggi, .chineseTraditional): return "首爾/京畿"
        case (.incheon, .korean):   return "인천"
        case (.incheon, .japanese): return "インチョン"
        case (.incheon, .english):  return "Incheon"
        case (.incheon, .chinese):  return "仁川"
        case (.incheon, .chineseTraditional): return "仁川"
        case (.busan, .korean):   return "부산"
        case (.busan, .japanese): return "プサン"
        case (.busan, .english):  return "Busan"
        case (.busan, .chinese):  return "釜山"
        case (.busan, .chineseTraditional): return "釜山"
        case (.daegu, .korean):   return "대구"
        case (.daegu, .japanese): return "テグ"
        case (.daegu, .english):  return "Daegu"
        case (.daegu, .chinese):  return "大邱"
        case (.daegu, .chineseTraditional): return "大邱"
        case (.gwangju, .korean):   return "광주"
        case (.gwangju, .japanese): return "クァンジュ"
        case (.gwangju, .english):  return "Gwangju"
        case (.gwangju, .chinese):  return "光州"
        case (.gwangju, .chineseTraditional): return "光州"
        case (.daejeon, .korean):   return "대전"
        case (.daejeon, .japanese): return "テジョン"
        case (.daejeon, .english):  return "Daejeon"
        case (.daejeon, .chinese):  return "大田"
        case (.daejeon, .chineseTraditional): return "大田"
        default: return displayName(.english)
        }
    }
}

struct MetroRoute: Identifiable {
    let id = UUID()
    let label: String
    let stations: [String]
    let isCircular: Bool
    /// Known intermediate terminus stations for this route.
    /// A train signed "XX행" terminates at XX but still serves all stops before it,
    /// so passengers can board it when the destination comes before XX.
    let shortTermini: [String]
    /// For circular routes: the direction label shown on trains going forward
    /// (increasing index). e.g. "내선순환" for Line 2.
    let circularForwardLabel: String?
    /// For circular routes: the direction label shown on trains going backward
    /// (decreasing index). e.g. "외선순환" for Line 2.
    let circularBackwardLabel: String?
    /// Fixed landmark stations used for platform direction hints on circular routes.
    /// Seoul Metro Line 2 officially uses 6–7 major stations so passengers can
    /// match what they read on the physical platform signs.
    let directionLandmarks: [String]
    /// Station-skipping train types (급행). Empty = every train stops everywhere.
    let services: [TrainService]

    var terminusA: String { stations.first ?? "" }
    var terminusB: String { stations.last ?? "" }

    init(label: String, stations: [String], isCircular: Bool, shortTermini: [String] = [],
         circularForwardLabel: String? = nil, circularBackwardLabel: String? = nil,
         directionLandmarks: [String] = [], services: [TrainService] = []) {
        self.label = label
        self.stations = stations
        self.isCircular = isCircular
        self.shortTermini = shortTermini
        self.circularForwardLabel = circularForwardLabel
        self.circularBackwardLabel = circularBackwardLabel
        self.directionLandmarks = directionLandmarks
        self.services = services
    }
}

struct SeoulMetroLineInfo: Identifiable {
    let id = UUID()
    let number: Int
    let name: String
    /// Optional short badge label used in the UI when the line isn't a
    /// numbered subway (e.g. "AR" for 공항철도, "K" for 경의중앙선).
    /// When nil, the badge displays `\(number)`.
    let code: String?
    let color: Color
    let region: MetroRegion
    /// Browsing category shown in the region picker. Defaults to the
    /// region's main category; capital-network lines in Incheon pass
    /// `.incheon` explicitly.
    let category: MetroCategory
    let routes: [MetroRoute]

    init(number: Int, name: String, code: String? = nil, color: Color,
         region: MetroRegion = .capital, category: MetroCategory? = nil,
         routes: [MetroRoute]) {
        self.number = number
        self.name = name
        self.code = code
        self.color = color
        self.region = region
        self.category = category ?? {
            switch region {
            case .capital: return .seoulGyeonggi
            case .busan:   return .busan
            case .daegu:   return .daegu
            case .gwangju: return .gwangju
            case .daejeon: return .daejeon
            }
        }()
        self.routes = routes
    }

    /// Text shown in the round line badge.
    var badgeText: String { code ?? "\(number)" }
}

// MARK: - Station Data

enum MetroLineData {
    /// Every line the app knows about, all regions. The name is historical —
    /// it started as the Seoul network and later grew nationwide.
    static let seoulLines: [SeoulMetroLineInfo] =
        capitalCoreLines + capitalExpansionLines + regionalLines

    /// 수도권 노선 (1~9호선 + 공항철도·신분당·수인분당·경의중앙).
    static let capitalCoreLines: [SeoulMetroLineInfo] = [
        line1, line2, line3, line4, line5, line6, line7, line8, line9,
        line10, line11, line12, line13
    ]

    // MARK: Line 1

    private static let line1NorthSection: [String] = [
        "연천", "전곡", "청산",
        "소요산", "동두천", "보산", "동두천중앙", "지행", "덕정", "덕계",
        "양주", "녹양", "가능", "의정부", "회룡", "망월사", "도봉산",
        "도봉", "방학", "창동", "녹천", "월계", "광운대", "석계",
        "신이문", "외대앞", "회기", "청량리", "제기동", "신설동",
        "동묘앞", "동대문", "종로5가", "종로3가", "종각", "시청", "서울역", "남영", "용산",
        "노량진", "대방", "신길", "영등포", "신도림", "구로"
    ]

    static let line1 = SeoulMetroLineInfo(
        number: 1, name: "1호선",
        color: Color(red: 0.17, green: 0.46, blue: 0.82),
        routes: [
            MetroRoute(
                label: "연천↔인천",
                stations: line1NorthSection + [
                    "개봉", "오류동", "온수", "역곡", "소사",
                    "부천", "중동", "송내", "부개", "부평",
                    "백운", "동암", "간석", "주안", "도화",
                    "제물포", "도원", "동인천", "인천"
                ],
                isCircular: false,
                // 단거리 북행: 연천까지 안 가는 열차들
                shortTermini: ["소요산", "동두천", "동두천중앙", "의정부", "광운대", "청량리"]
            ),
            MetroRoute(
                label: "연천↔신창",
                stations: line1NorthSection + [
                    "구일", "가산디지털단지", "독산", "금천구청",
                    "시흥", "관악", "석수", "명학", "안양",
                    "성결대", "중앙", "군포", "당정", "의왕",
                    "성균관대", "화서", "수원", "세류", "병점",
                    "세마", "오산대", "오산", "진위", "송탄",
                    "서정리", "지제", "평택", "성환", "직산",
                    "두정", "천안", "아산", "배방", "온양온천", "신창"
                ],
                isCircular: false,
                // 북행 단거리 + 남행 중간 종착
                shortTermini: ["소요산", "동두천", "동두천중앙", "의정부", "광운대", "청량리",
                               "천안", "아산", "온양온천", "수원", "병점"]
            ),
            MetroRoute(
                label: "서동탄지선",
                stations: ["병점", "서동탄"],
                isCircular: false
            ),
            MetroRoute(
                label: "광명셔틀",
                stations: ["금천구청", "광명"],
                isCircular: false
            )
        ]
    )

    // MARK: Line 2

    static let line2 = SeoulMetroLineInfo(
        number: 2, name: "2호선",
        color: Color(red: 0.21, green: 0.72, blue: 0.31),
        routes: [
            MetroRoute(
                label: "순환선",
                stations: [
                    "시청", "을지로입구", "을지로3가", "을지로4가",
                    "동대문역사문화공원", "신당", "상왕십리", "왕십리",
                    "한양대", "뚝섬", "성수", "건대입구", "구의",
                    "강변", "잠실나루", "잠실", "잠실새내", "종합운동장",
                    "삼성", "선릉", "역삼", "강남", "교대", "서초",
                    "방배", "사당", "낙성대", "서울대입구", "봉천",
                    "신림", "신대방", "구로디지털단지", "대림", "신도림",
                    "문래", "영등포구청", "당산", "합정", "홍대입구",
                    "신촌", "이대", "아현", "충정로"
                ],
                isCircular: true,
                circularForwardLabel: "내선순환",
                circularBackwardLabel: "외선순환",
                // Seoul Metro Line 2 official direction landmark stations.
                // The two nearest of these in each direction of travel are shown
                // on the platform signs so passengers can orient themselves.
                directionLandmarks: ["시청", "왕십리", "잠실", "강남", "교대", "신도림", "홍대입구"]
            ),
            MetroRoute(
                label: "성수지선",
                stations: ["성수", "용답", "신답"],
                isCircular: false
            ),
            MetroRoute(
                label: "신정지선",
                stations: ["신도림", "도림천", "양천구청", "신정네거리", "까치산"],
                isCircular: false
            )
        ]
    )

    // MARK: Line 3

    static let line3 = SeoulMetroLineInfo(
        number: 3, name: "3호선",
        color: Color(red: 1.00, green: 0.60, blue: 0.00),
        routes: [
            MetroRoute(
                label: "본선",
                stations: [
                    "대화", "주엽", "정발산", "마두", "백석", "대곡",
                    "화정", "원당", "원흥", "삼송", "지축", "구파발",
                    "연신내", "불광", "녹번", "홍제", "무악재", "독립문",
                    "경복궁", "안국", "종로3가", "을지로3가", "충무로",
                    "동대입구", "약수", "금호", "옥수", "압구정",
                    "신사", "잠원", "고속터미널", "교대", "남부터미널",
                    "양재", "매봉", "도곡", "대치", "학여울", "대청",
                    "일원", "수서", "가락시장", "경찰병원", "오금"
                ],
                isCircular: false
            )
        ]
    )

    // MARK: Line 4

    static let line4 = SeoulMetroLineInfo(
        number: 4, name: "4호선",
        color: Color(red: 0.24, green: 0.64, blue: 0.94),
        routes: [
            MetroRoute(
                label: "본선",
                stations: [
                    "진접", "오남", "별내별가람", "당고개", "상계", "노원", "창동", "쌍문", "수유",
                    "미아", "미아사거리", "길음", "성신여대입구", "한성대입구",
                    "혜화", "동대문", "동대문역사문화공원", "충무로", "명동",
                    "회현", "서울역", "숙대입구", "삼각지", "신용산",
                    "이촌", "동작", "총신대입구", "사당", "남태령",
                    "선바위", "경마공원", "대공원", "과천", "정부과천청사",
                    "인덕원", "평촌", "범계", "금정", "산본", "수리산",
                    "대야미", "반월", "상록수", "한대앞", "중앙",
                    "고잔", "초지", "안산", "신길온천", "정왕", "오이도"
                ],
                isCircular: false,
                // 북행: 진접까지 가는 열차 외에 당고개·서울역행 단거리 운행
                //       (진접선 구간은 당고개 착발 열차가 많아 당고개도 유효 종착)
                // 남행: 오이도 외에 안산행·한대앞행·금정행이 같은 방향
                shortTermini: ["당고개", "서울역", "금정", "한대앞", "안산"]
            )
        ]
    )

    // MARK: Line 5

    private static let line5CommonSection: [String] = [
        "방화", "개화산", "김포공항", "송정", "마곡", "발산",
        "우장산", "화곡", "까치산", "신정", "목동", "오목교",
        "양평(서울)", "영등포구청", "영등포시장", "신길", "여의도",
        "여의나루", "마포", "공덕", "애오개", "충정로", "서대문",
        "광화문", "종로3가", "을지로4가", "동대문역사문화공원",
        "청구", "신금호", "행당", "왕십리", "마장", "답십리",
        "장한평", "군자", "아차산", "광나루", "천호", "강동"
    ]

    static let line5 = SeoulMetroLineInfo(
        number: 5, name: "5호선",
        color: Color(red: 0.51, green: 0.24, blue: 0.73),
        routes: [
            MetroRoute(
                label: "방화↔마천",
                stations: line5CommonSection + [
                    "길동", "굽은다리", "명일", "고덕", "상일동", "마천"
                ],
                isCircular: false
            ),
            MetroRoute(
                label: "방화↔하남검단산",
                stations: line5CommonSection + [
                    "길동", "굽은다리", "명일", "고덕", "상일동",
                    "강일", "미사", "하남풍산", "하남시청", "하남검단산"
                ],
                isCircular: false
            )
        ]
    )

    // MARK: Line 6

    static let line6 = SeoulMetroLineInfo(
        number: 6, name: "6호선",
        color: Color(red: 0.77, green: 0.40, blue: 0.15),
        routes: [
            MetroRoute(
                label: "본선",
                stations: [
                    "신내", "봉화산", "화랑대", "태릉입구", "석계",
                    "돌곶이", "상월곡", "월곡", "고려대", "안암",
                    "보문", "창신", "동묘앞", "신당", "청구", "약수",
                    "버티고개", "한강진", "이태원", "녹사평", "삼각지",
                    "효창공원앞", "공덕", "대흥", "광흥창", "상수",
                    "합정", "망원", "마포구청", "월드컵경기장",
                    "디지털미디어시티", "수색", "증산", "새절", "응암",
                    // 응암순환 (실제로는 응암→역촌→…→구산→응암의 단방향
                    // 루프. 선형 꼬리로 근사: 서행 방향 정차 순서는 정확하고,
                    // 순환 구간에서 동쪽으로 갈 때만 정차 수가 실제보다
                    // 적게 표시된다. 승강장이 단방향이라 오탑승 위험은 없음)
                    "역촌", "불광", "독바위", "연신내", "구산"
                ],
                isCircular: false
            )
        ]
    )

    // MARK: Line 7

    static let line7 = SeoulMetroLineInfo(
        number: 7, name: "7호선",
        color: Color(red: 0.40, green: 0.55, blue: 0.22),
        routes: [
            MetroRoute(
                label: "본선",
                stations: [
                    "장암", "도봉산", "수락산", "마들", "노원",
                    "중계", "하계", "공릉", "태릉입구", "먹골",
                    "중화", "상봉", "면목", "사가정", "용마산",
                    "중곡", "군자", "어린이대공원", "건대입구",
                    "뚝섬유원지", "청담", "강남구청", "학동", "논현",
                    "반포", "고속터미널", "내방", "이수", "남성",
                    "숭실대입구", "상도", "장승배기", "신대방삼거리",
                    "보라매", "신풍", "대림", "남구로", "가산디지털단지",
                    "철산", "광명사거리", "천왕", "온수", "까치울",
                    "부천종합운동장", "춘의", "부천시청", "상동",
                    "삼산체육관", "굴포천", "부평구청", "산곡", "석남"
                ],
                isCircular: false,
                shortTermini: ["온수", "부평구청"]
            )
        ]
    )

    // MARK: Line 8

    static let line8 = SeoulMetroLineInfo(
        number: 8, name: "8호선",
        color: Color(red: 0.87, green: 0.13, blue: 0.42),
        routes: [
            MetroRoute(
                label: "본선",
                stations: [
                    "별내", "별내별가람", "다산", "동구릉", "구리",
                    "암사", "천호", "강동구청", "몽촌토성", "잠실",
                    "석촌", "송파", "가락시장", "문정", "장지",
                    "복정", "남위례", "산성", "남한산성입구", "단대오거리",
                    "신흥", "수진", "모란"
                ],
                isCircular: false
            )
        ]
    )

    // MARK: Line 9

    /// 9호선 급행: 김포공항↔중앙보훈병원, 16개 역에만 선다 (개화·둔촌오륜 등은 일반만).
    /// 열차 앞과 승강장 안내판에 "급행" 으로 적힌다. 영어 "Express" 는 쓰지 않는다 —
    /// 고속터미널의 영어 이름(Express Bus Terminal)에도 들어 있다.
    static let line9Express = TrainService(
        id: "express",
        signWords: ["급행"],
        stops: [
            "김포공항", "마곡나루", "가양", "염창", "당산", "여의도", "노량진", "동작",
            "고속터미널", "신논현", "선정릉", "봉은사", "종합운동장", "석촌", "올림픽공원", "중앙보훈병원"
        ]
    )

    static let line9 = SeoulMetroLineInfo(
        number: 9, name: "9호선",
        color: Color(red: 0.80, green: 0.67, blue: 0.20),
        routes: [
            MetroRoute(
                label: "본선",
                stations: [
                    "개화", "김포공항", "공항시장", "신방화", "마곡나루",
                    "양천향교", "가양", "증미", "등촌", "염창",
                    "신목동", "선유도", "당산", "국회의사당", "여의도",
                    "샛강", "노량진", "노들", "흑석", "동작",
                    "구반포", "신반포", "고속터미널", "사평", "신논현",
                    "언주", "선정릉", "삼성중앙", "봉은사", "종합운동장",
                    "삼전", "석촌고분", "석촌", "송파나루", "한성백제",
                    "올림픽공원", "둔촌오륜", "중앙보훈병원"
                ],
                isCircular: false,
                services: [line9Express]
            )
        ]
    )

    // MARK: Line 10 — 공항철도

    static let line10 = SeoulMetroLineInfo(
        number: 10, name: "공항철도", code: "AR",
        color: Color(red: 0.45, green: 0.78, blue: 0.89),
        routes: [
            MetroRoute(
                label: "서울역↔인천공항2터미널",
                stations: [
                    "서울역", "공덕", "홍대입구", "디지털미디어시티", "마곡나루",
                    "김포공항", "계양", "검암", "청라국제도시", "영종",
                    "운서", "공항화물청사", "인천공항1터미널", "인천공항2터미널"
                ],
                isCircular: false
            )
        ]
    )

    // MARK: Line 11 — 신분당선

    static let line11 = SeoulMetroLineInfo(
        number: 11, name: "신분당선", code: "D",
        color: Color(red: 0.84, green: 0.00, blue: 0.23),
        routes: [
            MetroRoute(
                label: "신사↔광교",
                stations: [
                    "신사", "논현", "신논현", "강남", "양재", "양재시민의숲",
                    "청계산입구", "판교", "정자", "미금", "동천", "수지구청",
                    "성복", "상현", "광교중앙", "광교"
                ],
                isCircular: false
            )
        ]
    )

    // MARK: Line 12 — 수인분당선

    static let line12 = SeoulMetroLineInfo(
        number: 12, name: "수인분당선", code: "수인",
        color: Color(red: 0.96, green: 0.64, blue: 0.00),
        routes: [
            MetroRoute(
                label: "청량리↔인천",
                stations: [
                    "청량리", "왕십리", "서울숲", "압구정로데오", "강남구청",
                    "선정릉", "한티", "도곡", "구룡", "개포동", "대모산입구",
                    "수서", "복정", "가천대", "태평", "모란", "야탑", "이매",
                    "서현", "수내", "정자", "미금", "오리", "죽전", "보정",
                    "구성", "신갈", "기흥", "상갈", "청명", "영통", "망포",
                    "매탄권선", "수원시청", "매교", "수원", "고색", "오목천",
                    "어천", "야목", "사리", "한대앞", "중앙", "고잔", "초지",
                    "안산", "신길온천", "정왕", "오이도", "달월", "월곶",
                    "소래포구", "인천논현", "호구포", "남동인더스파크",
                    "원인재", "연수", "송도", "인하대", "숭의", "신포", "인천"
                ],
                isCircular: false,
                // 남행: 오이도·수원 등에서 끊기는 열차 / 북행: 왕십리·청량리까지만
                shortTermini: ["청량리", "왕십리", "수서", "수원", "오이도", "안산", "한대앞"]
            )
        ]
    )

    // MARK: Line 13 — 경의중앙선

    static let line13 = SeoulMetroLineInfo(
        number: 13, name: "경의중앙선", code: "K",
        color: Color(red: 0.47, green: 0.77, blue: 0.64),
        routes: [
            MetroRoute(
                label: "지평↔문산",
                stations: [
                    "지평", "용문", "원덕", "양평", "오빈", "아신", "국수",
                    "신원", "양수", "운길산", "팔당", "도심", "덕소", "도농",
                    "양정", "구리", "양원", "망우", "상봉", "중랑", "회기",
                    "청량리", "왕십리", "응봉", "옥수", "한남", "서빙고", "이촌",
                    "용산", "효창공원앞", "공덕", "서강대", "홍대입구", "가좌",
                    "디지털미디어시티", "수색", "화전", "강매", "행신", "능곡",
                    "대곡", "곡산", "백마", "풍산", "일산", "탄현", "야당",
                    "운정", "금촌", "월롱", "파주", "문산"
                ],
                isCircular: false,
                // 동행: 용문·지평까지 안 가는 청량리행·용산행 / 서행: 행신·능곡·일산 단거리
                shortTermini: ["청량리", "왕십리", "용산", "행신", "능곡", "일산", "문산"]
            ),
            // 경의선 서울역 착발 계통. 신촌(경의중앙)은 2호선 신촌과 별개 역이라
            // 괄호 표기로 구분한다 (환승 아님).
            MetroRoute(
                label: "서울역↔문산",
                stations: [
                    "서울역", "신촌(경의중앙)", "가좌", "디지털미디어시티", "수색",
                    "화전", "강매", "행신", "능곡", "대곡", "곡산", "백마",
                    "풍산", "일산", "탄현", "야당", "운정", "금촌", "월롱",
                    "파주", "문산"
                ],
                isCircular: false,
                shortTermini: ["일산", "문산"]
            )
        ]
    )

    // MARK: - Transfer Stations

    static let stationTransferLines: [String: [Int]] = [
        // Line 1 transfers
        "시청": [1, 2],
        "신도림": [1, 2],
        "동대문": [1, 4],
        "서울역": [1, 4],
        "창동": [1, 4],
        "금정": [1, 4],
        "석계": [1, 6],
        "도봉산": [1, 7],
        "가산디지털단지": [1, 7],
        "온수": [1, 7],
        "노량진": [1, 9],
        // Line 2 transfers
        "을지로3가": [2, 3],
        "교대": [2, 3],
        "동대문역사문화공원": [2, 4, 5],
        "사당": [2, 4],
        "을지로4가": [2, 5],
        "왕십리": [2, 5],
        "영등포구청": [2, 5],
        "충정로": [2, 5],
        "신당": [2, 6],
        "합정": [2, 6],
        "건대입구": [2, 7],
        "대림": [2, 7],
        "잠실": [2, 8],
        "당산": [2, 9],
        "종합운동장": [2, 9],
        "삼성": [2, 9],
        // Line 3 transfers
        "충무로": [3, 4],
        "약수": [3, 6],
        "고속터미널": [3, 7, 9],
        "가락시장": [3, 8],
        // Line 4 transfers
        "삼각지": [4, 6],
        "노원": [4, 7],
        "총신대입구": [4, 7],
        "이수": [4, 7],
        "동작": [4, 9],
        // Line 5 transfers
        "공덕": [5, 6],
        "청구": [5, 6],
        "군자": [5, 7],
        "천호": [5, 8],
        "여의도": [5, 9],
        // Line 6 transfers
        "태릉입구": [6, 7],
        // Line 8 transfers
        "석촌": [8, 9],
    ]

    static func lineColor(_ number: Int) -> Color {
        seoulLines.first(where: { $0.number == number })?.color ?? .gray
    }

    /// Round-badge text for a line: short letter code if defined (e.g. "AR"
    /// for AREX, "K" for 경의중앙선), otherwise the bare number.
    static func lineBadgeText(_ number: Int) -> String {
        seoulLines.first(where: { $0.number == number })?.badgeText ?? "\(number)"
    }

    /// VoiceOver 가 읽는 노선 이름 — 배지의 "2"·"K" 대신 "2호선"·"경의중앙선"처럼, 고른 언어로.
    static func lineSpokenName(_ number: Int, _ lang: StationLanguage) -> String {
        seoulLines.first(where: { $0.number == number })?.localizedName(lang) ?? NavLoc.lineLabel(number, lang)
    }

    static func transferBadges(for station: String, excluding lineNumber: Int) -> [(number: Int, color: Color)] {
        return linesContaining(station)
            .filter { $0 != lineNumber }
            .map { (number: $0, color: lineColor($0)) }
    }

    // MARK: - Transfer walking time

    /// Approximate platform-to-platform walking time at a transfer station, in minutes.
    /// Curated from publicly known walk times — large interchange hubs are heavier.
    /// Default 3 min when no entry exists.
    static func transferWalkingMinutes(at station: String) -> Int {
        transferWalkTimeTable[station] ?? 3
    }

    private static let transferWalkTimeTable: [String: Int] = [
        // Heavy hubs
        "서울역":              6,
        "동대문역사문화공원":  5,
        "고속터미널":          6,
        "사당":                5,
        "왕십리":              5,
        "신도림":              4,
        "충무로":              4,
        "종로3가":             4,
        "을지로3가":           3,
        "을지로4가":           3,
        "잠실":                4,
        "건대입구":            3,
        "교대":                3,
        "강남":                3,   // 신분당↔2 (실내 환승)
        "삼성":                3,
        "선릉":                3,
        "여의도":              4,
        "공덕":                4,
        "동대문":              3,
        "시청":                2,
        "합정":                3,
        "당산":                3,
        "노원":                3,
        "이수":                3,
        "총신대입구":          3,
        "삼각지":              3,
        "약수":                3,
        "청구":                3,
        "신당":                3,
        "군자":                3,
        "천호":                3,
        "석촌":                3,
        "가락시장":            3,
        "동작":                4,
        "도봉산":              3,
        "온수":                3,
        "가산디지털단지":      4,
        "노량진":              3,
        "대림":                3,
        "영등포구청":          3,
        "충정로":              3,
        "회기":                3,
        "태릉입구":            3,
        "종합운동장":          3,
        "창동":                3,
        "금정":                4,
        // GTX-A 환승 (대심도 승강장 — 이동 시간이 김)
        "수서":                5,
        "대곡":                5,
        "연신내":              5,
        "구성":                5,
        // 5·9호선·공항철도·김포골드·서해선이 모이는 대형 환승
        "김포공항":            6,
        // 지방 대형 환승
        "서면":                4,
        "반월당":              4
    ]

    // MARK: - Train schedule (last/first)

    /// Approximate last-train departure time at terminal stations (24h clock,
    /// minutes since midnight; values past midnight use +24h so 01:00 = 1500).
    /// Used to surface a "막차 임박" banner — not a precise per-station table.
    static func lastTrainMinutesPastMidnight(for line: Int) -> Int {
        switch line {
        case 1...9: return 60      // 翌01:00
        default:    return 30      // safer default
        }
    }

    /// Current local minute-of-day mapped to the same +24h scheme so we can
    /// compare against lastTrainMinutesPastMidnight directly.
    static func currentMinutesPastMidnight(now: Date = Date()) -> Int {
        let cal = Calendar(identifier: .gregorian)
        let comps = cal.dateComponents([.hour, .minute], from: now)
        let m = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        // After midnight but before 04:00, treat as previous day's late night
        // so the "last train" comparison stays monotonic.
        if (comps.hour ?? 0) < 4 { return m + 24 * 60 }
        return m
    }

    // MARK: - Navigator Helpers

    static var allStationNames: [String] {
        var seen = Set<String>()
        var names: [String] = []
        for line in seoulLines {
            for route in line.routes {
                for s in route.stations where seen.insert(s).inserted {
                    names.append(s)
                }
            }
        }
        // Sort by katakana reading (アイウエオ order) since that's the displayed primary name.
        return names.sorted { a, b in
            displayName(for: a, language: .japanese)
                < displayName(for: b, language: .japanese)
        }
    }

    static func findJourneys(from: String, to: String) -> [JourneyResult] {
        var results: [JourneyResult] = []
        for line in seoulLines {
            for route in line.routes {
                guard let fi = route.stations.firstIndex(of: from),
                      let ti = route.stations.firstIndex(of: to),
                      fi != ti else { continue }
                // 순환선은 배열의 끝과 처음이 이어져 있다. 짧은 쪽으로 돈다(시청 ↔ 충정로는 한 정거장).
                let reversed: Bool
                let slice: [String]
                if route.isCircular {
                    let count = route.stations.count
                    let forwardLen = (ti - fi + count) % count
                    reversed = forwardLen > count - forwardLen
                    slice = buildCircularSlice(route.stations, from: fi, to: ti, forward: !reversed)
                } else {
                    reversed = ti < fi
                    slice = reversed
                        ? Array(route.stations[ti...fi].reversed())
                        : Array(route.stations[fi...ti])
                }
                let terminus: String
                if route.isCircular {
                    terminus = reversed
                        ? (route.circularBackwardLabel ?? route.terminusA)
                        : (route.circularForwardLabel ?? route.terminusB)
                } else {
                    terminus = reversed ? route.terminusA : route.terminusB
                }
                let alts = validAlternativeTermini(route: route, destinationIdx: ti, reversed: reversed, primaryTerminus: terminus)
                results.append(JourneyResult(line: line, route: route, stations: slice, terminus: terminus, alternativeTermini: alts))
            }
        }
        return results
    }

    /// Filters `route.shortTermini` to those that still serve `destinationIdx`.
    /// A short-turn train signed "X행" is valid when X lies between the destination
    /// and the route's far end — meaning it passes through the destination before stopping.
    private static func validAlternativeTermini(
        route: MetroRoute,
        destinationIdx: Int,
        reversed: Bool,
        primaryTerminus: String
    ) -> [String] {
        route.shortTermini.compactMap { term -> String? in
            guard term != primaryTerminus,
                  let si = route.stations.firstIndex(of: term) else { return nil }
            // Forward (fi < ti, going toward terminusB at high index):
            //   short-turn train goes from low→high; valid if it reaches destination (si >= destinationIdx)
            // Reversed (fi > ti, going toward terminusA at low index):
            //   valid if si <= destinationIdx
            let valid = reversed ? si <= destinationIdx : si >= destinationIdx
            return valid ? term : nil
        }
    }

    // MARK: - Platform Direction Landmarks

    /// Returns the 2 nearest official direction-landmark stations ahead of
    /// `boarding` in the direction of travel. Uses the route's `directionLandmarks`
    /// list — the same stations Seoul Metro prints on physical platform signs.
    ///
    /// Only meaningful for circular routes with `directionLandmarks` set.
    static func aheadLandmarks(
        from boarding: String,
        toward terminus: String,
        lineNumber: Int,
        maxCount: Int = 2
    ) -> [String] {
        guard let line = seoulLines.first(where: { $0.number == lineNumber }) else { return [] }
        for route in line.routes {
            guard route.isCircular,
                  !route.directionLandmarks.isEmpty,
                  let bi = route.stations.firstIndex(of: boarding) else { continue }
            let n = route.stations.count
            let goForward: Bool
            if terminus == route.circularForwardLabel        { goForward = true  }
            else if terminus == route.circularBackwardLabel  { goForward = false }
            else { continue }

            let landmarkSet = Set(route.directionLandmarks)
            var result: [String] = []
            var i = goForward ? (bi + 1) % n : (bi - 1 + n) % n
            for _ in 0..<(n - 1) {
                let station = route.stations[i]
                if landmarkSet.contains(station) {
                    result.append(station)
                    if result.count == maxCount { break }
                }
                i = goForward ? (i + 1) % n : (i - 1 + n) % n
            }
            return result
        }
        return []
    }

    // MARK: - Transfer Routing

    /// All lines that serve a given station (deduped).
    static func linesContaining(_ station: String) -> [Int] {
        var result: [Int] = []
        for line in seoulLines where !result.contains(line.number) {
            if line.routes.contains(where: { $0.stations.contains(station) }) {
                result.append(line.number)
            }
        }
        return result
    }

    /// Returns up to `count` stations immediately before `boarding` in the
    /// direction of travel (from terminus toward boarding), ordered
    /// furthest-first so they read left-to-right on the approach track.
    static func approachStations(before boarding: String, toward terminus: String, lineNumber: Int, count: Int = 3) -> [String] {
        guard let line = seoulLines.first(where: { $0.number == lineNumber }) else { return [] }
        for route in line.routes {
            guard let bi = route.stations.firstIndex(of: boarding) else { continue }
            if route.isCircular {
                let n = route.stations.count
                let goForward: Bool
                if terminus == route.circularForwardLabel {
                    goForward = true
                } else if terminus == route.circularBackwardLabel {
                    goForward = false
                } else if let ti = route.stations.firstIndex(of: terminus) {
                    let fwd = (ti - bi + n) % n
                    goForward = fwd <= n - fwd
                } else { goForward = true }
                var result: [String] = []
                for step in (1...count).reversed() {
                    let idx = goForward ? (bi - step + n) % n : (bi + step) % n
                    result.append(route.stations[idx])
                }
                return result
            } else {
                let goForward = route.terminusB == terminus ||
                    (route.terminusA != terminus &&
                     route.stations.firstIndex(of: terminus).map { $0 > bi } ?? true)
                if goForward {
                    let start = max(0, bi - count)
                    return Array(route.stations[start..<bi])
                } else {
                    guard bi + 1 < route.stations.count else { continue }
                    let end = min(route.stations.count - 1, bi + count)
                    return Array(route.stations[(bi + 1)...end].reversed())
                }
            }
        }
        return []
    }

    /// Transfer stations that exist on both given lines — derived from each
    /// line's route data so it stays accurate as new lines are added.
    /// Lines in different regions never share a physical station, so a
    /// name collision across regions must not produce a phantom transfer.
    static func transferStations(between a: Int, and b: Int) -> [String] {
        guard a != b,
              let lineA = seoulLines.first(where: { $0.number == a }),
              let lineB = seoulLines.first(where: { $0.number == b }),
              lineA.region == lineB.region else { return [] }
        let stationsA = Set(lineA.routes.flatMap { $0.stations })
        let stationsB = Set(lineB.routes.flatMap { $0.stations })
        return Array(stationsA.intersection(stationsB))
    }

    /// Find a single-line segment between two stations on a specific line.
    /// Returns the shortest variant when multiple routes contain both.
    /// Correctly handles circular routes (e.g. Line 2) by trying both
    /// wrap-around directions and picking the shorter.
    static func findSegment(from: String, to: String, lineNumber: Int) -> JourneySegment? {
        guard from != to,
              let line = seoulLines.first(where: { $0.number == lineNumber }) else { return nil }

        var best: JourneySegment? = nil
        for route in line.routes {
            guard let fi = route.stations.firstIndex(of: from),
                  let ti = route.stations.firstIndex(of: to),
                  fi != ti else { continue }

            let candidates: [JourneySegment]
            if route.isCircular {
                let count = route.stations.count
                let forwardLen = (ti - fi + count) % count
                let backwardLen = count - forwardLen

                let forwardSlice = buildCircularSlice(route.stations, from: fi, to: ti, forward: true)
                let backwardSlice = buildCircularSlice(route.stations, from: fi, to: ti, forward: false)

                let forwardSeg = JourneySegment(
                    line: line,
                    stations: forwardSlice,
                    terminus: route.circularForwardLabel ?? (forwardSlice.last ?? route.terminusA)
                )
                let backwardSeg = JourneySegment(
                    line: line,
                    stations: backwardSlice,
                    terminus: route.circularBackwardLabel ?? (backwardSlice.last ?? route.terminusB)
                )
                candidates = forwardLen <= backwardLen
                    ? [forwardSeg, backwardSeg]
                    : [backwardSeg, forwardSeg]
            } else {
                let reversed = ti < fi
                let slice = reversed
                    ? Array(route.stations[ti...fi].reversed())
                    : Array(route.stations[fi...ti])
                let terminus = reversed ? route.terminusA : route.terminusB
                let alts = validAlternativeTermini(route: route, destinationIdx: ti, reversed: reversed, primaryTerminus: terminus)
                candidates = [JourneySegment(line: line, stations: slice, terminus: terminus, alternativeTermini: alts)]
            }

            for segment in candidates {
                if best.map({ segment.stations.count < $0.stations.count }) ?? true {
                    best = segment
                }
            }
        }
        return best
    }

    /// Walks the (circular) `stations` array from `start` to `end`,
    /// going forward (increasing index, wrap to 0) or backward.
    private static func buildCircularSlice(_ stations: [String], from start: Int, to end: Int, forward: Bool) -> [String] {
        var result: [String] = []
        let count = stations.count
        var i = start
        while true {
            result.append(stations[i])
            if i == end { break }
            i = forward ? (i + 1) % count : (i - 1 + count) % count
        }
        return result
    }

    /// Find direct + 1-transfer (+ 2-transfer fallback) journeys.
    /// Returns the best few options sorted by (transfers ↑, total stops ↑).
    static func findAnyJourneys(from: String, to: String) -> [TransferJourney] {
        // 경로는 출발 · 도착만으로 정해진다. 화면은 위치가 바뀔 때마다(5초) 다시 그려지며
        // 여기를 불렀다 — 같은 두 역이면 지난 답을 그대로 돌려준다.
        let key = "\(from)|\(to)"
        if let hit = journeyCacheLock.withLock({ journeyCache?.key == key ? journeyCache?.journeys : nil }) {
            return hit
        }
        let found = searchJourneys(from: from, to: to)
        journeyCacheLock.withLock { journeyCache = (key, found) }
        return found
    }

    private static let journeyCacheLock = NSLock()
    private static var journeyCache: (key: String, journeys: [TransferJourney])?

    private static func searchJourneys(from: String, to: String) -> [TransferJourney] {
        guard from != to else { return [] }
        let signpost = KoreaNaviSignpost.route.beginInterval("findAnyJourneys")
        defer { KoreaNaviSignpost.route.endInterval("findAnyJourneys", signpost) }

        // 0-transfer (direct)
        let direct = findJourneys(from: from, to: to).map { d in
            TransferJourney(segments: [
                JourneySegment(line: d.line, stations: d.stations, terminus: d.terminus, alternativeTermini: d.alternativeTermini)
            ])
        }
        if !direct.isEmpty {
            return Array(direct.prefix(4))
        }

        let fromLines = linesContaining(from)
        let toLines = linesContaining(to)
        var results: [TransferJourney] = []
        var seen = Set<String>()

        // 1-transfer
        for fL in fromLines {
            for tL in toLines where tL != fL {
                for ts in transferStations(between: fL, and: tL) where ts != from && ts != to {
                    guard let s1 = findSegment(from: from, to: ts, lineNumber: fL),
                          let s2 = findSegment(from: ts, to: to, lineNumber: tL) else { continue }
                    let sig = "\(fL)|\(ts)|\(tL)"
                    if seen.insert(sig).inserted {
                        results.append(TransferJourney(segments: [s1, s2]))
                    }
                }
            }
        }

        // 2-transfer fallback (only if no 1-transfer path exists)
        if results.isEmpty {
            for fL in fromLines {
                let fRegion = seoulLines.first(where: { $0.number == fL })?.region
                for tL in toLines where tL != fL {
                    for mid in seoulLines where mid.number != fL && mid.number != tL
                        && mid.region == fRegion {
                        let mL = mid.number
                        let firstHops = transferStations(between: fL, and: mL)
                        let secondHops = transferStations(between: mL, and: tL)
                        guard !firstHops.isEmpty, !secondHops.isEmpty else { continue }

                        for t1 in firstHops where t1 != from && t1 != to {
                            for t2 in secondHops where t2 != from && t2 != to && t2 != t1 {
                                guard let s1 = findSegment(from: from, to: t1, lineNumber: fL),
                                      let s2 = findSegment(from: t1, to: t2, lineNumber: mL),
                                      let s3 = findSegment(from: t2, to: to, lineNumber: tL) else { continue }
                                let sig = "\(fL)|\(t1)|\(mL)|\(t2)|\(tL)"
                                if seen.insert(sig).inserted {
                                    results.append(TransferJourney(segments: [s1, s2, s3]))
                                }
                            }
                        }
                    }
                }
            }
        }

        let sorted = results.sorted { a, b in
            if a.transferCount != b.transferCount { return a.transferCount < b.transferCount }
            if a.totalStops   != b.totalStops   { return a.totalStops   < b.totalStops }
            // Stable, content-based tiebreaker so the chosen journey is fully
            // deterministic. Without this, equal-cost journeys (e.g. 가능→가좌 via
            // 청량리 vs 회기, both 27 stops) could reorder between renders — flipping
            // journey.id and spuriously resetting journeyConfirmed (bounce to confirm).
            return a.id < b.id
        }
        return Array(sorted.prefix(4))
    }
}

// MARK: - Journey Model

struct JourneyResult {
    let line: SeoulMetroLineInfo
    let route: MetroRoute
    let stations: [String]   // Korean names, from→to direction
    let terminus: String     // Korean terminus (matches in-train/platform display)
    let alternativeTermini: [String]   // other valid "행" signs that also serve this segment
}

/// One single-line leg within a (possibly multi-line) journey.
struct JourneySegment: Identifiable {
    let id = UUID()
    let line: SeoulMetroLineInfo
    let stations: [String]   // [boarding, ..., disembark/transfer]
    let terminus: String
    /// Other valid "행" signs for the same direction — e.g. at 사당 going south:
    /// primary="오이도행", alternatives=["안산행","한대앞행","금정행"].
    let alternativeTermini: [String]
    var stopCount: Int { max(stations.count - 1, 0) }

    init(line: SeoulMetroLineInfo, stations: [String], terminus: String, alternativeTermini: [String] = []) {
        self.line = line
        self.stations = stations
        self.terminus = terminus
        self.alternativeTermini = alternativeTermini
    }
}

/// A complete journey, possibly with transfers. `segments.count == 1` is a direct route.
struct TransferJourney: Identifiable {
    /// Stable id derived from segment contents — identical routes share the same id
    /// across recomputes so SwiftUI's `.onChange(of: journey?.id)` doesn't fire spuriously.
    var id: String {
        segments
            .map { "\($0.line.number):\($0.stations.joined(separator: ","))" }
            .joined(separator: "|")
    }
    let segments: [JourneySegment]

    var transferCount: Int { max(segments.count - 1, 0) }
    var totalStops: Int { segments.reduce(0) { $0 + $1.stopCount } }
    var isDirect: Bool { segments.count == 1 }

}

// MARK: - Localized line names

extension SeoulMetroLineInfo {
    /// Line name in the chosen language. Numbered Seoul lines read "2호선 /
    /// 2号線 / Line 2 …"; named lines (공항철도, 부산 1호선 …) use the table below
    /// and fall back to the Korean name.
    func localizedName(_ lang: StationLanguage) -> String {
        guard code != nil else { return NavLoc.lineLabel(number, lang) }
        guard lang != .korean, let names = Self.namedLineNames[name] else { return name }
        if lang == .arabic, let ar = Self.arabicNamedLineNames[name] { return ar }
        switch lang.stationNames {
        case .korean:             return name
        case .japanese:           return names.ja
        case .chinese:            return names.zh
        case .chineseTraditional: return names.zhHant
        default:                  return names.en
        }
    }

    private static let namedLineNames: [String: (ja: String, en: String, zh: String, zhHant: String)] = [
        "GTX-A":          ("GTX-A", "GTX-A", "GTX-A", "GTX-A"),
        "공항철도":        ("空港鉄道", "AREX Airport Railroad", "机场铁路", "機場鐵路"),
        "신분당선":        ("新盆唐線", "Shinbundang Line", "新盆唐线", "新盆唐線"),
        "수인분당선":      ("水仁・盆唐線", "Suin-Bundang Line", "水仁盆唐线", "水仁盆唐線"),
        "경의중앙선":      ("京義・中央線", "Gyeongui-Jungang Line", "京义中央线", "京義中央線"),
        "경춘선":          ("京春線", "Gyeongchun Line", "京春线", "京春線"),
        "경강선":          ("京江線", "Gyeonggang Line", "京江线", "京江線"),
        "서해선":          ("西海線", "Seohae Line", "西海线", "西海線"),
        "김포골드라인":    ("金浦ゴールドライン", "Gimpo Goldline", "金浦黄金线", "金浦黃金線"),
        "신림선":          ("新林線", "Sillim Line", "新林线", "新林線"),
        "우이신설선":      ("牛耳新設線", "Ui-Sinseol Line", "牛耳新设线", "牛耳新設線"),
        "의정부경전철":    ("議政府軽電鉄", "Uijeongbu LRT", "议政府轻轨", "議政府輕軌"),
        "용인에버라인":    ("龍仁エバーライン", "Yongin EverLine", "龙仁轻轨", "龍仁輕軌"),
        "인천 1호선":      ("仁川1号線", "Incheon Line 1", "仁川1号线", "仁川1號線"),
        "인천 2호선":      ("仁川2号線", "Incheon Line 2", "仁川2号线", "仁川2號線"),
        "부산 1호선":      ("釜山1号線", "Busan Line 1", "釜山1号线", "釜山1號線"),
        "부산 2호선":      ("釜山2号線", "Busan Line 2", "釜山2号线", "釜山2號線"),
        "부산 3호선":      ("釜山3号線", "Busan Line 3", "釜山3号线", "釜山3號線"),
        "부산 4호선":      ("釜山4号線", "Busan Line 4", "釜山4号线", "釜山4號線"),
        "부산김해경전철":  ("釜山金海軽電鉄", "Busan-Gimhae LRT", "釜山金海轻轨", "釜山金海輕軌"),
        "동해선":          ("東海線", "Donghae Line", "东海线", "東海線"),
        "대구 1호선":      ("大邱1号線", "Daegu Line 1", "大邱1号线", "大邱1號線"),
        "대구 2호선":      ("大邱2号線", "Daegu Line 2", "大邱2号线", "大邱2號線"),
        "대구 3호선":      ("大邱3号線", "Daegu Line 3", "大邱3号线", "大邱3號線"),
        "대경선":          ("大慶線", "Daegyeong Line", "大庆线", "大慶線"),
        "광주 1호선":      ("光州1号線", "Gwangju Line 1", "光州1号线", "光州1號線"),
        "대전 1호선":      ("大田1号線", "Daejeon Line 1", "大田1号线", "大田1號線"),
    ]

    /// 아랍어: '선 · 경전철' 은 아랍어로, 고유 이름은 역 표지판의 로마자 그대로 (역 이름과 같은 규칙).
    private static let arabicNamedLineNames: [String: String] = [
        "GTX-A":          "GTX-A",
        "공항철도":        "قطار المطار AREX",
        "신분당선":        "خط Shinbundang",
        "수인분당선":      "خط Suin-Bundang",
        "경의중앙선":      "خط Gyeongui-Jungang",
        "경춘선":          "خط Gyeongchun",
        "경강선":          "خط Gyeonggang",
        "서해선":          "خط Seohae",
        "김포골드라인":    "خط Gimpo Goldline",
        "신림선":          "خط Sillim",
        "우이신설선":      "خط Ui-Sinseol",
        "의정부경전철":    "القطار الخفيف Uijeongbu",
        "용인에버라인":    "خط Yongin EverLine",
        "인천 1호선":      "خط Incheon 1",
        "인천 2호선":      "خط Incheon 2",
        "부산 1호선":      "خط Busan 1",
        "부산 2호선":      "خط Busan 2",
        "부산 3호선":      "خط Busan 3",
        "부산 4호선":      "خط Busan 4",
        "부산김해경전철":  "القطار الخفيف Busan-Gimhae",
        "동해선":          "خط Donghae",
        "대구 1호선":      "خط Daegu 1",
        "대구 2호선":      "خط Daegu 2",
        "대구 3호선":      "خط Daegu 3",
        "대경선":          "خط Daegyeong",
        "광주 1호선":      "خط Gwangju 1",
        "대전 1호선":      "خط Daejeon 1",
    ]
}

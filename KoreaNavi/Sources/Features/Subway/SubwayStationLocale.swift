import Foundation

// MARK: - Station Locale

struct StationLocale {
    let ja: String        // katakana (Japanese display)
    let en: String        // English display
    let zh: String?       // simplified Chinese (optional — falls back to Korean when nil)

    init(ja: String, en: String, zh: String? = nil) {
        self.ja = ja
        self.en = en
        self.zh = zh
    }
}

// MARK: - Language

enum StationLanguage: String, CaseIterable, Codable {
    case korean
    case japanese
    case english
    case chinese             // 简体中文
    case chineseTraditional  // 繁體中文 (Taiwan wording)
    // UI-only languages: the screen reads in the language, station names use
    // the romanized spelling printed on Korean signs (see `stationNames`).
    case german
    case spanish
    case french
    case italian
    case portugueseBrazil
    case russian
    case czech
    case danish
    case greek
    case finnish
    case indonesian
    case norwegian
    case dutch
    case polish
    case swedish
    case thai
    case turkish
    case vietnamese
    case arabic              // 화면은 오른쪽에서 왼쪽으로 (앱 루트에서 방향을 바꾼다)

    /// Human-readable label shown in the language picker menu.
    var displayName: String {
        switch self {
        case .korean:   return "한국어"
        case .japanese: return "日本語"
        case .english:  return "English"
        case .chinese:  return "简体中文"
        case .chineseTraditional: return "繁體中文"
        case .german:   return "Deutsch"
        case .spanish:  return "Español"
        case .french:   return "Français"
        case .italian:  return "Italiano"
        case .portugueseBrazil: return "Português (Brasil)"
        case .russian:  return "Русский"
        case .czech:    return "Čeština"
        case .danish:   return "Dansk"
        case .greek:    return "Ελληνικά"
        case .finnish:  return "Suomi"
        case .indonesian: return "Bahasa Indonesia"
        case .norwegian: return "Norsk"
        case .dutch:    return "Nederlands"
        case .polish:   return "Polski"
        case .swedish:  return "Svenska"
        case .thai:     return "ไทย"
        case .turkish:  return "Türkçe"
        case .vietnamese: return "Tiếng Việt"
        case .arabic:   return "العربية"
        }
    }

    /// Which station-name table this language reads. Korean signs carry
    /// Hangul, English (romanized), Japanese and Chinese only — every other
    /// language uses the romanized names so they match what's on the sign.
    var stationNames: StationLanguage {
        switch self {
        case .korean, .japanese, .english, .chinese, .chineseTraditional: return self
        default: return .english
        }
    }

    /// Maps a system locale language code to a StationLanguage. Unknown or
    /// unsupported languages read in English, never Korean.
    static func resolveFromSystemLocale() -> StationLanguage {
        let language = Locale.current.language
        let code = language.languageCode?.identifier ?? "en"
        switch code {
        case "ko": return .korean
        case "ja": return .japanese
        case "zh":
            // zh-Hant, or a region that writes Traditional (TW/HK/MO) without an explicit script.
            if let script = language.script?.identifier { return script == "Hant" ? .chineseTraditional : .chinese }
            let region = language.region?.identifier ?? ""
            return ["TW", "HK", "MO"].contains(region) ? .chineseTraditional : .chinese
        case "en": return .english
        case "de": return .german
        case "es": return .spanish
        case "fr": return .french
        case "it": return .italian
        case "pt": return .portugueseBrazil
        case "ru": return .russian
        case "cs": return .czech
        case "da": return .danish
        case "el": return .greek
        case "fi": return .finnish
        case "id", "in": return .indonesian
        case "nb", "no", "nn": return .norwegian
        case "nl": return .dutch
        case "pl": return .polish
        case "sv": return .swedish
        case "th": return .thai
        case "tr": return .turkish
        case "vi": return .vietnamese
        case "ar": return .arabic
        default:   return .english
        }
    }
}

// MARK: - Locale Dictionary

extension MetroLineData {

    /// Combined view over the original Seoul-area table and the nationwide
    /// expansion table (GTX·경전철·인천·부산·대구·광주·대전).
    static let stationLocale: [String: StationLocale] =
        coreStationLocale.merging(expansionStationLocale) { core, _ in core }

    private static let coreStationLocale: [String: StationLocale] = [

        // ─── Line 1 North / Common ───────────────────────────────────────
        "소요산":      .init(ja: "ソヨサン",             en: "Soyosan"),
        "동두천":      .init(ja: "トンドゥチョン",         en: "Dongducheon"),
        "보산":        .init(ja: "ポサン",               en: "Bosan"),
        "동두천중앙":  .init(ja: "トンドゥチョンジュンアン", en: "Dongducheon Jungang"),
        "지행":        .init(ja: "チヘン",               en: "Jihaeng"),
        "덕정":        .init(ja: "トクチョン",            en: "Deokjeong"),
        "덕계":        .init(ja: "トクケ",               en: "Deokgye"),
        "양주":        .init(ja: "ヤンジュ",              en: "Yangju"),
        "녹양":        .init(ja: "ノギャン",              en: "Nogyang"),
        "가능":        .init(ja: "カヌン",               en: "Ganeung"),
        "의정부":      .init(ja: "ウィジョンブ",           en: "Uijeongbu"),
        "회룡":        .init(ja: "フェリョン",            en: "Hoeryong"),
        "망월사":      .init(ja: "マンウォルサ",           en: "Mangwolsa"),
        "도봉산":      .init(ja: "トボンサン",            en: "Dobongsan"),
        "도봉":        .init(ja: "トボン",               en: "Dobong"),
        "방학":        .init(ja: "パンハク",              en: "Banghak"),
        "창동":        .init(ja: "チャンドン",            en: "Changdong"),
        "녹천":        .init(ja: "ノクチョン",            en: "Nokcheon"),
        "월계":        .init(ja: "ウォルゲ",              en: "Wolgye"),
        "광운대":      .init(ja: "クァンウンデ",           en: "Kwangwoon Univ."),
        "석계":        .init(ja: "ソッケ",               en: "Seokgye"),
        "신이문":      .init(ja: "シニムン",              en: "Sinimun"),
        "외대앞":      .init(ja: "ウェデアプ",            en: "Hankuk Univ. of Foreign Studies"),
        "회기":        .init(ja: "フェギ",               en: "Hoegi"),
        "청량리":      .init(ja: "チョンニャンニ",         en: "Cheongnyangni"),
        "제기동":      .init(ja: "チェギドン",            en: "Jegi-dong"),
        "신설동":      .init(ja: "シンソルトン",           en: "Sinseol-dong"),
        "동묘앞":      .init(ja: "トンミョアプ",           en: "Dongmyo"),
        "동대문":      .init(ja: "トンデムン",            en: "Dongdaemun"),
        "종각":        .init(ja: "チョンガク",            en: "Jongak"),
        "서울역":      .init(ja: "ソウルヨク",            en: "Seoul Station"),
        "남영":        .init(ja: "ナミョン",              en: "Namyeong"),
        "용산":        .init(ja: "ヨンサン",              en: "Yongsan"),
        "노량진":      .init(ja: "ノリャンジン",           en: "Noryangjin"),
        "대방":        .init(ja: "テバン",               en: "Daebang"),
        "신길":        .init(ja: "シンギル",              en: "Singil"),
        "영등포":      .init(ja: "ヨンドゥンポ",           en: "Yeongdeungpo"),
        "신도림":      .init(ja: "シンドリム",            en: "Sindorim"),
        "구로":        .init(ja: "クロ",                 en: "Guro"),

        // ─── Line 1 경인선 (→인천) ─────────────────────────────────────
        "개봉":        .init(ja: "ケボン",               en: "Gaebong"),
        "오류동":      .init(ja: "オリュドン",            en: "Oryudong"),
        "온수":        .init(ja: "オンス",               en: "Onsu"),
        "역곡":        .init(ja: "ヨクゴク",              en: "Yeokgok"),
        "소사":        .init(ja: "ソサ",                 en: "Sosa"),
        "부천":        .init(ja: "プチョン",              en: "Bucheon"),
        "중동":        .init(ja: "チュンドン",            en: "Jungdong"),
        "송내":        .init(ja: "ソンネ",               en: "Songnae"),
        "부개":        .init(ja: "プゲ",                 en: "Bugae"),
        "부평":        .init(ja: "プピョン",              en: "Bupyeong"),
        "백운":        .init(ja: "ペグン",               en: "Baegun"),
        "동암":        .init(ja: "トンアム",              en: "Dongam"),
        "간석":        .init(ja: "カンソク",              en: "Ganseok"),
        "주안":        .init(ja: "チュアン",              en: "Juan"),
        "도화":        .init(ja: "トファ",               en: "Dohwa"),
        "제물포":      .init(ja: "チェムルポ",            en: "Jemulpo"),
        "도원":        .init(ja: "トウォン",              en: "Dowon"),
        "동인천":      .init(ja: "トンインチョン",         en: "Dong-Incheon"),
        "인천":        .init(ja: "インチョン",            en: "Incheon"),

        // ─── Line 1 경부선 (→신창) ─────────────────────────────────────
        "구일":        .init(ja: "クイル",               en: "Guil"),
        "가산디지털단지": .init(ja: "カサンデジタルタンジ", en: "Gasan Digital Complex"),
        "독산":        .init(ja: "トクサン",              en: "Doksan"),
        "금천구청":    .init(ja: "クムチョングチョン",       en: "Geumcheon-gu Office"),
        "시흥":        .init(ja: "シフン",               en: "Siheung"),
        "관악":        .init(ja: "クァナク",              en: "Gwanak"),
        "석수":        .init(ja: "ソクス",               en: "Seoksu"),
        "명학":        .init(ja: "ミョンハク",            en: "Myeonghak"),
        "안양":        .init(ja: "アニャン",              en: "Anyang"),
        "성결대":      .init(ja: "ソンギョルテ",           en: "Sungkyul Univ."),
        "중앙":        .init(ja: "チュンアン",            en: "Jungang"),
        "군포":        .init(ja: "クンポ",               en: "Gunpo"),
        "당정":        .init(ja: "タンジョン",            en: "Dangjeong"),
        "의왕":        .init(ja: "ウィワン",              en: "Uiwang"),
        "성균관대":    .init(ja: "ソンギュングァンデ",       en: "Sungkyunkwan Univ."),
        "화서":        .init(ja: "ファソ",               en: "Hwaseo"),
        "수원":        .init(ja: "スウォン",              en: "Suwon"),
        "세류":        .init(ja: "セリュ",               en: "Seryu"),
        "병점":        .init(ja: "ピョンジョム",           en: "Byeongjeom"),
        "세마":        .init(ja: "セマ",                 en: "Sema"),
        "오산대":      .init(ja: "オサンデ",              en: "Osan Univ."),
        "오산":        .init(ja: "オサン",               en: "Osan"),
        "진위":        .init(ja: "チヌィ",               en: "Jinwi"),
        "송탄":        .init(ja: "ソンタン",              en: "Songtan"),
        "서정리":      .init(ja: "ソジョンニ",            en: "Seojeongni"),
        "평택지제":     .init(ja: "ピョンテクチジェ",        en: "Pyeongtaekjije"),
        "봉명":        .init(ja: "ポンミョン",            en: "Bongmyeong"),
        "쌍용":        .init(ja: "サンヨン",              en: "Ssangyong"),
        "탕정":        .init(ja: "タンジョン",            en: "Tangjeong"),
        "평택":        .init(ja: "ピョンテク",            en: "Pyeongtaek"),
        "성환":        .init(ja: "ソンファン",            en: "Seonghwan"),
        "직산":        .init(ja: "チクサン",              en: "Jiksan"),
        "두정":        .init(ja: "トゥジョン",            en: "Dujeong"),
        "천안":        .init(ja: "チョナン",              en: "Cheonan"),
        "아산":        .init(ja: "アサン",               en: "Asan"),
        "배방":        .init(ja: "ペバン",               en: "Baebang"),
        "온양온천":    .init(ja: "オニャンオンチョン",       en: "Onyang Oncheon"),
        "신창":        .init(ja: "シンチャン",            en: "Sinchang"),
        "서동탄":      .init(ja: "ソドンタン",            en: "Seodongtan"),

        // ─── Line 2 ────────────────────────────────────────────────────
        "시청":        .init(ja: "シチョン",              en: "City Hall"),
        "을지로입구":  .init(ja: "ウルチロイック",          en: "Euljiro 1(il)-ga"),
        "을지로3가":   .init(ja: "ウルチロサムガ",          en: "Euljiro 3(sam)-ga"),
        "을지로4가":   .init(ja: "ウルチロサガ",           en: "Euljiro 4(sa)-ga"),
        "동대문역사문화공원": .init(ja: "トンデムン\n歴史文化公園", en: "Dongdaemun History & Culture Park"),
        "신당":        .init(ja: "シンダン",              en: "Sindang"),
        "상왕십리":    .init(ja: "サンワンシムニ",          en: "Sangwangsimni"),
        "왕십리":      .init(ja: "ワンシムニ",             en: "Wangsimni"),
        "한양대":      .init(ja: "ハニャンデ",             en: "Hanyang Univ."),
        "뚝섬":        .init(ja: "トゥクソム",            en: "Ttukseom"),
        "성수":        .init(ja: "ソンス",               en: "Seongsu"),
        "건대입구":    .init(ja: "コンデイック",           en: "Konkuk Univ."),
        "구의":        .init(ja: "クウィ",               en: "Guui"),
        "강변":        .init(ja: "カンビョン",            en: "Gangbyeon"),
        "잠실나루":    .init(ja: "チャムシルナル",          en: "Jamsil Naru"),
        "잠실":        .init(ja: "チャムシル",            en: "Jamsil"),
        "잠실새내":    .init(ja: "チャムシルセネ",          en: "Jamsil (Lotte World)"),
        "종합운동장":  .init(ja: "チョンハプウンドンジャン", en: "Sports Complex"),
        "삼성":        .init(ja: "サムソン",              en: "Samseong"),
        "선릉":        .init(ja: "ソルルン",              en: "Seolleung"),
        "역삼":        .init(ja: "ヨクサム",              en: "Yeoksam"),
        "강남":        .init(ja: "カンナム",              en: "Gangnam"),
        "교대":        .init(ja: "キョデ",               en: "Gyodae"),
        "서초":        .init(ja: "ソチョ",               en: "Seocho"),
        "방배":        .init(ja: "パンベ",               en: "Bangbae"),
        "사당":        .init(ja: "サダン",               en: "Sadang"),
        "낙성대":      .init(ja: "ナクソンデ",            en: "Nakseongdae"),
        "서울대입구":  .init(ja: "ソウルデイック",          en: "Seoul Nat'l Univ."),
        "봉천":        .init(ja: "ポンチョン",            en: "Bongcheon"),
        "신림":        .init(ja: "シルリム",              en: "Sillim"),
        "신대방":      .init(ja: "シンデバン",            en: "Sindaebang"),
        "구로디지털단지": .init(ja: "クロデジタルタンジ",   en: "Guro Digital Complex"),
        "대림":        .init(ja: "テリム",               en: "Daerim"),
        "문래":        .init(ja: "ムルレ",               en: "Mullae"),
        "영등포구청":  .init(ja: "ヨンドゥンポグチョン",    en: "Yeongdeungpo-gu Office"),
        "당산":        .init(ja: "タンサン",              en: "Dangsan"),
        "합정":        .init(ja: "ハプチョン",            en: "Hapjeong"),
        "홍대입구":    .init(ja: "ホンデイック",           en: "Hongik Univ."),
        "신촌":        .init(ja: "シンチョン",            en: "Sinchon"),
        "이대":        .init(ja: "イデ",                 en: "Ewha Womans Univ."),
        "아현":        .init(ja: "アヒョン",              en: "Ahyeon"),
        "충정로":      .init(ja: "チュンジョンノ",         en: "Chungjeongno"),
        "용답":        .init(ja: "ヨンダプ",              en: "Yongdap"),
        "신답":        .init(ja: "シンダプ",              en: "Sindap"),
        "도림천":      .init(ja: "トリムチョン",           en: "Dorimcheon"),
        "양천구청":    .init(ja: "ヤンチョングチョン",       en: "Yangcheon-gu Office"),
        "신정네거리":  .init(ja: "シンジョンネゴリ",        en: "Sinjeong Intersection"),
        "까치산":      .init(ja: "カチサン",              en: "Kkachisan"),

        // ─── Line 3 ────────────────────────────────────────────────────
        "대화":        .init(ja: "テファ",               en: "Daehwa"),
        "주엽":        .init(ja: "チュヨプ",              en: "Juyeop"),
        "정발산":      .init(ja: "チョンバルサン",         en: "Jeongbalsan"),
        "마두":        .init(ja: "マドゥ",               en: "Madu"),
        "백석":        .init(ja: "ペクソク",              en: "Baekseok"),
        "대곡":        .init(ja: "テゴク",               en: "Daegok"),
        "화정":        .init(ja: "ファジョン",            en: "Hwajeong"),
        "원당":        .init(ja: "ウォンダン",            en: "Wondang"),
        "원흥":        .init(ja: "ウォンフン",            en: "Wonheung"),
        "삼송":        .init(ja: "サムソン",              en: "Samsong"),
        "지축":        .init(ja: "チチュク",              en: "Jichuk"),
        "구파발":      .init(ja: "クパバル",              en: "Gupabal"),
        "연신내":      .init(ja: "ヨンシンネ",            en: "Yeonsinnae"),
        "불광":        .init(ja: "プルグァン",            en: "Bulgwang"),
        "녹번":        .init(ja: "ノクボン",              en: "Nokbeon"),
        "홍제":        .init(ja: "ホンジェ",              en: "Hongje"),
        "무악재":      .init(ja: "ムアクチェ",            en: "Muakjae"),
        "독립문":      .init(ja: "トンニムムン",           en: "Dongnimmun"),
        "경복궁":      .init(ja: "キョンボックン",         en: "Gyeongbokgung"),
        "안국":        .init(ja: "アングク",              en: "Anguk"),
        "종로3가":     .init(ja: "チョンノサムガ",         en: "Jongno 3(sam)-ga"),
        "종로5가":     .init(ja: "チョンノオガ",          en: "Jongno 5(o)-ga"),
        "충무로":      .init(ja: "チュンムロ",            en: "Chungmuro"),
        "동대입구":    .init(ja: "トンデイック",           en: "Dongguk Univ."),
        "약수":        .init(ja: "ヤクス",               en: "Yaksu"),
        "금호":        .init(ja: "クムホ",               en: "Geumho"),
        "옥수":        .init(ja: "オクス",               en: "Oksu"),
        "압구정":      .init(ja: "アプクジョン",           en: "Apgujeong"),
        "신사":        .init(ja: "シンサ",               en: "Sinsa"),
        "잠원":        .init(ja: "チャムウォン",           en: "Jamwon"),
        "고속터미널":  .init(ja: "コソクターミナル",        en: "Express Bus Terminal"),
        "남부터미널":  .init(ja: "ナムブターミナル",        en: "Seoul Nambu Bus Terminal"),
        "양재":        .init(ja: "ヤンジェ",              en: "Yangjae"),
        "매봉":        .init(ja: "メボン",               en: "Maebong"),
        "도곡":        .init(ja: "トゴク",               en: "Dogok"),
        "대치":        .init(ja: "テチ",                 en: "Daechi"),
        "학여울":      .init(ja: "ハンニョウル",           en: "Hangnyeoul"),
        "대청":        .init(ja: "テチョン",              en: "Daecheong"),
        "일원":        .init(ja: "イルォン",              en: "Irwon"),
        "수서":        .init(ja: "スソ",                 en: "Suseo"),
        "가락시장":    .init(ja: "カラクシジャン",          en: "Garak Market"),
        "경찰병원":    .init(ja: "キョンチャルビョンウォン", en: "Police Hospital"),
        "오금":        .init(ja: "オグム",               en: "Ogeum"),

        // ─── Line 4 ────────────────────────────────────────────────────
        "당고개":      .init(ja: "タンゴゲ",              en: "Danggogae"),
        "오남":        .init(ja: "オナム",                en: "Onam"),
        "진접":        .init(ja: "ジンジョプ",            en: "Jinjeop"),
        "상계":        .init(ja: "サンゲ",               en: "Sanggye"),
        "노원":        .init(ja: "ノウォン",              en: "Nowon"),
        "쌍문":        .init(ja: "サンムン",              en: "Ssangmun"),
        "수유":        .init(ja: "スユ",                 en: "Suyu"),
        "미아":        .init(ja: "ミア",                 en: "Mia"),
        "미아사거리":  .init(ja: "ミアサゴリ",            en: "Mia Sageori"),
        "길음":        .init(ja: "キルム",               en: "Gireum"),
        "성신여대입구": .init(ja: "ソンシンニョデイック",   en: "Sungshin Women's Univ."),
        "한성대입구":  .init(ja: "ハンソンデイック",        en: "Hansung Univ."),
        "혜화":        .init(ja: "ヘファ",               en: "Hyehwa"),
        "명동":        .init(ja: "ミョンドン",            en: "Myeongdong"),
        "회현":        .init(ja: "フェヒョン",            en: "Hoehyeon"),
        "숙대입구":    .init(ja: "スクテイック",           en: "Sookmyung Women's Univ."),
        "삼각지":      .init(ja: "サムガクチ",            en: "Samgakji"),
        "신용산":      .init(ja: "シンニョンサン",          en: "Sinyongsan"),
        "이촌":        .init(ja: "イチョン",              en: "Ichon"),
        "동작":        .init(ja: "トンジャク",            en: "Dongjak"),
        "총신대입구":  .init(ja: "チョンシンデイック",      en: "Chongshin Univ."),
        "남태령":      .init(ja: "ナムテリョン",           en: "Namtaeryeong"),
        "선바위":      .init(ja: "ソンバウィ",            en: "Seonbawi"),
        "경마공원":    .init(ja: "キョンマゴンウォン",      en: "Seoul Racecourse Park"),
        "대공원":      .init(ja: "テゴンウォン",           en: "Grand Park"),
        "과천":        .init(ja: "クァチョン",            en: "Gwacheon"),
        "정부과천청사": .init(ja: "チョンブクァチョンチョンサ", en: "Government Complex Gwacheon"),
        "인덕원":      .init(ja: "インドクウォン",          en: "Indeogwon"),
        "평촌":        .init(ja: "ピョンチョン",           en: "Pyeongchon"),
        "범계":        .init(ja: "ポムゲ",               en: "Beomgye"),
        "금정":        .init(ja: "クムジョン",            en: "Geumjeong"),
        "산본":        .init(ja: "サンボン",              en: "Sanbon"),
        "수리산":      .init(ja: "スリサン",              en: "Surisan"),
        "대야미":      .init(ja: "テヤミ",               en: "Daeyami"),
        "반월":        .init(ja: "バヌォル",              en: "Banwol"),
        "상록수":      .init(ja: "サンノクス",            en: "Sangnoksu"),
        "한대앞":      .init(ja: "ハンデアプ",            en: "Hanyang Univ. (Ansan)"),
        "고잔":        .init(ja: "コジャン",              en: "Gojan"),
        "초지":        .init(ja: "チョジ",               en: "Choji"),
        "안산":        .init(ja: "アンサン",              en: "Ansan"),
        "신길온천":    .init(ja: "シンギルオンチョン",      en: "Singil Hot Spring"),
        "정왕":        .init(ja: "チョンワン",            en: "Jeongwang"),
        "오이도":      .init(ja: "オイド",               en: "Oido"),

        // ─── Line 5 ────────────────────────────────────────────────────
        "방화":        .init(ja: "パンファ",              en: "Banghwa"),
        "개화산":      .init(ja: "ケファサン",            en: "Gaehwasan"),
        "김포공항":    .init(ja: "キンポゴンハン",          en: "Gimpo Int'l Airport"),
        "송정":        .init(ja: "ソンジョン",            en: "Songjeong"),
        "마곡":        .init(ja: "マゴク",               en: "Magok"),
        "발산":        .init(ja: "パルサン",              en: "Balsan"),
        "우장산":      .init(ja: "ウジャンサン",           en: "Ujangsan"),
        "화곡":        .init(ja: "ファゴク",              en: "Hwagok"),
        "신정":        .init(ja: "シンジョン",            en: "Sinjeong"),
        "목동":        .init(ja: "モクトン",              en: "Mokdong"),
        "오목교":      .init(ja: "オモッキョ",            en: "Omokgyo"),
        "양평":        .init(ja: "ヤンピョン",            en: "Yangpyeong"),
        "영등포시장":  .init(ja: "ヨンドゥンポシジャン",    en: "Yeongdeungpo Market"),
        "여의도":      .init(ja: "ヨウィド",              en: "Yeouido"),
        "여의나루":    .init(ja: "ヨウィナル",             en: "Yeouinaru"),
        "마포":        .init(ja: "マポ",                 en: "Mapo"),
        "공덕":        .init(ja: "コンドク",              en: "Gongdeok"),
        "애오개":      .init(ja: "エオゲ",               en: "Ae O Gae"),
        "서대문":      .init(ja: "ソデムン",              en: "Seodaemun"),
        "광화문":      .init(ja: "クァンファムン",          en: "Gwanghwamun"),
        "청구":        .init(ja: "チョング",              en: "Cheonggu"),
        "신금호":      .init(ja: "シンクムホ",            en: "Singeumho"),
        "행당":        .init(ja: "ヘンダン",              en: "Haengdang"),
        "마장":        .init(ja: "マジャン",              en: "Majang"),
        "답십리":      .init(ja: "タプシムニ",            en: "Dapsimni"),
        "장한평":      .init(ja: "チャンハンピョン",        en: "Janghanpyeong"),
        "군자":        .init(ja: "クンジャ",              en: "Gunja"),
        "아차산":      .init(ja: "アチャサン",            en: "Achasan"),
        "광나루":      .init(ja: "クァンナル",            en: "Gwangnaru"),
        "천호":        .init(ja: "チョノ",               en: "Cheonho"),
        "강동":        .init(ja: "カンドン",              en: "Gangdong"),
        "길동":        .init(ja: "キルトン",              en: "Gildong"),
        "굽은다리":    .init(ja: "クブンタリ",            en: "Gubeundari"),
        "명일":        .init(ja: "ミョンイル",            en: "Myeonil"),
        "고덕":        .init(ja: "コドク",               en: "Godeok"),
        "상일동":      .init(ja: "サンイルトン",           en: "Sangil-dong"),
        "마천":        .init(ja: "マチョン",              en: "Macheon"),
        "미사":        .init(ja: "ミサ",                 en: "Misa"),
        "하남풍산":    .init(ja: "ハナムプンサン",          en: "Hanam Pungsan"),
        "하남시청":    .init(ja: "ハナムシチョン",          en: "Hanam City Hall"),
        "하남검단산":  .init(ja: "ハナムコムダンサン",       en: "Hanam Geomdansan"),

        // ─── Line 6 ────────────────────────────────────────────────────
        "신내":        .init(ja: "シンネ",               en: "Sinnae"),
        "봉화산":      .init(ja: "ポンファサン",           en: "Bonghwasan"),
        "화랑대":      .init(ja: "ファランデ",            en: "Hwarangdae"),
        "태릉입구":    .init(ja: "テルンイック",           en: "Taereung"),
        "돌곶이":      .init(ja: "トルゴジ",              en: "Doldaegabi"),
        "상월곡":      .init(ja: "サンウォルゴク",          en: "Sangwolgok"),
        "월곡":        .init(ja: "ウォルゴク",            en: "Wolgok"),
        "고려대":      .init(ja: "コリョデ",              en: "Korea Univ."),
        "안암":        .init(ja: "アナム",               en: "Anam"),
        "보문":        .init(ja: "ポムン",               en: "Bomun"),
        "창신":        .init(ja: "チャンシン",            en: "Changsin"),
        "버티고개":    .init(ja: "ポティゴゲ",            en: "Beodaegogae"),
        "한강진":      .init(ja: "ハンガンジン",           en: "Hangangjin"),
        "이태원":      .init(ja: "イテウォン",            en: "Itaewon"),
        "녹사평":      .init(ja: "ノクサピョン",           en: "Noksapyeong"),
        "효창공원앞":  .init(ja: "ヒョチャンゴンウォンアプ", en: "Hyochang Park"),
        "대흥":        .init(ja: "テフン",               en: "Daeheung"),
        "광흥창":      .init(ja: "クァンフンチャン",        en: "Gwangheungchang"),
        "상수":        .init(ja: "サンス",               en: "Sangsu"),
        "망원":        .init(ja: "マンウォン",            en: "Mangwon"),
        "마포구청":    .init(ja: "マポグチョン",           en: "Mapo-gu Office"),
        "월드컵경기장": .init(ja: "ウォルドゥコプ\nキョンギジャン", en: "World Cup Stadium"),
        "디지털미디어시티": .init(ja: "デジタルメディアシティ", en: "Digital Media City"),
        "수색":        .init(ja: "スセク",               en: "Susaek"),
        "증산":        .init(ja: "チュンサン",            en: "Jeungsan"),
        "새절":        .init(ja: "セジョル",              en: "Saejol"),
        "응암":        .init(ja: "ウンアム",              en: "Eungam"),

        // ─── Line 7 ────────────────────────────────────────────────────
        "장암":        .init(ja: "チャンアム",            en: "Jangam"),
        "수락산":      .init(ja: "スラクサン",            en: "Suraksan"),
        "마들":        .init(ja: "マドゥル",              en: "Madeul"),
        "중계":        .init(ja: "チュンゲ",              en: "Junggye"),
        "하계":        .init(ja: "ハゲ",                 en: "Hagye"),
        "공릉":        .init(ja: "コンヌン",              en: "Gongneung"),
        "먹골":        .init(ja: "モッコル",              en: "Meokgol"),
        "중화":        .init(ja: "チュンファ",            en: "Junghwa"),
        "상봉":        .init(ja: "サンボン",              en: "Sangbong"),
        "면목":        .init(ja: "ミョンモク",            en: "Myeonmok"),
        "사가정":      .init(ja: "サガジョン",            en: "Sagajeong"),
        "용마산":      .init(ja: "ヨンマサン",            en: "Yongmasan"),
        "중곡":        .init(ja: "チュンゴク",            en: "Junggok"),
        "어린이대공원": .init(ja: "オリニデゴンウォン",     en: "Children's Grand Park"),
        "뚝섬유원지":  .init(ja: "トゥクソムユウォンジ",    en: "Ttukseom Resort"),
        "청담":        .init(ja: "チョンダム",            en: "Cheongdam"),
        "강남구청":    .init(ja: "カンナムグチョン",        en: "Gangnam-gu Office"),
        "학동":        .init(ja: "ハクトン",              en: "Hakdong"),
        "논현":        .init(ja: "ノニョン",              en: "Nonhyeon"),
        "반포":        .init(ja: "パンポ",               en: "Banpo"),
        "내방":        .init(ja: "ネバン",               en: "Naebang"),
        "이수":        .init(ja: "イス",                 en: "Isu"),
        "남성":        .init(ja: "ナムソン",              en: "Namseong"),
        "숭실대입구":  .init(ja: "スンシルデイック",        en: "Sungsil Univ."),
        "상도":        .init(ja: "サンド",               en: "Sangdo"),
        "장승배기":    .init(ja: "チャンスンベギ",          en: "Jangseungbaegi"),
        "신대방삼거리": .init(ja: "シンデバンサムゴリ",     en: "Sindaebang Sageori"),
        "보라매":      .init(ja: "ポラメ",               en: "Boramae"),
        "신풍":        .init(ja: "シンプン",              en: "Sinpung"),
        "남구로":      .init(ja: "ナムグロ",              en: "Nam-Guro"),
        "철산":        .init(ja: "チョルサン",            en: "Cheolsan"),
        "광명사거리":  .init(ja: "クァンミョンサゴリ",      en: "Gwangmyeong Sageori"),
        "천왕":        .init(ja: "チョンワン",            en: "Cheonwang"),
        "까치울":      .init(ja: "カチウル",              en: "Kkachiul"),
        "부천종합운동장": .init(ja: "プチョン\nチョンハプウンドンジャン", en: "Bucheon Stadium"),
        "춘의":        .init(ja: "チュンウィ",            en: "Chunui"),
        "부천시청":    .init(ja: "プチョンシチョン",        en: "Bucheon City Hall"),
        "상동":        .init(ja: "サンドン",              en: "Sangdong"),
        "삼산체육관":  .init(ja: "サムサンチェユックァン",   en: "Samsan Gymnasium"),
        "굴포천":      .init(ja: "クルポチョン",           en: "Gulpocheon"),
        "부평구청":    .init(ja: "プピョングチョン",        en: "Bupyeong-gu Office"),

        // ─── Line 8 ────────────────────────────────────────────────────
        "별내":        .init(ja: "ピョルレ",              en: "Byeollae"),
        "별내별가람":  .init(ja: "ピョルレピョルガラム",     en: "Byeollae Byeolgaram"),
        "다산":        .init(ja: "タサン",               en: "Dasan"),
        "동구릉":      .init(ja: "トングリョン",           en: "Donggureung"),
        "구리":        .init(ja: "クリ",                 en: "Guri"),
        "암사":        .init(ja: "アムサ",               en: "Amsa"),
        "강동구청":    .init(ja: "カンドングチョン",        en: "Gangdong-gu Office"),
        "몽촌토성":    .init(ja: "モンチョントソン",        en: "Mongchon Toseong"),
        "석촌":        .init(ja: "ソクチョン",            en: "Seokchon"),
        "송파":        .init(ja: "ソンパ",               en: "Songpa"),
        "문정":        .init(ja: "ムンジョン",            en: "Munjeong"),
        "장지":        .init(ja: "チャンジ",              en: "Jangji"),
        "복정":        .init(ja: "ポクチョン",            en: "Bokjeong"),
        "남위례":      .init(ja: "ナムウィレ",            en: "Namwirye"),
        "산성":        .init(ja: "サンソン",              en: "Sanseong"),
        "남한산성입구": .init(ja: "ナムハンサンソンイック",  en: "Namhansanseong"),
        "단대오거리":  .init(ja: "タンデオゴリ",           en: "Dandae O-geori"),
        "신흥":        .init(ja: "シンフン",              en: "Sinheung"),
        "수진":        .init(ja: "スジン",               en: "Sujin"),
        "모란":        .init(ja: "モラン",               en: "Moran"),

        // ─── Line 9 ────────────────────────────────────────────────────
        "개화":        .init(ja: "ケファ",               en: "Gaehwa"),
        "공항시장":    .init(ja: "コンハンシジャン",        en: "Airport Market"),
        "신방화":      .init(ja: "シンパンファ",           en: "Sinbanghwa"),
        "마곡나루":    .init(ja: "マゴクナル",             en: "Magok Naru"),
        "양천향교":    .init(ja: "ヤンチョンヒャンギョ",     en: "Yangcheon Hyanggyo"),
        "가양":        .init(ja: "カヤン",               en: "Gayang"),
        "증미":        .init(ja: "チュンミ",              en: "Jeungmi"),
        "등촌":        .init(ja: "トゥンチョン",           en: "Deungchon"),
        "염창":        .init(ja: "ヨムチャン",            en: "Yeomchang"),
        "신목동":      .init(ja: "シンモクトン",           en: "Sinmokdong"),
        "선유도":      .init(ja: "ソニュド",              en: "Seonyudo"),
        "국회의사당":  .init(ja: "クゥェウィサダン",        en: "National Assembly"),
        "샛강":        .init(ja: "センガン",              en: "Saetgang"),
        "노들":        .init(ja: "ノドゥル",              en: "Nodeul"),
        "흑석":        .init(ja: "フクソク",              en: "Heukseok"),
        "구반포":      .init(ja: "クパンポ",              en: "Gubanpo"),
        "신반포":      .init(ja: "シンバンポ",            en: "Sinbanpo"),
        "사평":        .init(ja: "サピョン",              en: "Sapyeong"),
        "신논현":      .init(ja: "シンノニョン",           en: "Sinnonhyeon"),
        "언주":        .init(ja: "オンジュ",              en: "Eonju"),
        "선정릉":      .init(ja: "ソンジョンヌン",          en: "Seonjeongneung"),
        "삼성중앙":    .init(ja: "サムソンジュンアン",       en: "Samseong (Jungang)"),
        "봉은사":      .init(ja: "ポンウンサ",            en: "Bongeunsa"),
        "삼전":        .init(ja: "サムジョン",            en: "Samjeon"),
        "석촌고분":    .init(ja: "ソクチョンゴブン",        en: "Seokchongobun"),
        "송파나루":    .init(ja: "ソンパナル",            en: "Songpa Naru"),
        "한성백제":    .init(ja: "ハンソンペクチェ",        en: "Hanseong Baekje"),
        "올림픽공원":  .init(ja: "オリムピックコンウォン",   en: "Olympic Park"),
        "둔촌오륜":    .init(ja: "トゥンチョンオリュン",     en: "Dunchon Oryun"),
        "중앙보훈병원": .init(ja: "チュンアンポフンビョンウォン", en: "Veterans Hospital"),

        // ─── Line 10 / 공항철도 (Airport Railroad) ──────────────────────
        "계양":              .init(ja: "ケヤン",                en: "Gyeyang"),
        "검암":              .init(ja: "コマム",                en: "Geomam"),
        "청라국제도시":      .init(ja: "チョンナクッチェドシ",   en: "Cheongna Int'l City"),
        "영종":              .init(ja: "ヨンジョン",            en: "Yeongjong"),
        "운서":              .init(ja: "ウンソ",                en: "Unseo"),
        "공항화물청사":      .init(ja: "コンハンファムルチョンサ", en: "Airport Cargo Terminal"),
        "인천공항1터미널":   .init(ja: "インチョンコンハンT1",   en: "Incheon Int'l Airport T1"),
        "인천공항2터미널":   .init(ja: "インチョンコンハンT2",   en: "Incheon Int'l Airport T2"),

        // ─── Line 11 / 신분당선 (Shinbundang) ──────────────────────────
        "양재시민의숲":      .init(ja: "ヤンジェシミニスプ",    en: "Yangjae Citizen's Forest"),
        "청계산입구":        .init(ja: "チョンゲサンイック",     en: "Cheonggyesan"),
        "판교":              .init(ja: "パンギョ",              en: "Pangyo"),
        "정자":              .init(ja: "チョンジャ",            en: "Jeongja"),
        "미금":              .init(ja: "ミグム",                en: "Migeum"),
        "동천":              .init(ja: "ドンチョン",            en: "Dongcheon"),
        "수지구청":          .init(ja: "スジグチョン",          en: "Suji-gu Office"),
        "성복":              .init(ja: "ソンボク",              en: "Seongbok"),
        "상현":              .init(ja: "サンヒョン",            en: "Sanghyeon"),
        "광교중앙":          .init(ja: "クァンギョジュンアン",   en: "Gwanggyo Jungang"),
        "광교":              .init(ja: "クァンギョ",            en: "Gwanggyo"),

        // ─── Line 12 / 수인분당선 (Suin-Bundang) ───────────────────────
        "서울숲":            .init(ja: "ソウルスプ",            en: "Seoul Forest"),
        "압구정로데오":      .init(ja: "アックジョンロデオ",     en: "Apgujeong Rodeo"),
        "한티":              .init(ja: "ハンティ",              en: "Hanti"),
        "구룡":              .init(ja: "クリョン",              en: "Guryong"),
        "개포동":            .init(ja: "ケポドン",              en: "Gaepo-dong"),
        "대모산입구":        .init(ja: "テモサンイック",        en: "Daemosan"),
        "가천대":            .init(ja: "カチョンデ",            en: "Gachon Univ."),
        "태평":              .init(ja: "テピョン",              en: "Taepyeong"),
        "야탑":              .init(ja: "ヤタプ",                en: "Yatap"),
        "이매":              .init(ja: "イメ",                  en: "Imae"),
        "서현":              .init(ja: "ソヒョン",              en: "Seohyeon"),
        "수내":              .init(ja: "スネ",                  en: "Sunae"),
        "오리":              .init(ja: "オリ",                  en: "Ori"),
        "죽전":              .init(ja: "チュクチョン",          en: "Jukjeon"),
        "보정":              .init(ja: "ポジョン",              en: "Bojeong"),
        "구성":              .init(ja: "クソン",                en: "Guseong"),
        "신갈":              .init(ja: "シンガル",              en: "Singal"),
        "기흥":              .init(ja: "キフン",                en: "Giheung"),
        "상갈":              .init(ja: "サンガル",              en: "Sanggal"),
        "청명":              .init(ja: "チョンミョン",          en: "Cheongmyeong"),
        "영통":              .init(ja: "ヨントン",              en: "Yeongtong"),
        "망포":              .init(ja: "マンポ",                en: "Mangpo"),
        "매탄권선":          .init(ja: "メタンクォンソン",      en: "Maetan Gwonseon"),
        "수원시청":          .init(ja: "スウォンシチョン",      en: "Suwon City Hall"),
        "매교":              .init(ja: "メギョ",                en: "Maegyo"),
        "고색":              .init(ja: "コセク",                en: "Goseok"),
        "오목천":            .init(ja: "オモクチョン",          en: "Omokcheon"),
        "어천":              .init(ja: "オチョン",              en: "Eocheon"),
        "야목":              .init(ja: "ヤモク",                en: "Yamok"),
        "사리":              .init(ja: "サリ",                  en: "Sari"),
        "달월":              .init(ja: "タルウォル",            en: "Darwol"),
        "월곶":              .init(ja: "ウォルゴッ",            en: "Wolgot"),
        "소래포구":          .init(ja: "ソレポグ",              en: "Soraepogu"),
        "인천논현":          .init(ja: "インチョンノニョン",     en: "Incheon Nonhyeon"),
        "호구포":            .init(ja: "ホグポ",                en: "Hogupo"),
        "남동인더스파크":    .init(ja: "ナムドンインドスパク",   en: "Namdong Induspark"),
        "원인재":            .init(ja: "ウォンインジェ",        en: "Woninjae"),
        "연수":              .init(ja: "ヨンス",                en: "Yeonsu"),
        "송도":              .init(ja: "ソンド",                en: "Songdo"),
        "인하대":            .init(ja: "インハデ",              en: "Inha Univ."),
        "숭의":              .init(ja: "スンウィ",              en: "Sungui"),
        "신포":              .init(ja: "シンポ",                en: "Sinpo"),

        // ─── Line 13 / 경의중앙선 (Gyeongui-Jungang) ───────────────────
        "지평":              .init(ja: "チピョン",              en: "Jipyeong"),
        "용문":              .init(ja: "ヨンムン",              en: "Yongmun"),
        "원덕":              .init(ja: "ウォンドク",            en: "Wondeok"),
        "오빈":              .init(ja: "オビン",                en: "Obin"),
        "아신":              .init(ja: "アシン",                en: "Asin"),
        "국수":              .init(ja: "ククス",                en: "Guksu"),
        "신원":              .init(ja: "シヌォン",              en: "Sinwon"),
        "양수":              .init(ja: "ヤンス",                en: "Yangsu"),
        "운길산":            .init(ja: "ウンギルサン",          en: "Ungilsan"),
        "팔당":              .init(ja: "パルダン",              en: "Paldang"),
        "도심":              .init(ja: "ドシム",                en: "Dosim"),
        "덕소":              .init(ja: "トクソ",                en: "Deokso"),
        "도농":              .init(ja: "トノン",                en: "Donong"),
        "양정":              .init(ja: "ヤンジョン",            en: "Yangjeong"),
        "양원":              .init(ja: "ヤンウォン",            en: "Yangwon"),
        "망우":              .init(ja: "マンウ",                en: "Mangu"),
        "중랑":              .init(ja: "チュンナン",            en: "Jungnang"),
        "응봉":              .init(ja: "ウンボン",              en: "Eungbong"),
        "한남":              .init(ja: "ハンナム",              en: "Hannam"),
        "서빙고":            .init(ja: "ソビンゴ",              en: "Seobinggo"),
        "서강대":            .init(ja: "ソガンデ",              en: "Sogang Univ."),
        "가좌":              .init(ja: "カジャ",                en: "Gajwa"),
        "화전":              .init(ja: "ファジョン",            en: "Hwajeon"),
        "강매":              .init(ja: "カンメ",                en: "Gangmae"),
        "행신":              .init(ja: "ヘンシン",              en: "Haengsin"),
        "능곡":              .init(ja: "ヌングク",              en: "Neunggok"),
        "곡산":              .init(ja: "コクサン",              en: "Goksan"),
        "백마":              .init(ja: "ペンマ",                en: "Baengma"),
        "풍산":              .init(ja: "プンサン",              en: "Pungsan"),
        "일산":              .init(ja: "イルサン",              en: "Ilsan"),
        "탄현":              .init(ja: "タニョン",              en: "Tanhyeon"),
        "야당":              .init(ja: "ヤダン",                en: "Yadang"),
        "운정":              .init(ja: "ウンジョン",            en: "Unjeong"),
        "금촌":              .init(ja: "クムチョン",            en: "Geumchon"),
        "월롱":              .init(ja: "ウォルロン",            en: "Wollong"),
        "파주":              .init(ja: "パジュ",                en: "Paju"),
        "문산":              .init(ja: "ムンサン",              en: "Munsan"),
    ]

    // Helper: display name for a Korean station name given a language.
    // For Chinese, falls back through stationChineseNames → inline zh → Korean.
    // Traditional reads the generated table (built from those same two sources).
    static func displayName(for ko: String, language: StationLanguage) -> String {
        switch language.stationNames {
        case .korean:   return ko
        case .japanese: return stationLocale[ko]?.ja ?? ko
        case .english:  return stationLocale[ko]?.en ?? ko
        case .chinese:  return stationChineseNames[ko] ?? stationLocale[ko]?.zh ?? ko
        case .chineseTraditional: return stationChineseTraditionalNames[ko] ?? ko
        default:        return stationLocale[ko]?.en ?? ko
        }
    }

    /// 역 고르기 검색에 걸리는가 — 규칙은 `StationSearch`.
    static func stationMatches(_ ko: String, query: String) -> Bool {
        StationSearch.score(ko, query: query) != nil
    }

    // Helper: subtitle (Korean name) when non-Korean language is selected
    static func subtitle(for ko: String, language: StationLanguage) -> String? {
        language == .korean ? nil : ko
    }

    /// Korean original kept as the primary identifier, with the localised
    /// reading appended in parentheses for non-Korean modes. We do this
    /// rather than just translating because station names are proper
    /// nouns — Japanese tourists also need the Hangul form to read off
    /// the platform signs in Seoul.
    ///
    ///   "강남" (.korean)   → "강남"
    ///   "강남" (.japanese) → "강남 (江南)"
    ///   "강남" (.english)  → "강남 (Gangnam)"
    ///   "강남" (.chinese)  → "강남 (江南)"
    ///
    /// When the translation is identical to the Korean (or missing), just
    /// returns the Korean.
    static func displayBilingual(for ko: String, language: StationLanguage) -> String {
        guard language != .korean else { return ko }
        let translated = displayName(for: ko, language: language)
        return translated == ko ? ko : "\(ko) (\(translated))"
    }

    // MARK: - Kana sectioning

    /// Canonical order of kana row headers used for sectioned station lists.
    static let kanaIndexOrder: [String] = [
        "ア", "カ", "サ", "タ", "ナ", "ハ", "マ", "ヤ", "ラ", "ワ", "他"
    ]

    /// Returns the gojuon (五十音) row header for a station's Japanese
    /// display name — used as a section header in the station picker.
    /// e.g. "カンナム" → "カ", "ホンデイック" → "ハ", "イテウォン" → "ア".
    static func kanaInitial(for koStation: String) -> String {
        let ja = displayName(for: koStation, language: .japanese)
        guard let first = ja.unicodeScalars.first else { return "他" }
        switch first.value {
        case 0x30A1...0x30AA: return "ア"  // ア行 (incl. ァィゥェォ)
        case 0x30AB...0x30B4: return "カ"  // カ行 (incl. ガギグゲゴ)
        case 0x30B5...0x30BE: return "サ"  // サ行 (incl. ザジズゼゾ)
        case 0x30BF...0x30C9: return "タ"  // タ行 (incl. ダヂヅデド, ッ)
        case 0x30CA...0x30CE: return "ナ"  // ナ行
        case 0x30CF...0x30DD: return "ハ"  // ハ行 (incl. バビ…, パピ…)
        case 0x30DE...0x30E2: return "マ"  // マ行
        case 0x30E3...0x30E8: return "ヤ"  // ヤ行 (incl. ャュョ)
        case 0x30E9...0x30ED: return "ラ"  // ラ行
        case 0x30EE...0x30F4: return "ワ"  // ワ行 (incl. ヮヰヱヲン, ヴ)
        default:              return "他"
        }
    }

    // MARK: - Korean Hangul sectioning (가나다순)

    /// Canonical 가나다 order for Korean section headers. Doubled consonants
    /// are collapsed (ㄲ → ㄱ, ㄸ → ㄷ, etc.) so the index stays compact.
    static let hangulIndexOrder: [String] = [
        "ㄱ", "ㄴ", "ㄷ", "ㄹ", "ㅁ", "ㅂ", "ㅅ", "ㅇ", "ㅈ", "ㅊ", "ㅋ", "ㅌ", "ㅍ", "ㅎ", "#"
    ]

    /// Extracts the leading consonant of a Hangul syllable for sectioning.
    /// Doubled consonants are mapped to their base (ㄲ → ㄱ, etc.).
    static func hangulInitial(for koStation: String) -> String {
        guard let first = koStation.unicodeScalars.first else { return "#" }
        let v = first.value
        guard v >= 0xAC00 && v <= 0xD7A3 else { return "#" }
        let initials = ["ㄱ", "ㄲ", "ㄴ", "ㄷ", "ㄸ", "ㄹ", "ㅁ", "ㅂ", "ㅃ", "ㅅ", "ㅆ",
                        "ㅇ", "ㅈ", "ㅉ", "ㅊ", "ㅋ", "ㅌ", "ㅍ", "ㅎ"]
        let raw = initials[Int(v - 0xAC00) / 588]
        switch raw {
        case "ㄲ": return "ㄱ"
        case "ㄸ": return "ㄷ"
        case "ㅃ": return "ㅂ"
        case "ㅆ": return "ㅅ"
        case "ㅉ": return "ㅈ"
        default:   return raw
        }
    }

    // MARK: - English A–Z sectioning

    static let englishIndexOrder: [String] = {
        let letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map { String($0) }
        return letters + ["#"]
    }()

    static func englishInitial(for koStation: String) -> String {
        let en = displayName(for: koStation, language: .english).uppercased()
        guard let first = en.first else { return "#" }
        let s = String(first)
        return ("A"..."Z").contains(s) ? s : "#"
    }

    // MARK: - Per-language sort & section dispatch

    /// Comparison key used when sorting a station list in display order for
    /// the picker. Each language uses its own collation:
    ///   ko → 한글 Unicode (가나다)
    ///   ja → katakana (gojuon)
    ///   en → lowercase Latin (A-Z)
    ///   zh → Chinese display name (Unicode)
    static func sortKey(for koStation: String, language: StationLanguage) -> String {
        switch language.stationNames {
        case .korean:   return koStation
        case .japanese: return displayName(for: koStation, language: .japanese)
        case .english:  return displayName(for: koStation, language: .english).lowercased()
        case .chinese:  return displayName(for: koStation, language: .chinese)
        case .chineseTraditional: return displayName(for: koStation, language: .chineseTraditional)
        default:        return displayName(for: koStation, language: .english).lowercased()
        }
    }

    /// Whether the picker should use section headers for this language.
    /// Chinese uses a flat list (no good single-letter section system).
    static func usesSections(for language: StationLanguage) -> Bool {
        language.stationNames != .chinese && language.stationNames != .chineseTraditional
    }

    /// Ordered section keys for the chosen language.
    static func sectionOrder(for language: StationLanguage) -> [String] {
        switch language.stationNames {
        case .korean:   return hangulIndexOrder
        case .japanese: return kanaIndexOrder
        case .english:  return englishIndexOrder
        case .chinese:  return []
        case .chineseTraditional: return []
        default:        return englishIndexOrder
        }
    }

    /// Header key for a station in the chosen language.
    static func sectionInitial(for koStation: String, language: StationLanguage) -> String {
        switch language.stationNames {
        case .korean:   return hangulInitial(for: koStation)
        case .japanese: return kanaInitial(for: koStation)
        case .english:  return englishInitial(for: koStation)
        case .chinese:  return ""
        case .chineseTraditional: return ""
        default:        return englishInitial(for: koStation)
        }
    }
}

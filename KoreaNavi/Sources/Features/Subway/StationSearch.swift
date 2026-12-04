import Foundation

// MARK: - 역 검색

/// 역 고르기 검색. 역 수가 한정돼 있으니 조금이라도 걸리면 보여 주고, 잘 맞는 것을 위에 둔다.
///
/// 점수(작을수록 위):
///   0 이름과 같다 · 1 앞부분이 같다 · 2 들어 있다 (한국어 · 일본어 · 영어 · 중국어 간체 · 번체 표기 모두)
///   3 · 4 한글을 치는 중이거나("성ㅅ", "읻" → 이대) 초성만 쳤다("ㅎㄷㅇㄱ")
///   5 · 6 검색어가 역 이름보다 길다("성수동", "Hongik University") · 옛 로마자 표기("Pusan", "Kangnam")
///   7 이상 오타("선수" → 성수, "gangnm" → Gangnam). 틀린 글자 수만큼 뒤로 간다
///
/// 대소문자 · 띄어쓰기 · 문장부호 · 히라가나/가타카나 차이는 무시하고,
/// 끝에 붙인 "역"("성수역", "Seongsu Station", "聖水駅", "圣水站")은 떼고도 찾는다.
enum StationSearch {

    // MARK: 찾기

    /// `stations` 가운데 검색어에 걸리는 역. 잘 맞는 순서, 같은 점수끼리는 받은 순서 그대로.
    static func rank(_ stations: [String], query: String) -> [String] {
        let scores = scores(for: query)
        guard !scores.isEmpty else { return [] }
        return stations.enumerated()
            .compactMap { offset, ko in scores[ko].map { (ko: ko, score: $0, offset: offset) } }
            .sorted { ($0.score, $0.offset) < ($1.score, $1.offset) }
            .map(\.ko)
    }

    /// 검색어에 대한 이 역의 점수. 걸리지 않으면 nil.
    static func score(_ ko: String, query: String) -> Int? { scores(for: query)[ko] }

    /// 검색 버튼을 눌렀을 때 바로 골라도 되는 역 — 결과가 하나뿐이거나, 이름이 똑같은 역이 하나뿐일 때.
    static func confidentPick(_ ranked: [String], query: String) -> String? {
        guard let first = ranked.first else { return nil }
        if ranked.count == 1 { return first }
        let scores = scores(for: query)
        return scores[first] == 0 && scores[ranked[1]] != 0 ? first : nil
    }

    // MARK: 점수

    private static let lock = NSLock()
    private static var cached: (query: String, scores: [String: Int])?

    /// 전국 모든 역의 점수. 화면이 한 번 그려질 때 여러 번 불려서 마지막 검색어의 결과를 들고 있는다.
    private static func scores(for query: String) -> [String: Int] {
        lock.lock(); defer { lock.unlock() }
        if let cached, cached.query == query { return cached.scores }
        let q = Query(query)
        var out: [String: Int] = [:]
        if !q.variants.isEmpty {
            for entry in index {
                if let s = q.variants.compactMap({ score(entry, $0) }).min() { out[entry.ko] = s }
            }
        }
        cached = (query, out)
        return out
    }

    private static func score(_ e: Entry, _ v: Variant) -> Int? {
        var best = Int.max
        func take(_ s: Int) { if s < best { best = s } }

        // 0–2: 표기 그대로
        for key in e.plain {
            if key == v.text { return 0 }
            if key.hasPrefix(v.text) { take(1) } else if key.contains(v.text) { take(2) }
        }
        if best <= 2 { return best }

        // 3–4: 치는 중인 한글 · 초성
        if v.isHangul {
            if e.jamo.starts(with: v.jamo) { take(3) } else if contains(e.jamo, v.jamo) { take(4) }
            if v.isChosungOnly {
                if e.chosung.hasPrefix(v.text) { take(3) } else if e.chosung.contains(v.text) { take(4) }
            }
        }
        if best <= 3 { return best }

        // 5–6: 검색어가 이름보다 길다
        for key in e.plain where key.count >= 2 {
            if v.text.hasPrefix(key) { take(5) } else if v.text.contains(key) { take(6) }
        }
        if v.isHangul, e.jamo.count >= 4, v.jamo.starts(with: e.jamo) { take(5) }
        // 5–6: 옛 로마자 표기
        if v.isLatin, v.phonetic.count >= 2 {
            if e.phonetic == v.phonetic { take(4) }   // 소리가 똑같으면 "Kangnam" 은 강남대보다 강남이 먼저
            else if e.phonetic.hasPrefix(v.phonetic) { take(5) } else if e.phonetic.contains(v.phonetic) { take(6) }
        }
        if best <= 6 { return best }

        // 7+: 오타 — 이름 어느 부분과든 몇 글자 차이로 맞으면 된다
        if v.isHangul {
            let limit = v.jamo.count < 4 ? 0 : v.jamo.count < 7 ? 1 : v.jamo.count < 12 ? 2 : 3
            if limit > 0, let d = distance(v.jamo, in: e.jamo, limit: limit) { take(7 + d) }
        } else if v.isLatin || v.isKana {
            let limit = v.chars.count < 4 ? 0 : v.chars.count < 7 ? 1 : v.chars.count < 11 ? 2 : 3
            if limit > 0, let d = distance(v.chars, in: v.isLatin ? e.latin : e.kana, limit: limit) { take(7 + d) }
        }
        return best == Int.max ? nil : best
    }

    private static func contains(_ haystack: [Character], _ needle: [Character]) -> Bool {
        guard !needle.isEmpty, haystack.count >= needle.count else { return false }
        return (0...(haystack.count - needle.count)).contains { haystack[$0...].starts(with: needle) }
    }

    /// `needle` 과 `haystack` 의 어느 부분 사이의 가장 작은 편집 거리 (글자 바꾸기 · 빼기 · 넣기).
    /// `limit` 을 넘으면 nil.
    private static func distance(_ needle: [Character], in haystack: [Character], limit: Int) -> Int? {
        guard !needle.isEmpty, !haystack.isEmpty else { return nil }
        var prev = Array(0...needle.count)
        var best = prev[needle.count]
        for h in haystack {
            var cur = [0]   // 이름의 어디서 시작해도 된다
            cur.reserveCapacity(needle.count + 1)
            for (i, n) in needle.enumerated() {
                cur.append(min(prev[i] + (n == h ? 0 : 1), prev[i + 1] + 1, cur[i] + 1))
            }
            best = min(best, cur[needle.count])
            prev = cur
        }
        return best <= limit ? best : nil
    }

    // MARK: 색인

    private struct Entry {
        let ko: String
        let plain: [String]      // 다섯 표기를 다듬은 것
        let jamo: [Character]    // 한글 이름을 자모로 푼 것
        let chosung: String      // 초성만
        let latin: [Character]   // 영어 표기
        let phonetic: String     // 영어 표기를 소리 나는 대로 뭉갠 것
        let kana: [Character]    // 일본어 표기
    }

    private static let index: [Entry] = MetroLineData.allStationNames.map { ko in
        let languages: [StationLanguage] = [.korean, .japanese, .english, .chinese, .chineseTraditional]
        let keys = languages.map { fold(MetroLineData.displayName(for: ko, language: $0)) }
        var seen = Set<String>()
        return Entry(
            ko: ko,
            plain: keys.filter { !$0.isEmpty && seen.insert($0).inserted },
            jamo: jamo(keys[0]),
            chosung: chosung(keys[0]),
            latin: Array(keys[2]),
            phonetic: phonetic(keys[2]),
            kana: Array(keys[1])
        )
    }

    // MARK: 검색어

    private struct Variant {
        let text: String
        let chars: [Character]
        let jamo: [Character]
        let phonetic: String
        let isHangul: Bool
        let isChosungOnly: Bool
        let isLatin: Bool
        let isKana: Bool

        init(_ text: String) {
            self.text = text
            chars = Array(text)
            let scalars = text.unicodeScalars
            isHangul = scalars.contains { (0xAC00...0xD7A3).contains($0.value) || (0x3131...0x318E).contains($0.value) }
            isChosungOnly = !text.isEmpty && scalars.allSatisfy { (0x3131...0x314E).contains($0.value) }
            isLatin = !isHangul && scalars.contains { $0.isASCII && $0.properties.isAlphabetic }
            isKana = scalars.contains { (0x30A0...0x30FF).contains($0.value) }
            jamo = isHangul ? StationSearch.jamo(text) : []
            phonetic = isLatin ? StationSearch.phonetic(text) : ""
        }
    }

    private struct Query {
        let variants: [Variant]

        init(_ raw: String) {
            let q = fold(raw)
            guard !q.isEmpty else { variants = []; return }
            var texts = [q]
            for suffix in ["역", "駅", "站", "驛", "station"] where q.hasSuffix(suffix) && q.count > suffix.count {
                texts.append(String(q.dropLast(suffix.count)))
            }
            variants = texts.map(Variant.init)
        }
    }

    // MARK: 글자 다듬기

    /// 대소문자 · 띄어쓰기 · 문장부호 · 악센트를 지우고 히라가나는 가타카나로.
    private static func fold(_ s: String) -> String {
        let kana = s.applyingTransform(.hiraganaToKatakana, reverse: false) ?? s
        return KoreaNaviAttractions.normalize(kana).precomposedStringWithCanonicalMapping
            .filter { !"()（）,，、/".contains($0) }
    }

    private static let initials: [String] = ["ㄱ", "ㄲ", "ㄴ", "ㄷ", "ㄸ", "ㄹ", "ㅁ", "ㅂ", "ㅃ", "ㅅ", "ㅆ", "ㅇ", "ㅈ", "ㅉ", "ㅊ", "ㅋ", "ㅌ", "ㅍ", "ㅎ"]
    /// 겹모음 · 겹받침은 치는 순서대로 푼다 — "고" 는 "과" 의, "닭" 은 "달기" 의 앞부분이 된다.
    private static let medials: [String] = ["ㅏ", "ㅐ", "ㅑ", "ㅒ", "ㅓ", "ㅔ", "ㅕ", "ㅖ", "ㅗ", "ㅗㅏ", "ㅗㅐ", "ㅗㅣ", "ㅛ", "ㅜ", "ㅜㅓ", "ㅜㅔ", "ㅜㅣ", "ㅠ", "ㅡ", "ㅡㅣ", "ㅣ"]
    private static let finals: [String] = ["", "ㄱ", "ㄲ", "ㄱㅅ", "ㄴ", "ㄴㅈ", "ㄴㅎ", "ㄷ", "ㄹ", "ㄹㄱ", "ㄹㅁ", "ㄹㅂ", "ㄹㅅ", "ㄹㅌ", "ㄹㅍ", "ㄹㅎ", "ㅁ", "ㅂ", "ㅂㅅ", "ㅅ", "ㅆ", "ㅇ", "ㅈ", "ㅊ", "ㅋ", "ㅌ", "ㅍ", "ㅎ"]
    private static let compound: [Character: String] = [
        "ㄳ": "ㄱㅅ", "ㄵ": "ㄴㅈ", "ㄶ": "ㄴㅎ", "ㄺ": "ㄹㄱ", "ㄻ": "ㄹㅁ", "ㄼ": "ㄹㅂ", "ㄽ": "ㄹㅅ", "ㄾ": "ㄹㅌ", "ㄿ": "ㄹㅍ", "ㅀ": "ㄹㅎ", "ㅄ": "ㅂㅅ",
        "ㅘ": "ㅗㅏ", "ㅙ": "ㅗㅐ", "ㅚ": "ㅗㅣ", "ㅝ": "ㅜㅓ", "ㅞ": "ㅜㅔ", "ㅟ": "ㅜㅣ", "ㅢ": "ㅡㅣ",
    ]

    /// 한글을 자모로 푼다. 한글이 아닌 글자는 그대로 둔다.
    private static func jamo(_ s: String) -> [Character] {
        var out: [Character] = []
        for ch in s {
            if let v = ch.unicodeScalars.first?.value, ch.unicodeScalars.count == 1, (0xAC00...0xD7A3).contains(v) {
                let i = Int(v - 0xAC00)
                out += Array(initials[i / 588] + medials[(i % 588) / 28] + finals[i % 28])
            } else if let split = compound[ch] {
                out += Array(split)
            } else {
                out.append(ch)
            }
        }
        return out
    }

    private static func chosung(_ s: String) -> String {
        String(s.map { ch -> Character in
            guard let v = ch.unicodeScalars.first?.value, ch.unicodeScalars.count == 1, (0xAC00...0xD7A3).contains(v) else { return ch }
            return Character(initials[Int(v - 0xAC00) / 588])
        })
    }

    /// 로마자 표기 차이를 뭉갠다 — Pusan = Busan, Kangnam = Gangnam, Chamsil = Jamsil, Shinchon = Sinchon.
    private static func phonetic(_ s: String) -> String {
        var t = s
        for (from, to) in [("ch", "j"), ("sh", "s"), ("ph", "b"), ("eo", "o"), ("eu", "u"), ("oo", "u"), ("ae", "e"),
                           ("k", "g"), ("c", "g"), ("p", "b"), ("t", "d"), ("r", "l")] {
            t = t.replacingOccurrences(of: from, with: to)
        }
        var out = ""
        for ch in t where out.last != ch { out.append(ch) }
        return out
    }
}

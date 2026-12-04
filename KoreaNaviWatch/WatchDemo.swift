//
//  WatchDemo.swift
//  스크린샷용 데모 (DEBUG 전용): `-watchDemo riding` · `-watchDemo alight`
//  2호선 홍대입구 → 시청. 글은 아이폰이 보내는 것과 같은 낱말이다(scripts/i18n/navloc.json 에서 옮겨 옴).
//

#if DEBUG
import Foundation

enum WatchDemo {
    static var ride: RideSnapshot? {
        let index: Int
        switch UserDefaults.standard.string(forKey: "watchDemo") {
        case "riding": index = 2    // 이대 — 세 정거장 남음
        case "alight": index = 4    // 충정로 — 한 정거장 남았다
        default: return nil
        }
        let (line, stations, l) = table[language] ?? table["en"]!
        return RideSnapshot(
            id: "demo", line: line, lineColorHex: "#00A84D", stations: stations,
            index: index, at: .now, secondsPerStop: 120, transfers: false, vibrate: false,
            stopsUnits: [l[5]],   // 데모는 '세 정거장' 만 보인다
            labels: .init(getOffAt: l[0], nextStation: l[1], nextStopGetOff: l[2], getOffNow: l[3],
                          transfer: l[4]))
    }

    /// -AppleLanguages 로 고른 언어 → 표의 칸
    private static var language: String {
        let code = Locale.preferredLanguages.first ?? "en"
        if code.hasPrefix("zh-Hant") || code.hasPrefix("zh-TW") || code.hasPrefix("zh-HK") { return "zh-Hant" }
        if code.hasPrefix("zh") { return "zh-Hans" }
        if code.hasPrefix("pt") { return "pt-BR" }
        if code.hasPrefix("no") { return "nb" }
        return String(code.prefix { $0 != "-" })
    }

    /// 언어 → (노선, 역, [내릴 역 · 다음역 · 한 정거장 더 가세요 · 지금 내리세요 · 환승 · '3 정거장' 의 정거장])
    private static let table: [String: (String, [String], [String])] = [
        "ko": ("2호선", ["홍대입구", "신촌", "이대", "아현", "충정로", "시청"], ["내릴 역", "다음역", "한 정거장 더 가세요", "지금 내리세요!", "환승", "정거장"]),
        "ja": ("2号線", ["ホンデイック", "シンチョン", "イデ", "アヒョン", "チュンジョンノ", "シチョン"], ["降車駅", "次の駅", "あと1駅です", "今降りてください!", "乗換", "駅"]),
        "en": ("Line 2", ["Hongik Univ.", "Sinchon", "Ewha Womans Univ.", "Ahyeon", "Chungjeongno", "City Hall"], ["Get off at", "Next station", "One more stop to go", "Get off now!", "Transfer", "stops"]),
        "zh-Hans": ("2号线", ["弘大入口", "新村", "梨大", "阿岘", "忠正路", "市厅"], ["下车站", "下一站", "还有一站", "请立即下车!", "换乘", "站"]),
        "zh-Hant": ("2號線", ["弘大入口", "新村", "梨大", "阿峴", "忠正路", "市廳"], ["下車站", "下一站", "還有一站", "請立即下車!", "轉乘", "站"]),
        "de": ("Linie 2", ["Hongik Univ.", "Sinchon", "Ewha Womans Univ.", "Ahyeon", "Chungjeongno", "City Hall"], ["Aussteigen an", "Nächste Station", "Noch eine Station", "Jetzt aussteigen!", "Umstieg", "Stationen"]),
        "es": ("Línea 2", ["Hongik Univ.", "Sinchon", "Ewha Womans Univ.", "Ahyeon", "Chungjeongno", "City Hall"], ["Bajar en", "Próxima estación", "Falta una parada", "¡Baja ahora!", "Transbordo", "paradas"]),
        "fr": ("Ligne 2", ["Hongik Univ.", "Sinchon", "Ewha Womans Univ.", "Ahyeon", "Chungjeongno", "City Hall"], ["Descendre à", "Prochaine station", "Encore un arrêt", "Descendez maintenant !", "Correspondance", "arrêts"]),
        "it": ("Linea 2", ["Hongik Univ.", "Sinchon", "Ewha Womans Univ.", "Ahyeon", "Chungjeongno", "City Hall"], ["Scendi a", "Prossima stazione", "Ancora una fermata", "Scendi ora!", "Cambio", "fermate"]),
        "pt-BR": ("Linha 2", ["Hongik Univ.", "Sinchon", "Ewha Womans Univ.", "Ahyeon", "Chungjeongno", "City Hall"], ["Desça em", "Próxima estação", "Falta uma estação", "Desça agora!", "Baldeação", "estações"]),
        "ru": ("Линия 2", ["Hongik Univ.", "Sinchon", "Ewha Womans Univ.", "Ahyeon", "Chungjeongno", "City Hall"], ["Выход на станции", "Следующая станция", "Ещё одна остановка", "Выходите сейчас!", "Пересадка", "станции"]),
        "cs": ("Linka 2", ["Hongik Univ.", "Sinchon", "Ewha Womans Univ.", "Ahyeon", "Chungjeongno", "City Hall"], ["Výstup ve stanici", "Příští stanice", "Ještě jedna stanice", "Vystupte teď!", "Přestup", "stanice"]),
        "da": ("Linje 2", ["Hongik Univ.", "Sinchon", "Ewha Womans Univ.", "Ahyeon", "Chungjeongno", "City Hall"], ["Stå af ved", "Næste station", "Én station mere", "Stå af nu!", "Skift", "stationer"]),
        "el": ("Γραμμή 2", ["Hongik Univ.", "Sinchon", "Ewha Womans Univ.", "Ahyeon", "Chungjeongno", "City Hall"], ["Αποβίβαση στο", "Επόμενος σταθμός", "Ακόμα μία στάση", "Κατεβείτε τώρα!", "Μετεπιβίβαση", "στάσεις"]),
        "fi": ("Linja 2", ["Hongik Univ.", "Sinchon", "Ewha Womans Univ.", "Ahyeon", "Chungjeongno", "City Hall"], ["Jää pois asemalla", "Seuraava asema", "Vielä yksi asema", "Jää pois nyt!", "Vaihto", "asemaa"]),
        "id": ("Jalur 2", ["Hongik Univ.", "Sinchon", "Ewha Womans Univ.", "Ahyeon", "Chungjeongno", "City Hall"], ["Turun di", "Stasiun berikutnya", "Satu stasiun lagi", "Turun sekarang!", "Transit", "stasiun"]),
        "nb": ("Linje 2", ["Hongik Univ.", "Sinchon", "Ewha Womans Univ.", "Ahyeon", "Chungjeongno", "City Hall"], ["Gå av på", "Neste stasjon", "Én stasjon til", "Gå av nå!", "Bytte", "stasjoner"]),
        "nl": ("Lijn 2", ["Hongik Univ.", "Sinchon", "Ewha Womans Univ.", "Ahyeon", "Chungjeongno", "City Hall"], ["Uitstappen bij", "Volgend station", "Nog één halte", "Nu uitstappen!", "Overstap", "haltes"]),
        "pl": ("Linia 2", ["Hongik Univ.", "Sinchon", "Ewha Womans Univ.", "Ahyeon", "Chungjeongno", "City Hall"], ["Stacja docelowa", "Następna stacja", "Jeszcze jedna stacja", "Wysiądź teraz!", "Przesiadka", "stacje"]),
        "sv": ("Linje 2", ["Hongik Univ.", "Sinchon", "Ewha Womans Univ.", "Ahyeon", "Chungjeongno", "City Hall"], ["Kliv av vid", "Nästa station", "En station till", "Kliv av nu!", "Byte", "stationer"]),
        "th": ("สาย 2", ["Hongik Univ.", "Sinchon", "Ewha Womans Univ.", "Ahyeon", "Chungjeongno", "City Hall"], ["ลงที่", "สถานีถัดไป", "อีกหนึ่งสถานี", "ลงเดี๋ยวนี้!", "ต่อรถ", "สถานี"]),
        "tr": ("Hat 2", ["Hongik Univ.", "Sinchon", "Ewha Womans Univ.", "Ahyeon", "Chungjeongno", "City Hall"], ["İneceğin istasyon", "Sonraki istasyon", "Bir istasyon daha", "Şimdi in!", "Aktarma", "durak"]),
        "vi": ("Tuyến 2", ["Hongik Univ.", "Sinchon", "Ewha Womans Univ.", "Ahyeon", "Chungjeongno", "City Hall"], ["Xuống tại", "Ga tiếp theo", "Còn một ga nữa", "Xuống ngay!", "Chuyển tuyến", "ga"]),
        "ar": ("الخط 2", ["Hongik Univ.", "Sinchon", "Ewha Womans Univ.", "Ahyeon", "Chungjeongno", "City Hall"], ["انزل في", "المحطة التالية", "محطة واحدة أخرى", "انزل الآن!", "تبديل", "محطات"]),
    ]
}
#endif

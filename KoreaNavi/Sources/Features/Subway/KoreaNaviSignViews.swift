//
//  KoreaNaviSignViews.swift
//  KoreaNavi
//
//  새 짜임(설정 ▸ 앞으로 만들 기능 ▸ 새 디자인, `design.new`)의 그림 조각.
//  본보기는 지하철 승강장의 방면 표지판과 열차 안 노선 안내다:
//  노선 색 띠 하나, 그 아래 가장 큰 글자로 답 하나(어느 방면 · 몇 정거장), 나머지는 작은 줄.
//
//  노선 색은 그 노선(띠 · 배지 · 선로)에만 쓴다. 글자는 노선 색으로 칠하지 않는다 —
//  공항철도 하늘색, 수인분당선 노랑처럼 밝은 노선 색은 흰 바탕에서 읽히지 않는다.
//
//  상태 · 판단은 SubwayNavigatorView 가 갖고, 여기는 받은 값만 그린다.
//  모두에게 낼 때 SubwayNavigatorView 의 옛 짜임(legacy…)을 지운다.
//

import SwiftUI

// MARK: - 노선 색 위 글자색

extension Color {
    /// 이 색 바탕 위에 얹을 글자색 — 흰색과 먹색 중 대비가 큰 쪽.
    var signInk: Color {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        func linear(_ c: CGFloat) -> CGFloat { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let luminance = 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        let onWhite = 1.05 / (luminance + 0.05)
        let onBlack = (luminance + 0.05) / 0.05
        return onWhite >= onBlack ? .white : .black
    }
}

// MARK: - 표지판 틀

/// 노선 색 띠: 노선 배지 + "4호선 오이도행".
struct SignBand: View {
    let color: Color
    let badge: String
    let title: String
    /// VoiceOver 가 배지 대신 읽을 노선 이름.
    let lineName: String

    var body: some View {
        HStack(spacing: 10) {
            SignLineBadge(text: badge, fill: color.signInk, ink: color.signInk == .white ? color : .white)
                .accessibilityHidden(true)
            Text(title)
                .font(.title3).fontWeight(.bold)
                .foregroundStyle(color.signInk)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title.contains(lineName) ? title : "\(lineName), \(title)")
        .accessibilityAddTraits(.isHeader)
    }
}

/// 노선 번호 배지. 글자(GTX-A 등)는 자르지 않고 옆으로 늘어난다.
struct SignLineBadge: View {
    let text: String
    let fill: Color
    let ink: Color

    var body: some View {
        Text(text)
            .font(.subheadline).fontWeight(.black)
            .foregroundStyle(ink)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 5)
            .frame(minWidth: 28, minHeight: 28)
            .background(fill, in: Capsule())
    }
}

extension View {
    /// 표지판 판: 그림자 없는 반듯한 판에 가는 테두리.
    func signPlate() -> some View {
        self
            .background(KoreaNaviTheme.background)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(KoreaNaviTheme.separator, lineWidth: 1))
    }
}

/// 표지판 안의 한 줄: 작은 이름표 + 값(+ 읽는 법) + 오른쪽 끝 한마디.
struct SignRow: View {
    let label: String
    let value: String
    var reading: String? = nil
    var trailing: String? = nil

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // 큰 글자에서는 이름표와 값을 위아래로 세운다.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        layout {
            Text(label)
                .font(.subheadline).fontWeight(.semibold)
                .foregroundStyle(KoreaNaviTheme.labelSecondary)
                .frame(minWidth: 56, alignment: .leading)
            VStack(alignment: .leading, spacing: 0) {
                Text(value)
                    .font(.title2).fontWeight(.bold)
                    .foregroundStyle(KoreaNaviTheme.labelPrimary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                if let reading {
                    Text(reading)
                        .font(.subheadline)
                        .foregroundStyle(KoreaNaviTheme.labelSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            if let trailing {
                Spacer(minLength: 8)
                Text(trailing)
                    .font(.headline)
                    .foregroundStyle(KoreaNaviTheme.labelPrimary)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - 탑승 중: 남은 정거장

/// 탑승 중 표지판의 주인공 — 남은 정거장 수. 0 이면 숫자 대신 "지금 내리세요!".
struct SignStopsHero: View {
    let count: Int
    /// "정거장" — 숫자를 뺀 말.
    let unit: String
    let eta: String
    /// 0 정거장일 때 숫자 자리에 서는 말.
    let nowText: String

    @ScaledMetric(relativeTo: .largeTitle) private var numberSize: CGFloat = 76
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if count == 0 {
                Text(nowText)
                    .font(.largeTitle).fontWeight(.black)
                    .foregroundStyle(KoreaNaviTheme.go)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
            } else {
                Text(verbatim: "\(count)")
                    .font(.system(size: min(numberSize, 110), weight: .black))
                    .monospacedDigit()
                    .foregroundStyle(KoreaNaviTheme.labelPrimary)
                    .contentTransition(.numericText(countsDown: true))
                    .animation(reduceMotion ? nil : .default, value: count)
                Text(unit)
                    .font(.title2).fontWeight(.bold)
                    .foregroundStyle(KoreaNaviTheme.labelPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Spacer(minLength: 8)
            Text(eta)
                .font(.title3).fontWeight(.semibold)
                .foregroundStyle(KoreaNaviTheme.labelSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }
}

// MARK: - 탑승 중: 열차 안 노선 안내

/// 열차 문 위 노선 안내처럼 지금 역에서 내릴 역까지를 한 줄로.
/// 멀면 가운데를 줄이고(지금 · 다음 · ⋯ · 내릴 역), 세 정거장 안쪽이면 모든 역을 그린다.
struct SignRouteStrip: View {
    struct Node: Identifiable {
        enum Kind { case current, stop, gap, alight }
        let id: String
        let name: String
        let kind: Kind
    }

    let nodes: [Node]
    let color: Color

    /// 지금 역부터 내릴 역까지의 마디. `names` 는 화면 언어로 바꾼 역 이름.
    static func nodes(stations: [String], names: [String], currentIndex: Int) -> [Node] {
        let last = stations.count - 1
        guard last >= 0, names.count == stations.count else { return [] }
        let cur = min(max(currentIndex, 0), last)
        func node(_ i: Int) -> Node {
            Node(id: stations[i], name: names[i], kind: i == last ? .alight : (i == cur ? .current : .stop))
        }
        if last - cur <= 3 { return (cur...last).map(node) }
        return [node(cur), node(cur + 1), Node(id: "gap", name: "", kind: .gap), node(last)]
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(nodes.enumerated()), id: \.element.id) { idx, node in
                column(node, railBefore: idx > 0, railAfter: idx < nodes.count - 1)
            }
        }
    }

    private func column(_ node: Node, railBefore: Bool, railAfter: Bool) -> some View {
        VStack(spacing: 6) {
            // 지금 역 위에는 열차.
            Image(systemName: "tram.fill")
                .font(.body).fontWeight(.bold)
                .foregroundStyle(KoreaNaviTheme.labelPrimary)
                .opacity(node.kind == .current ? 1 : 0)
                .frame(height: 22)
                .accessibilityHidden(true)
            ZStack {
                HStack(spacing: 0) {
                    Rectangle().fill(railBefore ? color : .clear)
                    Rectangle().fill(railAfter ? color : .clear)
                }
                .frame(height: 6)
                marker(node.kind)
            }
            .frame(height: 26)
            Text(node.name)
                .font(.subheadline)
                .fontWeight(node.kind == .stop ? .regular : .bold)
                .foregroundStyle(KoreaNaviTheme.labelPrimary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 2)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func marker(_ kind: Node.Kind) -> some View {
        switch kind {
        case .current:
            // 채운 점 = 지금.
            Circle().fill(color).frame(width: 18, height: 18)
                .overlay(Circle().strokeBorder(KoreaNaviTheme.background, lineWidth: 3))
                .overlay(Circle().strokeBorder(color, lineWidth: 1).padding(-2))
        case .stop:
            Circle().fill(KoreaNaviTheme.background).frame(width: 14, height: 14)
                .overlay(Circle().strokeBorder(color, lineWidth: 3))
        case .gap:
            // 줄인 역들: 선로를 끊고 점 셋.
            HStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { _ in Circle().fill(color).frame(width: 5, height: 5) }
            }
            .padding(.horizontal, 6)
            .frame(height: 10)
            .background(KoreaNaviTheme.background)
            .accessibilityHidden(true)
        case .alight:
            // 겹고리 = 내릴 역.
            Circle().fill(KoreaNaviTheme.background).frame(width: 26, height: 26)
                .overlay(Circle().strokeBorder(color, lineWidth: 4))
                .overlay(Circle().fill(KoreaNaviTheme.labelPrimary).frame(width: 10, height: 10))
        }
    }
}

// MARK: - 경로 확인: 세로 노선

/// 출발 → 갈아타는 역 → 도착을 세로 노선 한 줄로. 선로는 타는 노선 색 그대로.
struct SignRouteList: View {
    struct Leg: Identifiable {
        let id: Int
        let color: Color
        let badge: String
        let lineName: String
        /// "2 정거장"
        let stops: String
        /// 이 구간에서 내리는 역(갈아타는 역 또는 도착역).
        let alight: String
    }

    let origin: String
    let legs: [Leg]
    /// "환승"
    let transferLabel: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            station(origin, above: nil, below: legs.first?.color, transfer: false)
            ForEach(Array(legs.enumerated()), id: \.element.id) { idx, leg in
                rail(leg)
                let next = idx + 1 < legs.count ? legs[idx + 1].color : nil
                station(leg.alight, above: leg.color, below: next, transfer: next != nil)
            }
        }
    }

    private static let railColumn: CGFloat = 30

    private func station(_ name: String, above: Color?, below: Color?, transfer: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(name)
                .font(.title2).fontWeight(.bold)
                .foregroundStyle(KoreaNaviTheme.labelPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
            if transfer {
                Text(transferLabel)
                    .font(.subheadline).fontWeight(.semibold)
                    .foregroundStyle(KoreaNaviTheme.labelSecondary)
                    .lineLimit(1)
                    .fixedSize()
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, Self.railColumn + 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .background(alignment: .leading) {
            ZStack {
                VStack(spacing: 0) {
                    Rectangle().fill(above ?? .clear)
                    Rectangle().fill(below ?? .clear)
                }
                .frame(width: 6)
                Circle().fill(KoreaNaviTheme.background).frame(width: 20, height: 20)
                    .overlay(Circle().strokeBorder(KoreaNaviTheme.labelPrimary, lineWidth: 3))
            }
            .frame(width: Self.railColumn)
        }
        .accessibilityElement(children: .combine)
    }

    private func rail(_ leg: Leg) -> some View {
        HStack(spacing: 8) {
            SignLineBadge(text: leg.badge, fill: leg.color, ink: leg.color.signInk)
                .accessibilityLabel(leg.lineName)
            Text(leg.stops)
                .font(.body).fontWeight(.semibold)
                .foregroundStyle(KoreaNaviTheme.labelSecondary)
            Spacer(minLength: 0)
        }
        .padding(.leading, Self.railColumn + 12)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .background(alignment: .leading) {
            Rectangle().fill(leg.color)
                .frame(width: 6)
                .frame(width: Self.railColumn)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 첫 화면: 역 한 줄

/// 첫 화면의 출발 · 도착 줄. 고른 역이 있으면 노선 배지와 역 이름, 없으면 물음 한 줄.
struct SignStationRow: View {
    /// 고른 역 이름(화면 언어). nil 이면 `placeholder` 를 보인다.
    let name: String?
    let placeholder: String
    /// 고른 역의 노선 배지: (글자, 색, 읽어 줄 이름).
    let lines: [(badge: String, color: Color, spoken: String)]
    var isBusy = false

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            if let name {
                Text(name)
                    .font(.title).fontWeight(.bold)
                    .foregroundStyle(KoreaNaviTheme.labelPrimary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                HStack(spacing: 4) {
                    ForEach(Array(lines.prefix(4).enumerated()), id: \.offset) { _, line in
                        SignLineBadge(text: line.badge, fill: line.color, ink: line.color.signInk)
                            .accessibilityLabel(line.spoken)
                    }
                }
            } else {
                // 빨강 = 누를 수 있는 것.
                Text(placeholder)
                    .font(.title2).fontWeight(.semibold)
                    .foregroundStyle(isBusy ? KoreaNaviTheme.labelSecondary : KoreaNaviTheme.accentText)
                    .fixedSize(horizontal: false, vertical: true)
                if isBusy { ProgressView() }
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.forward")
                .font(.footnote).fontWeight(.bold)
                .foregroundStyle(KoreaNaviTheme.labelTertiary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 6)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

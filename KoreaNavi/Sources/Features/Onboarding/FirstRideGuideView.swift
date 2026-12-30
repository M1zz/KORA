//
//  FirstRideGuideView.swift
//  KoreaNavi
//
//  한국 지하철을 처음 타는 사람을 위한 안내. 설정(언어 시트) ▸ 한국 지하철 처음 타기 에서 연다.
//  금액 · 요금 수치는 적지 않는다(바뀌면 틀린 안내가 된다).
//

import SwiftUI

enum FirstRideGuide {
    struct Step: Identifiable {
        let symbol: String
        let title: NavLoc
        let detail: NavLoc
        var id: String { symbol }
    }

    static let steps: [Step] = [
        Step(symbol: "creditcard.fill", title: .firstRideCardTitle, detail: .firstRideCardBody),
        Step(symbol: "ticket.fill", title: .firstRideSingleTitle, detail: .firstRideSingleBody),
        Step(symbol: "wave.3.right", title: .firstRideTapTitle, detail: .firstRideTapBody),
        Step(symbol: "arrow.triangle.branch", title: .firstRideDirectionTitle, detail: .firstRideDirectionBody),
        Step(symbol: "figure.walk", title: .firstRideExitTitle, detail: .firstRideExitBody),
        Step(symbol: "airplane", title: .firstRideAirportTitle, detail: .firstRideAirportBody),
    ]
}

struct FirstRideGuideView: View {
    let lang: StationLanguage

    @ScaledMetric(relativeTo: .title2) private var iconWidth: CGFloat = 36

    var body: some View {
        List {
            ForEach(FirstRideGuide.steps) { step in
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Image(systemName: step.symbol)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(KoreaNaviTheme.accent)
                        .frame(width: iconWidth)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(step.title.resolved(lang))
                            .font(.headline)
                            .foregroundStyle(KoreaNaviTheme.labelPrimary)
                        Text(step.detail.resolved(lang))
                            .font(.body)
                            .foregroundStyle(KoreaNaviTheme.labelSecondary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 6)
                .accessibilityElement(children: .combine)
            }
        }
        .navigationTitle(NavLoc.firstRideTitle.resolved(lang))
        .navigationBarTitleDisplayMode(.inline)
    }
}

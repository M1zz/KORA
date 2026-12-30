import SwiftUI
import StoreKit
import LeeoKit

/// KoreaNavi Pro 결제 화면. LeeoKit 의 표준 `LeeoPaywallView` 대신 쓰는 이유:
///  1. 문구가 앱 안 언어 선택(`StationLanguage`)을 따라야 한다. 표준 화면은 휴대폰 언어를
///     따르므로 이 화면만 다른 언어로 나온다.
///  2. 결제 시트를 띄울 창을 StoreKit 이 짐작하지 않게 `@Environment(\.purchase)` 로 산다.
///     짐작에 맡기면 아이패드에서 결제가 오류로 끝난다 (심사 2.1(b) 거절 사유).
/// 상품 로드·구매·복원·권한은 `KoreaNaviPro.shared.store`(LeeoStore)가 한다.
struct KoreaNaviPaywallView: View {
    let lang: StationLanguage
    /// 분석용: 어디서 열렸는지 ("arrival", "basic_ride", "exit_guide", "last_train", "luggage", "fare", "settings").
    let reason: String

    @ObservedObject private var pro = KoreaNaviPro.shared
    @Environment(\.purchase) private var purchaseAction
    @Environment(\.dismiss) private var dismiss

    private var store: LeeoStore { pro.store }
    private var product: Product? { store.products.first }

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                header
                benefits
                purchaseSection
                footer
            }
            .padding(.horizontal, 24)
            .padding(.top, 44)
            .padding(.bottom, 24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .background(KoreaNaviTheme.background.ignoresSafeArea())
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title2)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(KoreaNaviTheme.labelTertiary)
                    .padding(16)
            }
            .accessibilityLabel(NavLoc.proNotNow.resolved(lang))
        }
        .task {
            LeeoAnalyticsCenter.track(.paywallShown(reason: reason))
            await store.loadProducts()
        }
        .onChange(of: pro.hasPro) { _, hasPro in
            if hasPro { dismiss() }
        }
    }

    // MARK: - 들어온 문턱

    /// 들어온 문턱에 맞는 혜택의 아이콘(`NavLoc.proBenefits` 의 열쇠).
    /// 요금 · 캐리어 · 막차 · 출구에서 왔으면 그 혜택을, 탑승 · 도착 · 설정에서 왔으면 nil.
    private var entryIcon: String? {
        switch reason {
        case "exit_guide": return "door.right.hand.open"
        case "last_train": return "moon.stars.fill"
        case "luggage": return "suitcase.rolling.fill"
        case "fare": return "wonsign.circle.fill"
        default: return nil
        }
    }

    /// 머리말 아래 한 줄. 방금 누른 것이 무엇을 해 주는지를 먼저 말하고, 아니면 늘 하던 말.
    private var entrySubtitle: NavLoc {
        NavLoc.proBenefits.first { $0.icon == entryIcon }?.text ?? NavLoc.proSubtitle
    }

    // MARK: - 섹션

    private var header: some View {
        VStack(spacing: 10) {
            Image(systemName: "bell.badge.fill")
                .font(.system(size: 44))
                .foregroundStyle(KoreaNaviTheme.accent)
            Text(NavLoc.proTitle.resolved(lang))
                .font(.subheadline).fontWeight(.bold)
                .foregroundStyle(KoreaNaviTheme.accent)
            Text(NavLoc.proHeadline.resolved(lang))
                .font(.title).fontWeight(.black)
                .multilineTextAlignment(.center)
                .foregroundStyle(KoreaNaviTheme.labelPrimary)
            // "Korea Navi Pro" 같은 상품 이름이 두 줄로 갈라지지 않게 (띄어쓰기 없는 일본어·중국어에서 특히).
            Text(entrySubtitle.resolved(lang).replacingOccurrences(of: " Pro", with: "\u{00A0}Pro").replacingOccurrences(of: "Korea Navi", with: "Korea\u{00A0}Navi"))
                .font(.callout)
                .multilineTextAlignment(.center)
                .foregroundStyle(KoreaNaviTheme.labelSecondary)
        }
    }

    private var benefits: some View {
        VStack(alignment: .leading, spacing: 16) {
            // 머리말이 이미 말한 혜택(들어온 문턱)은 목록에서 한 번 더 말하지 않는다.
            ForEach(NavLoc.proBenefits.filter { $0.icon != entryIcon }, id: \.icon) { benefitRow($0.icon, $0.text) }
            benefitRow("infinity", NavLoc.proBenefitOneTime)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(KoreaNaviTheme.surface, in: RoundedRectangle(cornerRadius: KoreaNaviTheme.radiusLG))
    }

    private func benefitRow(_ icon: String, _ text: NavLoc) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: icon)
                .font(.body).fontWeight(.semibold)
                .foregroundStyle(KoreaNaviTheme.accent)
                .frame(width: 26)
            Text(text.resolved(lang))
                .font(.body)
                .foregroundStyle(KoreaNaviTheme.labelPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var purchaseSection: some View {
        if pro.hasPro {
            Label(NavLoc.proActive.resolved(lang), systemImage: "checkmark.seal.fill")
                .font(.headline)
                .foregroundStyle(KoreaNaviTheme.accent)
        } else if let product {
            VStack(spacing: 10) {
                Button {
                    Task { await store.purchase(product) { try await purchaseAction($0) } }
                } label: {
                    buyLabel(price: product.displayPrice)
                }
                .disabled(store.purchasingProductID != nil)
                // 결제가 실패하면 단추가 살짝 흔들린다.
                .leeoShake(trigger: store.lastError, when: store.lastError != nil)

                Text(NavLoc.proBilling.resolved(lang))
                    .font(.caption)
                    .foregroundStyle(KoreaNaviTheme.labelSecondary)

                if let error = store.lastError {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(KoreaNaviTheme.accentText)
                        .multilineTextAlignment(.center)
                }
            }
        } else if let price = Self.screenshotPrice {
            // 심사용 스크린샷: 명령줄 실행에는 StoreKit 설정이 붙지 않으므로 KoreaNavi.storekit 의 가격으로 그린다.
            VStack(spacing: 10) {
                buyLabel(price: price)
                Text(NavLoc.proBilling.resolved(lang))
                    .font(.caption)
                    .foregroundStyle(KoreaNaviTheme.labelSecondary)
            }
        } else if store.isLoadingProducts {
            // 가격을 불러오는 동안은 곧 나올 단추의 뼈대를 보여 준다.
            VStack(spacing: 10) {
                buyLabel(price: "₩0,000")
                Text(NavLoc.proBilling.resolved(lang))
                    .font(.caption)
                    .foregroundStyle(KoreaNaviTheme.labelSecondary)
            }
            .leeoSkeleton(true)
            .accessibilityHidden(true)
        } else {
            VStack(spacing: 12) {
                Text(NavLoc.proLoadFailed.resolved(lang))
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(KoreaNaviTheme.labelSecondary)
                Button(NavLoc.proRetry.resolved(lang)) {
                    Task { await store.loadProducts() }
                }
                .tint(KoreaNaviTheme.accent)
            }
            .padding(.vertical, 12)
        }
    }

    private func buyLabel(price: String) -> some View {
        Group {
            if store.purchasingProductID != nil {
                ProgressView().tint(KoreaNaviTheme.onAccent)
            } else {
                Text(NavLoc.proUnlockPrice.fill(lang, price))
                    .font(.headline)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(KoreaNaviTheme.accent, in: RoundedRectangle(cornerRadius: KoreaNaviTheme.radiusLG))
        .foregroundStyle(KoreaNaviTheme.onAccent)
    }

    /// DEBUG 스크린샷 전용 가격: `-KoreaNaviShotPrice '$6.99'`.
    private static var screenshotPrice: String? {
        #if DEBUG
        ScreenshotScene.isActive ? UserDefaults.standard.string(forKey: "KoreaNaviShotPrice") : nil
        #else
        nil
        #endif
    }

    private var footer: some View {
        Button {
            Task { await store.restore() }
        } label: {
            if store.isRestoring {
                ProgressView()
            } else {
                Text(NavLoc.proRestore.resolved(lang))
            }
        }
        .disabled(store.isRestoring)
        .font(.footnote)
        .tint(KoreaNaviTheme.labelSecondary)
    }
}

/// 언어 선택 시트(설정) 맨 위 ▸ 요금제와 응원. Pro 줄, 내 회원 카드, 개발자 응원하기, 선물 순서.
/// 심사에서 요구하는 "구매 복원" 경로는 Pro 줄이 여는 결제 화면에서 늘 닿는다.
///
/// ⚠️ 시트는 Pro 줄 하나에만 건다. List 안의 Section 에 건 수식어는 줄마다 따로 붙어
///    같은 시트를 여러 줄이 한꺼번에 띄우려 한다.
/// ⚠️ 칸 머리 · 응원 · 선물 문구는 LeeoKit 카탈로그의 것이라 앱 안 언어가 아니라 휴대폰 언어를 따른다
///    (앞으로 만들 기능 줄과 같다).
struct KoreaNaviPlanSection: View {
    let lang: StationLanguage

    @ObservedObject private var pro = KoreaNaviPro.shared
    @State private var showPaywall = false
    @State private var showGiftSupport = false

    var body: some View {
        Section {
            proRow
                .sheet(isPresented: $showPaywall) {
                    KoreaNaviPaywallView(lang: lang, reason: "settings")
                }
                .sheet(isPresented: $showGiftSupport) {
                    NavigationStack {
                        LeeoFeedbackView<KoreaNaviSpec>(initialType: .bug, extraInfo: pro.store.gift?.supportLines ?? [],
                                                   initialCategory: .purchase)
                    }
                }
            // 개발자 응원하기: 판매 중인 팁이 있어야 선다
            if let tipJar = pro.store.tipJar {
                TipRow(tipJar: tipJar)
            }
            if let gift = pro.store.gift {
                GiftRows(gift: gift, hasPro: pro.hasPro, onContactSupport: { showGiftSupport = true })
            }
        } header: {
            Text(LeeoTipText.planSection)
        } footer: {
            if let left = pro.freeRidesLeft, left == 0 {
                Text(NavLoc.proUsedUp.resolved(lang))
            } else if pro.freeRidesLeft == 1 {
                Text(NavLoc.proLastFreeRide.resolved(lang))
            }
        }
    }

    /// 결제 화면을 스스로 열거나, 산 사람에게 고맙다고 말하는 줄.
    @ViewBuilder
    private var proRow: some View {
        if pro.hasPro {
            // 산 사람은 눌러서 내 회원 카드로 들어간다
            LeeoPlanLink<KoreaNaviSpec>(.koreaNaviPro(lang)) {
                Label(NavLoc.proActive.resolved(lang), systemImage: "checkmark.seal.fill")
                    .foregroundStyle(KoreaNaviTheme.accent)
            } plans: {
                KoreaNaviPaywallView(lang: lang, reason: "settings")
            }
        } else {
            Button {
                showPaywall = true
            } label: {
                Label(NavLoc.proGet.resolved(lang), systemImage: "bell.badge.fill")
            }
            .foregroundStyle(KoreaNaviTheme.accent)
        }
    }
}

/// 선물 줄: 응원 줄 바로 아래. 받은 App Store 코드(오퍼 코드)는 여기서 넣고,
/// 판매를 연 뒤에는(`LeeoGiftConfig.sellsGifts`) Pro 를 다른 사람에게 보낸다.
///
/// ⚠️ 보내기는 `isAvailable`(판매가 열렸고 상품이 왔다), 받기는 `canRedeem` 을 본다.
///    판매가 닫혀 있어도 이미 결제했거나 보낸 선물이 있는 사람에게는 보내기 줄이 남는다.
///    코드를 다시 보거나 문의까지 갈 길이 있어야 한다.
/// `LeeoGiftStore` 는 따로 관찰한다. 상품은 앱이 뜬 뒤에 오는데 `LeeoStore` 는 그 변화를 알리지 않는다.
private struct GiftRows: View {
    @ObservedObject var gift: LeeoGiftStore
    let hasPro: Bool
    /// 선물이 안 되면 결제 번호·코드를 붙여 문의하게 한다. 문의 화면은 요금제 칸이 띄운다.
    let onContactSupport: () -> Void

    var body: some View {
        let sends = gift.isAvailable || gift.pendingCount > 0 || !gift.sentGifts.isEmpty
        // 이미 Pro 인 사람은 받을 것이 없다. 받은 적이 있으면 그 기록을 볼 수 있게만 남긴다.
        let receives = gift.canRedeem && (!hasPro || gift.redeemed != nil)
        if sends {
            NavigationLink {
                LeeoGiftView<KoreaNaviSpec>(gift: gift, showsRedeemLink: false,
                                       onContactSupport: onContactSupport)
            } label: {
                Label(LeeoGiftText.sendEntry, systemImage: "gift.fill")
            }
        }
        if receives {
            NavigationLink {
                LeeoGiftRedeemView<KoreaNaviSpec>(gift: gift, onContactSupport: onContactSupport)
            } label: {
                Label(LeeoGiftText.redeemEntry, systemImage: "giftcard")
            }
        }
    }
}

// MARK: - 개발자 응원하기 (팁)

/// 상품은 앱이 뜬 뒤에 온다. `LeeoTipJar` 를 따로 관찰해야 줄이 제때 선다.
private struct TipRow: View {
    @ObservedObject var tipJar: LeeoTipJar

    var body: some View {
        if tipJar.isAvailable {
            LeeoTipJarLink<KoreaNaviSpec>(tipJar: tipJar)
        }
    }
}

/// 팁을 부탁할 순간 — 목적지에 닿은 여정 수(`LeeoEngagement` 가 도착마다 센다). 큰 것부터.
enum KoreaNaviTipMoments {
    static let arrivals = [50, 20, 7]

    static func reached(arrivals count: Int, lang: StationLanguage) -> [LeeoTipMoment] {
        arrivals.filter { count >= $0 }.map {
            LeeoTipMoment(id: "arrived.\($0)", message: NavLoc.tipArrivals(count, lang))
        }
    }

    static func reachedNow(lang: StationLanguage) -> [LeeoTipMoment] {
        reached(arrivals: LeeoEngagement.shared.significantEventCount, lang: lang)
    }
}

// MARK: - Pro 가 여는 것 (페이월과 회원 카드 화면이 함께 읽는다 → LeeoPlanLink)

private extension NavLoc {
    static let proBenefits: [(icon: String, text: NavLoc)] = [
        ("lock.iphone", proBenefitLockScreen),
        ("waveform.and.mic", proBenefitAnnouncement),
        ("iphone.radiowaves.left.and.right", proBenefitAlight),
        ("door.right.hand.open", proBenefitExitGuide),
        ("moon.stars.fill", proBenefitLastTrain),
        ("suitcase.rolling.fill", proBenefitLuggage),
        ("wonsign.circle.fill", proBenefitFare),
    ]
}

private extension LeeoPlan {
    static func koreaNaviPro(_ lang: StationLanguage) -> LeeoPlan {
        LeeoPlan(id: "pro", name: "Pro", features: NavLoc.proBenefits.map {
            .init(icon: $0.icon, title: $0.text.resolved(lang))
        })
    }
}

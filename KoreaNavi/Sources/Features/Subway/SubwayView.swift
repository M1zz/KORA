import SwiftUI
import LeeoKit

/// Single-screen subway navigation host. Wraps the navigator in a
/// NavigationStack so the language picker can live in the standard
/// trailing toolbar slot.
struct SubwayView: View {
    @AppStorage(KoreaNaviOnboarding.completedKey) private var hasCompletedOnboarding = false
    @State private var showOnboarding = false
    @State private var showWhatsNew = false

    var body: some View {
        NavigationStack {
            SubwayNavigatorView()
                .navigationBarTitleDisplayMode(.inline)
        }
        .fullScreenCover(isPresented: $showOnboarding) {
            KoreaNaviOnboardingView(lang: .inAppChoice) {
                hasCompletedOnboarding = true
                showOnboarding = false
                // 허브 품질 탭의 온보딩 줄 — 새 설치 중 안내를 지나 들어온 몫.
                LeeoAnalyticsCenter.track(.custom(name: "onboarding_completed", parameters: [:]))
            }
            .foldConfined()
        }
        .sheet(isPresented: $showWhatsNew) {
            WhatsNewView(lang: .inAppChoice, items: KoreaNaviWhatsNew.currentItems)
        }
        .onAppear {
            KoreaNaviLaunch.firstScreenAppeared()
            guard !ScreenshotScene.isActive else { return }
            if !hasCompletedOnboarding {
                showOnboarding = true
                // 첫 설치: 새로 생긴 것은 띄우지 않고 지금 버전을 본 것으로 적는다.
                _ = KoreaNaviWhatsNew.shouldPresent(isFirstLaunch: true)
            } else if KoreaNaviWhatsNew.shouldPresent(isFirstLaunch: false) {
                showWhatsNew = true
            }
        }
    }
}

#Preview {
    SubwayView()
}

/// Fixed screen states for App Store screenshots, chosen with the launch
/// argument `-KoreaNaviShotScene <name>`. Only honoured in Debug builds.
enum ScreenshotScene: String {
    /// home: 출발역만 고른 첫 화면 (도착 카드는 비어 있다)
    case home, route, board, ride, search, language, paywall, exits

    static var current: ScreenshotScene? {
        #if DEBUG
        UserDefaults.standard.string(forKey: "KoreaNaviShotScene").flatMap(ScreenshotScene.init(rawValue:))
        #else
        nil
        #endif
    }

    static var isActive: Bool { current != nil }
}

import SwiftUI
import TrainBoardKit
import CoreLocation
import CoreSpotlight
import TipKit
import LeeoKit
import OSLog

// MARK: - Tips

/// Onboarding tip: tells the user they can long-press the station name
/// (or welcome title) to change the display language. Shown until the user
/// performs a long-press for the first time.
struct LanguageLongPressTip: Tip {
    static let didLongPress = Event(id: "language-long-press-discovered")
    /// 사용법 안내가 떠 있는 동안에는 팁을 띄우지 않는다(안내 위에 말풍선이 겹친다).
    @Parameter static var isOnboardingVisible: Bool = false

    let lang: StationLanguage

    var title: Text {
        Text(NavLoc.tipTitle.resolved(lang))
    }

    var message: Text? {
        Text(NavLoc.tipMessage.resolved(lang))
    }

    var image: Image? {
        Image(systemName: "hand.tap.fill")
    }

    var rules: [Rule] {
        [
            #Rule(Self.didLongPress) { $0.donations.count == 0 },
            #Rule(Self.$isOnboardingVisible) { $0 == false },
        ]
    }
}

/// One-time teaching tip explaining what to do with the next-stop card —
/// match the Hangul against the in-train LED display, and reverse direction
/// if it doesn't match.
struct NextStopVerifyTip: Tip {
    static let didBoardOnce = Event(id: "next-stop-verify-taught")

    let lang: StationLanguage

    var title: Text {
        Text(NavLoc.verifyTipTitle.resolved(lang))
    }

    var message: Text? {
        Text(NavLoc.verifyTipMessage.resolved(lang))
    }

    var image: Image? {
        Image(systemName: "tram.fill")
    }

    var rules: [Rule] {
        [#Rule(Self.didBoardOnce) { $0.donations.count == 0 }]
    }
}

// MARK: - Navigator View

struct SubwayNavigatorView: View {
    @Environment(\.foldLayout) private var fold
    /// 새 짜임(표지판) 미리 써 보기 — 설정 ▸ 앞으로 만들 기능 ▸ 새 디자인. 기본은 꺼짐.
    /// 켜면 `sign…` 화면(이 파일 맨 아래 + KoreaNaviSignViews.swift), 끄면 지금 화면 그대로.
    @AppStorage(LeeoPreview.key("design.new")) private var newDesign = false
    /// 새 짜임 표지판의 가장 큰 글자(방면 · 도착역). 글자 크기 설정을 따라 커진다.
    @ScaledMetric(relativeTo: .largeTitle) private var signHeroSize: CGFloat = 46
    @AppStorage("kora.current_station") private var persistedFromStation: String = ""
    @AppStorage("kora.destination_station") private var persistedToStation: String = ""
    /// 최근 고른 도착역(최신이 앞, 줄바꿈으로 구분). 앱을 실수로 꺼도 첫 화면에서 한 번에 다시 고른다.
    @AppStorage("kora.recent_destinations") private var recentDestinationsRaw: String = ""
    private static let recentDestinationLimit = 3
    /// Siri 로 고른 도착역 (→ Common/Services/KoreaNaviIntents.swift)
    @Bindable private var intentRouter = KoreaNaviIntentRouter.shared
    @State private var fromStation: String? = nil
    @State private var toStation: String? = nil
    @State private var showFromPicker = false
    @State private var showToPicker = false
    @State private var showLanguagePicker = false
    /// 촬영 화면(독립된 전체 화면). 경로 화면 · 노선 화면의 카메라 버튼과 화면 끝 스와이프가 연다.
    @State private var showDirectionCamera = false
    /// 구간마다 하나씩, 경로가 정해질 때 미리 만들어 둔 행선지 판정기.
    @State private var scanJudges: [TrainBoardJudge] = []
    /// 박스 안 스와이프로 미리 보고 있는 뒤 구간. nil = 지금 구간을 보고 있다.
    /// 미리 보기는 화면만 덮는다 — 탑승 상태 · 역 세기는 그대로 간다.
    @State private var previewIdx: Int? = nil
    @State private var selectedJourneyIdx = 0
    /// "" = auto-detect from system locale; otherwise StationLanguage.rawValue
    @AppStorage("kora.display_language") private var languagePref: String = ""
    /// Index of the current "ride block" (= one subway segment). Increments by 1
    /// every time the user confirms they've alighted from a train. When equal to
    /// `journey.segments.count`, the journey is finished.
    @State private var currentBlockIdx: Int = 0
    /// Siri 하차 알림: 지금 위치로 출발역을 찾았고, 경로가 서면 첫 열차에 탄다.
    @State private var boardAfterLocate = false

    /// When the user tapped "boarded" for the current segment. While non-nil,
    /// the ride block shows an in-transit view (estimated current station,
    /// stops remaining, ETA). Tapping the action bar again advances to the
    /// next segment.
    @State private var boardedAt: Date? = nil

    /// True while the user is correcting the current-train-position estimate
    /// from the in-transit view.
    @State private var showPositionCorrection = false

    /// Orange "position uncertain" treatment shown around the in-transit card.
    /// `uncertainVisible` keeps it on screen while it drains; `uncertainBorderTrim`
    /// (1→0) makes the border visibly count down so the rider can anticipate it
    /// vanishing instead of it blinking out. `uncertainDrainGen` cancels a stale
    /// drain if the position goes uncertain again mid-fade.
    @State private var uncertainVisible = false
    @State private var uncertainBorderTrim: CGFloat = 1
    @State private var uncertainDrainGen = 0
    private let uncertainDrainSeconds: Double = 1.6

    private var displayLanguage: StationLanguage {
        guard !languagePref.isEmpty,
              let explicit = StationLanguage(rawValue: languagePref)
        else { return StationLanguage.resolveFromSystemLocale() }
        return explicit
    }

    // Location detection
    @State private var isLocating = false
    @State private var locationError: String? = nil
    @State private var didAutoLocate = false
    private let locationService = LocationService()

    // Transit position tracker (announcement + realtime + GPS + accelerometer + time)
    @StateObject private var positionTracker = TransitPositionTracker()
    // Listens to the train's PA announcements ("이번 역은 …") for ground-truth position.
    @StateObject private var announcer = StationAnnouncementListener()

    @State private var journeyConfirmed = false
    @State private var inTransitTramY: CGFloat = 0
    @State private var alightShakeCount: Int = 0
    @State private var maxCompletedIdx: Int = -1
    @State private var showRevisitAlert = false
    @State private var confirmingEnd = false
    @State private var revisitFromIdx: Int? = nil
    @State private var terminiOverride: [Int: String] = [:]
    @State private var boardDragOffset: CGFloat = 0
    @State private var boardHapticPhase: Int = 0
    @State private var transferDragOffset: CGFloat = 0
    @State private var transferHapticPhase: Int = 0
    @State private var alightDragOffset: CGFloat = 0
    @State private var alightHapticPhase: Int = 0
    /// Which segment index is currently "boarded" (-1 = none). Separate from
    /// boardedAt so that the old page keeps showing in-transit content while
    /// the new page slides in during the transfer animation.
    @State private var boardedSegmentIdx: Int = -1
    /// Direction of the last page change: true = forward (trailing→leading), false = backward.
    @State private var pageTransitionForward: Bool = true

    // KoreaNavi Pro: 여정 하나(첫 탑승 → 도착)를 무료 안내 탑승 1회로 센다.
    @ObservedObject private var pro = KoreaNaviPro.shared
    /// 이번 여정이 안내 탑승인지. nil = 아직 첫 열차에 타지 않음 (그때 정한다).
    @State private var journeyGuided: Bool? = nil
    @State private var showPaywall = false
    @State private var paywallReason = "arrival"
    /// 도착 화면을 다시 봐도(뒤로 넘겼다 돌아와도) 결제 화면은 여정마다 한 번만.
    @State private var arrivalPaywallShown = false
    /// 스크린샷 촬영용: 출구 안내 시트를 바로 띄운다.
    @State private var screenshotExitGuide = false
    /// 도착한 순간(좋은 인상일 때)에만 묻는 만족도 확인 — 결제 화면과 겹치지 않을 때.
    @State private var showReviewGate = false
    /// 사용법 안내를 마치기 전에는 위치 권한을 묻지 않는다 — 안내 첫 장 위에 권한 창이 겹친다.
    @AppStorage(KoreaNaviOnboarding.completedKey) private var hasCompletedOnboarding = false
    /// 이번 여정의 도착을 이미 셌는지 (뒤로 넘겼다 돌아와도 한 번만).
    @State private var arrivalRecorded = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    /// 설정 ▸ 손쉬운 사용 ▸ 대비 증가. 흐린 글자·얇은 테두리를 진하게 한다.
    private var highContrast: Bool { colorSchemeContrast == .increased }

    /// 잠금 화면 라이브 액티비티·안내방송 인식·하차 진동을 켤지. 결정 전(nil)과
    /// 스크린샷 장면은 켠다. 탑승 중에 Pro 를 사면 바로 켠다.
    private var guidedRide: Bool { journeyGuided != false || pro.hasPro }

    /// 출구 안내·막차 알림·캐리어 모드(Pro)는 무료 안내 탑승이 남아 있거나 이번 여정이 무료 안내 탑승일 때도 열린다.
    private var exitGuideUnlocked: Bool {
        pro.hasPro || journeyGuided == true || (pro.freeRidesLeft ?? 0) > 0
    }

    private func exitGuideButton(_ stationKo: String, tint: Color, flat: Bool = false) -> some View {
        ExitGuideButton(stationKo: stationKo, lang: displayLanguage, unlocked: exitGuideUnlocked, tint: tint, flat: flat) {
            paywallReason = "exit_guide"
            showPaywall = true
        }
    }

    private var journeys: [TransferJourney] {
        guard let f = fromStation, let t = toStation else { return [] }
        return MetroLineData.findAnyJourneys(from: f, to: t)
    }
    private var journey: TransferJourney? {
        journeys.indices.contains(selectedJourneyIdx) ? journeys[selectedJourneyIdx] : nil
    }

    var body: some View {
        // 아이폰 듀오를 펴면 고르는 쪽(가로면 왼쪽, 세로면 아래)에 지금 화면, 결과 쪽에 경로가 선다.
        // 접혀 있거나 보통 아이폰이면 지금 화면 그대로다 (LeeoKit Fold).
        FoldSplitView {
            navigatorBody
        } result: {
            foldResultPane
                .environment(\.foldLayout, .single)
        }
        .sheet(isPresented: $showFromPicker) {
            StationSearchSheet(
                title: NavLoc.currentStationTitle.resolved(displayLanguage),
                excluding: toStation,
                displayLanguage: displayLanguage,
                showNearby: true
            ) {
                fromStation = $0
                selectedJourneyIdx = 0
            }
        }
        .sheet(isPresented: $showToPicker) {
            StationSearchSheet(
                title: NavLoc.destinationTitle.resolved(displayLanguage),
                excluding: fromStation,
                displayLanguage: displayLanguage
            ) {
                toStation = $0
                selectedJourneyIdx = 0
            }
        }
        .sheet(isPresented: $showLanguagePicker) {
            LanguagePickerSheet(languagePref: $languagePref)
                .presentationDetents(ScreenshotScene.current == .language ? [.large] : [.medium, .large])
        }
        .sheet(isPresented: $showPaywall) {
            KoreaNaviPaywallView(lang: displayLanguage, reason: paywallReason)
        }
        .fullScreenCover(isPresented: $showDirectionCamera) {
            if let j = journey {
                DirectionCameraScreen(
                    targets: scanTargets(for: j),
                    // 경로 화면에서 열면 첫 구간, 노선 화면에서 열면 보고 있던 구간부터 본다.
                    preferred: journeyConfirmed ? min(previewIdx ?? currentBlockIdx, j.segments.count - 1) : 0,
                    displayLanguage: displayLanguage
                )
            }
        }
        .onChange(of: journey?.id, initial: true) { _, _ in
            // 경로가 정해지는 순간 모든 구간의 판정 재료를 만들어 둔다 (촬영 화면이 바로 쓴다).
            scanJudges = journey.map(makeScanJudges) ?? []
        }
        .sheet(isPresented: $screenshotExitGuide) {
            ExitGuideSheet(stationKo: "명동", lang: displayLanguage)
        }
        .sheet(isPresented: $showPositionCorrection) {
            if let j = journey, j.segments.indices.contains(currentBlockIdx) {
                PositionCorrectionSheet(
                    seg: j.segments[currentBlockIdx],
                    displayLanguage: displayLanguage,
                    estimatedStation: estimatedCurrentKo(in: j.segments[currentBlockIdx])
                ) { chosenKo in
                    applyPositionCorrection(to: chosenKo, in: j.segments[currentBlockIdx])
                }
                .presentationDetents([.medium, .large])
            }
        }
        .leeoReviewGate(KoreaNaviSpec.self, isPresented: $showReviewGate)
        .onAppear {
            #if DEBUG
            if ScreenshotScene.current != nil { applyScreenshotScene(); return }
            #endif
            // 지난번 출발역을 먼저 채운다. 위치를 쓸 수 있으면 지금 가까운 역으로 바뀐다.
            if fromStation == nil { fromStation = Self.rememberedStation(persistedFromStation) }
            autoLocateIfNeeded()
        }
        .onChange(of: hasCompletedOnboarding) { _, done in
            if done { autoLocateIfNeeded() }
        }
        .onChange(of: intentRouter.destination, initial: true) { _, destination in
            // Siri 에서 "○○ 가는 길"을 고르면 도착역을 채우고, 출발역은 지금 위치로 찾는다.
            guard let destination else { return }
            toStation = destination
            intentRouter.destination = nil
            if intentRouter.boardWhenReady {
                // "○○에서 내릴 때 알려 줘": 이미 열차 안이니 출발역을 지금 위치로 다시 찾은 뒤에 탄다.
                // 위치를 못 찾으면 타지 않는다 — 엉뚱한 역에서 센 안내는 내릴 역을 놓치게 한다. 화면에서 직접 타면 된다.
                intentRouter.boardWhenReady = false
                Task {
                    let oldFrom = fromStation
                    await detectCurrentStation()
                    guard locationError == nil else { return }
                    boardAfterLocate = true
                    // 출발역이 바뀌었으면 아래 journey 변경 처리가 탄다 (거기서 탑승 상태를 먼저 비우므로).
                    if fromStation == oldFrom { boardIfRequested() }
                }
            } else if fromStation == nil, !isLocating { Task { await detectCurrentStation() } }
        }
        // 최근에 간 역을 아이폰 검색에 싣고, 검색에서 누르면 그 역까지 가는 길을 연다.
        .task(id: recentDestinationsRaw + languagePref) {
            guard !ScreenshotScene.isActive else { return }
            await KoreaNaviSpotlight.index(recentDestinationsRaw.split(separator: "\n").map(String.init), language: displayLanguage)
        }
        .onContinueUserActivity(CSSearchableItemActionType) { activity in
            if let station = KoreaNaviSpotlight.station(from: activity) { intentRouter.destination = station }
        }
        .onChange(of: fromStation) { _, new in
            persistedFromStation = new ?? ""
        }
        .onChange(of: toStation) { _, new in
            persistedToStation = new ?? ""
            if let new { rememberDestination(new) }
            journeyGuided = nil
            arrivalPaywallShown = false
            arrivalRecorded = false
            journeyConfirmed = false
            maxCompletedIdx = -1
            revisitFromIdx = nil
            terminiOverride = [:]
        }
        .onChange(of: journey?.id) { _, _ in
            currentBlockIdx = 0
            previewIdx = nil
            boardedAt = nil
            boardedSegmentIdx = -1
            journeyGuided = nil
            arrivalPaywallShown = false
            arrivalRecorded = false
            journeyConfirmed = false
            maxCompletedIdx = -1
            revisitFromIdx = nil
            terminiOverride = [:]
            boardIfRequested()
        }
        // 열차에서 내렸거나 경로를 바꿨다 — 손목의 남은 정거장도 거둔다.
        .onChange(of: boardedAt == nil) { _, unboarded in
            if unboarded { KoreaNaviWatchLink.shared.publish(nil) }
        }
    }

    private var navigatorBody: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                if let j = journey {
                    if journeyConfirmed {
                        activeStepHost(for: j)
                            .zIndex(1)   // keep the incoming step ON TOP during the swap
                            .transition(reduceMotion ? .opacity : .asymmetric(
                                insertion: .move(edge: .trailing).combined(with: .opacity),
                                removal:   .move(edge: .leading).combined(with: .opacity)
                            ))
                    } else {
                        confirmView(for: j)
                            .zIndex(0)
                            .transition(reduceMotion ? .opacity : .asymmetric(
                                insertion: .move(edge: .bottom).combined(with: .opacity),
                                removal:   .move(edge: .bottom).combined(with: .opacity)
                            ))
                    }
                } else if fromStation != nil && toStation != nil {
                    VStack(spacing: 0) {
                        currentStationHeader
                        noRouteView
                    }
                    .transition(.opacity)
                } else if newDesign {
                    signHomeBody
                        .transition(.opacity)
                } else {
                    destinationFocusBody
                        .transition(.opacity)
                }
            }
            .animation(.spring(response: 0.38, dampingFraction: 0.82), value: journey == nil)
            .animation(.spring(response: 0.38, dampingFraction: 0.82), value: journeyConfirmed)

        }
    }

    // MARK: - Single-block UI (one block per subway ride)

    /// Shows ONLY the current ride block. Past blocks have folded away.
    /// After the last ride is boarded, the arrived block is shown.
    @ViewBuilder
    private func activeStepHost(for j: TransferJourney) -> some View {
        let pageCount = j.segments.count + 1
        let pageFwd = pageTransitionForward
        // 움직임 줄이기: 옆으로 미끄러지는 대신 겹쳐 바뀐다.
        let pageTransition: AnyTransition = reduceMotion ? .opacity : pageFwd
            ? .asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading))
            : .asymmetric(insertion: .move(edge: .leading), removal: .move(edge: .trailing))

        ZStack(alignment: .top) {
            if currentBlockIdx < j.segments.count {
                ScrollView {
                    rideBlock(seg: j.segments[currentBlockIdx],
                              segIdx: currentBlockIdx,
                              isLast: currentBlockIdx == j.segments.count - 1,
                              j: j)
                        .padding(.horizontal, 16)
                        .padding(.top, 14)
                        .padding(.bottom, 16)
                        .frame(maxWidth: .infinity, alignment: .top)
                }
                .scrollIndicators(.hidden)
                .id(currentBlockIdx)
                .transition(pageTransition)
            } else {
                ScrollView {
                    VStack(spacing: 16) {
                        finishedBlock(j: j)
                            .simultaneousGesture(pageSwipeGesture(in: j))
                        arrivalProNote
                        // 이미 Pro 인 사람이 또 한 번 무사히 내린 순간에만 응원을 부탁한다.
                        // 아직 안 산 사람에게는 위의 Pro 안내가 맞는 길이다.
                        if pro.hasPro, let tipJar = pro.store.tipJar {
                            LeeoTipAskSlot<KoreaNaviSpec>(tipJar: tipJar,
                                                     reached: KoreaNaviTipMoments.reachedNow(lang: displayLanguage))
                        }
                    }
                        .padding(.horizontal, 16)
                        .padding(.top, 22)
                        .padding(.bottom, 16)
                        .frame(maxWidth: .infinity, alignment: .top)
                }
                .scrollIndicators(.hidden)
                .id("finished")
                .transition(pageTransition)
                .task {
                    // 마지막 무료 안내 탑승으로 막 도착한 순간 — 알림 덕에 제대로 내린 바로
                    // 그때 한 번만 권한다. 그 뒤 기본 모드 여정에서는 저절로 띄우지 않는다.
                    let paywallDue = journeyGuided == true && !arrivalPaywallShown && pro.freeRidesLeft == 0
                    guard paywallDue else {
                        await recordArrival(willShowPaywall: false)
                        return
                    }
                    await recordArrival(willShowPaywall: true)
                    try? await Task.sleep(for: .seconds(1.2))
                    guard !Task.isCancelled else { return }
                    arrivalPaywallShown = true
                    paywallReason = "arrival"
                    showPaywall = true
                }
            }

            // 뒤 구간 미리 보기 — 지금 구간 위에 덮는다. 아래 장이 살아 있어야
            // 역 세기 · 잠금 화면 · 워치 갱신(그 장의 task)이 끊기지 않는다.
            if let p = previewIdx, j.segments.indices.contains(p) {
                ScrollView {
                    rideBlock(seg: j.segments[p], segIdx: p,
                              isLast: p == j.segments.count - 1, j: j)
                        .padding(.horizontal, 16)
                        .padding(.top, 14)
                        .padding(.bottom, 16)
                        .frame(maxWidth: .infinity, alignment: .top)
                }
                .scrollIndicators(.hidden)
                .background(KoreaNaviTheme.background)
                .id("preview-\(p)")
                .transition(pageTransition)
                .zIndex(2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.42, dampingFraction: 0.9), value: currentBlockIdx)
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.42, dampingFraction: 0.9), value: previewIdx)
        .clipped()
        .safeAreaInset(edge: .top, spacing: 0) {
            if !newDesign, currentBlockIdx < j.segments.count {
                rideHeader(for: j)
            }
        }
        // 새 짜임: 경로명과 카메라는 시스템 내비게이션 바에 선다.
        .toolbar {
            if newDesign, currentBlockIdx < j.segments.count {
                ToolbarItem(placement: .topBarLeading) { endJourneyButton }
                ToolbarItem(placement: .principal) { signRouteTitle(for: j) }
                ToolbarItem(placement: .topBarTrailing) { signCameraButton }
            }
        }
        .overlay(alignment: .trailing) {
            if currentBlockIdx < j.segments.count { cameraEdgeSwipe }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                let segIdx = currentBlockIdx
                let isValidSeg = j.segments.indices.contains(segIdx)
                let isLastSeg = segIdx == j.segments.count - 1
                let segBoarded = boardedSegmentIdx == segIdx
                if isValidSeg, previewIdx != nil {
                    // 미리 보는 중에는 밀어서 타기/환승이 아니라 돌아가는 길을 둔다.
                    backToCurrentRideButton(color: j.segments[segIdx].line.color)
                        .padding(.horizontal, 16)
                        .padding(.top, 10)
                        .padding(.bottom, 12)
                        .transition(.opacity)
                } else if isValidSeg {
                    if !segBoarded {
                        boardSlider(seg: j.segments[segIdx], j: j)
                            .padding(.horizontal, 16)
                            .padding(.top, 10)
                            .padding(.bottom, 4)
                            .transition(.asymmetric(
                                insertion: .move(edge: .bottom).combined(with: .opacity),
                                removal: .opacity))
                    } else if !isLastSeg {
                        transferSlider(seg: j.segments[segIdx], j: j)
                            .padding(.horizontal, 16)
                            .padding(.top, 10)
                            .padding(.bottom, 4)
                            .transition(.asymmetric(
                                insertion: .move(edge: .bottom).combined(with: .opacity),
                                removal: .opacity))
                    } else {
                        alightSlider(seg: j.segments[segIdx], finishedIdx: j.segments.count)
                            .padding(.horizontal, 16)
                            .padding(.top, 10)
                            .padding(.bottom, 4)
                            .transition(.asymmetric(
                                insertion: .move(edge: .bottom).combined(with: .opacity),
                                removal: .opacity))
                    }
                }
                if isValidSeg {
                    // 페이지 표시는 노선 박스 안에 있다 (rideBlock).
                    Color.clear.frame(height: 8)
                } else {
                    pageDotsIndicator(count: pageCount, current: currentBlockIdx, journey: j)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
            }
            // 투명도 줄이기: 비치는 유리 대신 불투명한 바탕(밀어서 타기 글자가 뒤 내용과 섞이지 않게).
            .background(reduceTransparency ? AnyShapeStyle(KoreaNaviTheme.background) : AnyShapeStyle(.ultraThinMaterial))
            .animation(.spring(response: 0.35, dampingFraction: 0.8), value: boardedAt != nil)
            .animation(.spring(response: 0.35, dampingFraction: 0.8), value: currentBlockIdx)
            .animation(.spring(response: 0.35, dampingFraction: 0.8), value: previewIdx)
        }
        .alert(revisitAlertTitle, isPresented: $showRevisitAlert) {
            Button(revisitStayLabel) {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                if let back = revisitFromIdx {
                    pageTransitionForward = false
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                        currentBlockIdx = back
                    }
                }
                revisitFromIdx = nil
            }
            Button(revisitConfirmLabel, role: .cancel) {
                revisitFromIdx = nil
            }
        }
    }

    // MARK: 노선 화면 헤더 · 카메라 진입

    /// 노선 화면 헤더: 가운데 경로명("성수 → 강남"), 오른쪽 카메라 버튼. 역 이름이 길면 말줄임.
    private func rideHeader(for j: TransferJourney) -> some View {
        let name = { (ko: String) in MetroLineData.displayName(for: ko, language: displayLanguage) }
        let from = name(j.segments.first?.stations.first ?? fromStation ?? "")
        let to = name(j.segments.last?.stations.last ?? toStation ?? "")
        return HStack(spacing: 8) {
            endJourneyButton
                .font(.body.weight(.semibold))
                .foregroundStyle(KoreaNaviTheme.labelSecondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
                .buttonStyle(.plain)
            HStack(spacing: 6) {
                Text(from).lineLimit(1).truncationMode(.tail)
                Image(systemName: "arrow.forward")
                    .font(.body.weight(.bold))
                    .foregroundStyle(KoreaNaviTheme.labelSecondary)
                Text(to).lineLimit(1).truncationMode(.tail)
            }
            .font(.headline)
            .foregroundStyle(KoreaNaviTheme.labelPrimary)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(from) → \(to)")
            .accessibilityAddTraits(.isHeader)
            cameraButton
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 2)
        .background(KoreaNaviTheme.background)
    }

    /// 여정을 그만두고 경로 화면으로 돌아간다. 타고 있을 때는 남은 정거장 셈이 사라지므로 한 번 묻는다.
    private var endJourneyButton: some View {
        Button {
            if boardedAt == nil { endJourney() } else { confirmingEnd = true }
        } label: {
            Image(systemName: "xmark")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(endGuidanceLabel)
        .accessibilityInputLabels([Text(endGuidanceLabel)])
        .accessibilityIdentifier("journey.end")
        .confirmationDialog(endGuidanceLabel, isPresented: $confirmingEnd) {
            Button(endGuidanceLabel, role: .destructive) { endJourney() }
        }
    }

    private var endGuidanceLabel: String { NavLoc.endGuidance.resolved(displayLanguage) }

    /// 고른 경로와 이번 여정의 무료 안내 탑승(journeyGuided)은 그대로 둔다 — 다시 출발해도 한 번 더 세지 않는다.
    private func endJourney() {
        previewIdx = nil
        maxCompletedIdx = -1
        revisitFromIdx = nil
        boardDragOffset = 0
        transferDragOffset = 0
        currentBlockIdx = 0
        journeyConfirmed = false
        endRideAfterPageChange()
    }

    /// 경로 화면 · 노선 화면 우측 상단의 카메라 버튼 (무료).
    private var cameraButton: some View {
        Button { openDirectionCamera() } label: {
            Image(systemName: "camera.viewfinder")
                .font(.title3).fontWeight(.semibold)
                .foregroundStyle(KoreaNaviTheme.accent)
                .frame(width: 44, height: 44)
                .background(KoreaNaviTheme.accent.opacity(0.12), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(NavLoc.scanDirectionButton.resolved(displayLanguage))
        .accessibilityInputLabels([Text(NavLoc.scanDirectionButton.resolved(displayLanguage))])
        .accessibilityIdentifier("camera.open")
    }

    private func openDirectionCamera() {
        guard journey != nil else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        showDirectionCamera = true
    }

    /// 화면 끝(오른쪽, 아랍어처럼 오른쪽에서 왼쪽으로 읽는 화면은 왼쪽)에서 안으로 밀면 카메라.
    /// 폭은 화면 여백(16)만큼이라 그 안쪽에 있는 노선 박스의 스와이프와 겹치지 않는다.
    private var cameraEdgeSwipe: some View {
        Color.clear
            .frame(width: 16)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 12)
                    .onEnded { v in
                        let inward = layoutDirection == .rightToLeft ? v.translation.width : -v.translation.width
                        guard inward > 40, inward > abs(v.translation.height) else { return }
                        openDirectionCamera()
                    }
            )
            .accessibilityHidden(true)
    }

    /// 구간마다 행선지 판정기 하나. 경로가 정해질 때 한 번 만든다.
    private func makeScanJudges(for j: TransferJourney) -> [TrainBoardJudge] {
        j.segments.map { seg in
            let markers = directionMarkers(for: seg)
            return TrainBoardJudge(forward: markers.forward, backward: markers.backward, nextStop: markers.nextStop,
                                   boarding: seg.stations.first ?? "", destination: seg.stations.last ?? "",
                                   services: trainServices(for: seg))
        }
    }

    /// 촬영 화면에 넘길 재료 — 미리 만든 판정기에 지금 언어의 이름("신분당선 신사행")을 붙인다.
    private func scanTargets(for j: TransferJourney) -> [DirectionScanTarget] {
        let judges = scanJudges.count == j.segments.count ? scanJudges : makeScanJudges(for: j)
        return j.segments.indices.map { i in
            let seg = j.segments[i]
            return DirectionScanTarget(
                id: i,
                title: lineDirectionLabel(seg: seg, terminus: terminiOverride[i] ?? seg.terminus),
                color: seg.line.color,
                judge: judges[i]
            )
        }
    }

    // MARK: 박스 안 스와이프 (노선 미리 보기)

    /// 노선 박스 안에서만 듣는 좌우 스와이프.
    /// 앞으로 밀면 뒤 구간을 미리 본다(탑승 상태는 그대로). 미리 보는 중에 뒤로 밀면 돌아온다.
    /// 지금 구간에서 뒤로 밀면 예전처럼 지나온 구간으로 돌아갈지 묻는다(타는 중에는 묻지 않는다).
    private func pageSwipeGesture(in j: TransferJourney) -> some Gesture {
        DragGesture(minimumDistance: 40)
            .onEnded { v in
                guard abs(v.translation.width) > abs(v.translation.height) else { return }
                // 읽는 방향 기준: 앞(다음 장)으로 넘기는 쪽이 +.
                let forward = layoutDirection == .rightToLeft ? v.translation.width : -v.translation.width
                if forward > 80 {
                    guard currentBlockIdx < j.segments.count else { return }
                    let next = (previewIdx ?? currentBlockIdx) + 1
                    guard next < j.segments.count else { return }
                    pageTransitionForward = true
                    previewIdx = next
                } else if forward < -80 {
                    if let p = previewIdx {
                        pageTransitionForward = false
                        previewIdx = p - 1 > currentBlockIdx ? p - 1 : nil
                        return
                    }
                    let prev = currentBlockIdx - 1
                    // 타는 중에는 지난 구간으로 돌아가지 않는다. 돌아가면 탑승 상태와 화면이 어긋나 빠져나올 수 없다.
                    guard boardedAt == nil, prev >= 0, prev <= maxCompletedIdx else { return }
                    revisitFromIdx = prev
                    showRevisitAlert = true
                }
            }
    }

    /// 미리 보기에서 지금 구간으로 돌아가는 버튼 (밀어서 타기 자리).
    private func backToCurrentRideButton(color: Color) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            pageTransitionForward = false
            previewIdx = nil
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "arrow.backward")
                    .font(.body).fontWeight(.bold)
                Text(NavLoc.backToCurrentRide.resolved(displayLanguage))
                    .font(.callout).fontWeight(.bold)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(color)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 50)
            .background(color.opacity(0.13), in: Capsule())
            .overlay(Capsule().strokeBorder(color.opacity(highContrast ? 0.9 : 0.35),
                                            lineWidth: highContrast ? 2.5 : 1.5))
        }
        .buttonStyle(.plain)
        .accessibilityInputLabels([Text(NavLoc.backToCurrentRide.resolved(displayLanguage))])
        .accessibilityIdentifier("preview.back")
    }

    private func pageDotsIndicator(count: Int, current: Int, journey: TransferJourney) -> some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { i in
                let segIdx = min(i, journey.segments.count - 1)
                let segColor = journey.segments[segIdx].line.color
                let isActive = i == current
                // Gradient when entering a new line segment (transfer boundary)
                let isTransfer = isActive && i > 0 && i < journey.segments.count &&
                    journey.segments[i - 1].line.number != journey.segments[i].line.number
                let prevColor = i > 0
                    ? journey.segments[min(i - 1, journey.segments.count - 1)].line.color
                    : segColor

                Capsule()
                    .fill(isTransfer
                        ? AnyShapeStyle(LinearGradient(
                            colors: [prevColor, segColor],
                            startPoint: .leading, endPoint: .trailing))
                        : AnyShapeStyle(isActive
                            ? segColor
                            : (i <= maxCompletedIdx
                                ? segColor.opacity(0.55)
                                : Color.gray.opacity(0.3)))
                    )
                    .frame(width: isActive ? 20 : 8, height: 8)
                    .overlay {
                        // 색 없이 구별: 아직 가지 않은 칸은 속이 빈 테두리, 지나온 칸은 채운 점.
                        if differentiateWithoutColor && !isActive && i > maxCompletedIdx {
                            Capsule()
                                .fill(KoreaNaviTheme.background)
                                .overlay(Capsule().strokeBorder(KoreaNaviTheme.labelSecondary, lineWidth: 1.5))
                        }
                    }
                    .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.8), value: current)
            }
        }
    }

    /// 손잡이를 읽는 방향으로 민 거리. 아랍어에서는 손잡이가 오른쪽에서 출발해 왼쪽으로 간다.
    private func forwardPull(_ v: DragGesture.Value) -> CGFloat {
        layoutDirection == .rightToLeft ? -v.translation.width : v.translation.width
    }

    @ViewBuilder
    private func boardSlider(seg: JourneySegment, j: TransferJourney) -> some View {
        let thumbW: CGFloat = 60
        GeometryReader { geo in
            let maxX = max(geo.size.width - thumbW - 8, 1)
            let progress = min(boardDragOffset / maxX, 1.0)
            ZStack(alignment: .leading) {
                Capsule().fill(seg.line.color.opacity(0.13 + 0.12 * progress))
                Text(boardingSwipeHintLabel)
                    .font(.callout).fontWeight(.bold)
                    .foregroundStyle(sliderInk(seg).opacity(max(0, 1.0 - progress * 2.5)))
                    .frame(maxWidth: .infinity, alignment: .center)
                Capsule()
                    .fill(seg.line.color)
                    .frame(width: thumbW, height: geo.size.height - 10)
                    .overlay(
                        Image(systemName: "chevron.right.2")
                            .font(.callout).fontWeight(.black)
                            .foregroundStyle(sliderThumbInk(seg))
                            .flipsForRightToLeftLayoutDirection(true)
                    )
                    .shadow(color: seg.line.color.opacity(newDesign ? 0 : 0.4), radius: 6, y: 2)
                    .offset(x: 4 + boardDragOffset)
                    .gesture(
                        DragGesture(minimumDistance: 4)
                            .onChanged { v in
                                let clamped = min(max(0, forwardPull(v)), maxX)
                                boardDragOffset = clamped
                                let newPhase = Int(clamped / maxX * 4)
                                if newPhase != boardHapticPhase {
                                    boardHapticPhase = newPhase
                                    if newPhase > 0 {
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    }
                                }
                            }
                            .onEnded { v in
                                boardHapticPhase = 0
                                if boardDragOffset >= maxX * 0.72 {
                                    UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
                                    boardCurrentTrain(seg: seg, in: j)
                                    withAnimation(.spring(response: 0.35)) { boardDragOffset = 0 }
                                } else {
                                    withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
                                        boardDragOffset = 0
                                    }
                                }
                            }
                    )
            }
        }
        .frame(height: 50)
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(seg.line.color.opacity(highContrast ? 0.9 : 0.35),
                                        lineWidth: highContrast ? 2.5 : 1.5))
        // 끌 수 없는 사람(VoiceOver · 음성 제어 · 스위치 제어)은 두 번 탭/"탭 …" 으로 같은 일을 한다.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(boardingSwipeHintLabel)
        .accessibilityAddTraits(.isButton)
        .accessibilityInputLabels([Text(boardingSwipeHintLabel)])
        .accessibilityIdentifier("slider.board")
        .accessibilityAction { UIImpactFeedbackGenerator(style: .heavy).impactOccurred(); boardCurrentTrain(seg: seg, in: j) }
    }

    @ViewBuilder
    private func transferSlider(seg: JourneySegment, j: TransferJourney) -> some View {
        let thumbW: CGFloat = 60
        GeometryReader { geo in
            let maxX = max(geo.size.width - thumbW - 8, 1)
            let progress = min(transferDragOffset / maxX, 1.0)
            ZStack(alignment: .leading) {
                Capsule().fill(seg.line.color.opacity(0.13 + 0.12 * progress))
                Text(transferSwipeHintLabel)
                    .font(.callout).fontWeight(.bold)
                    .foregroundStyle(sliderInk(seg).opacity(max(0, 1.0 - progress * 2.5)))
                    .frame(maxWidth: .infinity, alignment: .center)
                Capsule()
                    .fill(seg.line.color)
                    .frame(width: thumbW, height: geo.size.height - 10)
                    .overlay(
                        Image(systemName: "arrow.forward.circle.fill")
                            .font(.callout).fontWeight(.black)
                            .foregroundStyle(sliderThumbInk(seg))
                    )
                    .shadow(color: seg.line.color.opacity(newDesign ? 0 : 0.4), radius: 6, y: 2)
                    .offset(x: 4 + transferDragOffset)
                    .gesture(
                        DragGesture(minimumDistance: 4)
                            .onChanged { v in
                                let clamped = min(max(0, forwardPull(v)), maxX)
                                transferDragOffset = clamped
                                let newPhase = Int(clamped / maxX * 4)
                                if newPhase != transferHapticPhase {
                                    transferHapticPhase = newPhase
                                    if newPhase > 0 {
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    }
                                }
                            }
                            .onEnded { _ in
                                transferHapticPhase = 0
                                if transferDragOffset >= maxX * 0.72 {
                                    UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
                                    completeTransfer()
                                } else {
                                    withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
                                        transferDragOffset = 0
                                    }
                                }
                            }
                    )
            }
        }
        .frame(height: 50)
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(seg.line.color.opacity(highContrast ? 0.9 : 0.35),
                                        lineWidth: highContrast ? 2.5 : 1.5))
        // 끌 수 없는 사람(VoiceOver · 음성 제어 · 스위치 제어)은 두 번 탭/"탭 …" 으로 같은 일을 한다.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(transferSwipeHintLabel)
        .accessibilityAddTraits(.isButton)
        .accessibilityInputLabels([Text(transferSwipeHintLabel)])
        .accessibilityIdentifier("slider.transfer")
        .accessibilityAction { UIImpactFeedbackGenerator(style: .heavy).impactOccurred(); completeTransfer() }
    }

    @ViewBuilder
    private func alightSlider(seg: JourneySegment, finishedIdx: Int) -> some View {
        let thumbW: CGFloat = 60
        GeometryReader { geo in
            let maxX = max(geo.size.width - thumbW - 8, 1)
            let progress = min(alightDragOffset / maxX, 1.0)
            ZStack(alignment: .leading) {
                Capsule().fill(seg.line.color.opacity(0.13 + 0.12 * progress))
                Text(alightSliderLabel)
                    .font(.callout).fontWeight(.bold)
                    .foregroundStyle(sliderInk(seg).opacity(max(0, 1.0 - progress * 2.5)))
                    .frame(maxWidth: .infinity, alignment: .center)
                Capsule()
                    .fill(seg.line.color)
                    .frame(width: thumbW, height: geo.size.height - 10)
                    .overlay(
                        Image(systemName: "door.left.hand.open")
                            .font(.callout).fontWeight(.black)
                            .foregroundStyle(sliderThumbInk(seg))
                    )
                    .shadow(color: seg.line.color.opacity(newDesign ? 0 : 0.4), radius: 6, y: 2)
                    .offset(x: 4 + alightDragOffset)
                    .gesture(
                        DragGesture(minimumDistance: 4)
                            .onChanged { v in
                                let clamped = min(max(0, forwardPull(v)), maxX)
                                alightDragOffset = clamped
                                let newPhase = Int(clamped / maxX * 4)
                                if newPhase != alightHapticPhase {
                                    alightHapticPhase = newPhase
                                    if newPhase > 0 {
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    }
                                }
                            }
                            .onEnded { _ in
                                alightHapticPhase = 0
                                if alightDragOffset >= maxX * 0.72 {
                                    UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
                                    completeAlight(finishedIdx: finishedIdx)
                                } else {
                                    withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
                                        alightDragOffset = 0
                                    }
                                }
                            }
                    )
            }
        }
        .frame(height: 50)
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(seg.line.color.opacity(highContrast ? 0.9 : 0.35),
                                        lineWidth: highContrast ? 2.5 : 1.5))
        // 끌 수 없는 사람(VoiceOver · 음성 제어 · 스위치 제어)은 두 번 탭/"탭 …" 으로 같은 일을 한다.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(alightSliderLabel)
        .accessibilityAddTraits(.isButton)
        .accessibilityInputLabels([Text(alightSliderLabel)])
        .accessibilityIdentifier("slider.alight")
        .accessibilityAction { UIImpactFeedbackGenerator(style: .heavy).impactOccurred(); completeAlight(finishedIdx: finishedIdx) }
    }

    /// 환승역에 내렸다 — 다음 열차 칸으로 넘긴다.
    private func completeTransfer() {
        let nextIdx = currentBlockIdx + 1
        previewIdx = nil
        maxCompletedIdx = max(maxCompletedIdx, currentBlockIdx)
        transferDragOffset = 0
        boardDragOffset = 0
        pageTransitionForward = true
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.42, dampingFraction: 0.88)) {
            currentBlockIdx = nextIdx
        }
        endRideAfterPageChange()
    }

    /// 마지막 열차에서 내렸다 — 도착 화면으로.
    private func completeAlight(finishedIdx: Int) {
        previewIdx = nil
        maxCompletedIdx = max(maxCompletedIdx, currentBlockIdx)
        alightDragOffset = 0
        pageTransitionForward = true
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.42, dampingFraction: 0.88)) {
            currentBlockIdx = finishedIdx
        }
        endRideAfterPageChange()
    }

    private func endRideAfterPageChange() {
        Task {
            try? await Task.sleep(for: .seconds(0.5))
            boardedAt = nil
            boardedSegmentIdx = -1
            if #available(iOS 16.1, *) {
                await KoreaNaviLiveActivityManager.shared.end()
            }
        }
    }

    /// 목적지에 닿은 순간 — 이 앱이 해낸 일. 여정마다 한 번 센다(리뷰 요청의 근거).
    /// 결제 화면이 뜰 여정이면 만족도 확인은 다음 기회로 미룬다.
    private func recordArrival(willShowPaywall: Bool) async {
        guard !arrivalRecorded else { return }
        arrivalRecorded = true
        LeeoEngagement.shared.registerSignificantEvent()
        KoreaNaviLog.route.info("여정 도착 (구간 \(journey?.segments.count ?? 0, privacy: .public)개)")
        guard !willShowPaywall, LeeoReviewRequest.shouldRequest(policy: .default, engagement: .shared) else { return }
        try? await Task.sleep(for: .seconds(1.5))
        guard !Task.isCancelled else { return }
        LeeoReviewRequest.markRequested(engagement: .shared)
        showReviewGate = true
    }

    /// Siri 의 하차 알림 요청이 있으면 지금 경로의 첫 열차에 탄다 — 화면의 [탔어요] 와 같다.
    private func boardIfRequested() {
        guard boardAfterLocate, let j = journey, let seg = j.segments.first else { return }
        boardAfterLocate = false
        boardCurrentTrain(seg: seg, in: j)
    }

    private func boardCurrentTrain(seg: JourneySegment, in j: TransferJourney) {
        guard boardedAt == nil else { return }
        previewIdx = nil
        boardedAt = Date()
        boardedSegmentIdx = currentBlockIdx
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        Task { await NextStopVerifyTip.didBoardOnce.donate() }
        // 여정의 첫 열차에서만 센다 — 환승한 열차는 같은 여정이다.
        if journeyGuided == nil { journeyGuided = pro.beginGuidedRide() }
        guard guidedRide else { return }
        guard #available(iOS 16.1, *) else { return }
        let dest = j.segments.last?.stations.last ?? ""
        let currentKo = seg.stations.first ?? ""
        let nextKo = seg.stations.count > 1 ? seg.stations[1] : currentKo
        let stopsLeft = max(seg.stations.count - 1, 0)
        // The widget can't read the in-app language setting, so hand it
        // strings that are already in the chosen language.
        let lang = displayLanguage
        let name = { (ko: String) in MetroLineData.displayName(for: ko, language: lang) }
        Task {
            await KoreaNaviLiveActivityManager.shared.start(
                destination: name(dest), current: name(currentKo), next: name(nextKo),
                stopsRemaining: stopsLeft, stopsUnit: NavLoc.stopsUnit.resolved(lang),
                stopsUnits: (0...stopsLeft).map { NavLoc.stopsUnitWord($0, lang) },
                lineColor: seg.line.color, lineName: seg.line.localizedName(lang)
            )
        }
    }

    // MARK: One ride block

    /// Self-contained block for ONE subway ride: direction + next station +
    /// where to get off (with transfer hint or destination indicator).
    @ViewBuilder
    private func rideBlock(seg: JourneySegment, segIdx: Int, isLast: Bool, j: TransferJourney) -> some View {
        if newDesign {
            signRideBlock(seg: seg, segIdx: segIdx, j: j)
        } else {
            legacyRideBlock(seg: seg, segIdx: segIdx, isLast: isLast, j: j)
        }
    }

    /// 지금 화면(새 디자인을 켜지 않았을 때)의 노선 박스.
    private func legacyRideBlock(seg: JourneySegment, segIdx: Int, isLast: Bool, j: TransferJourney) -> some View {
        let nextKo: String? = seg.stations.count > 1 ? seg.stations[1] : nil
        let nextDisplay = nextKo.map { MetroLineData.displayName(for: $0, language: displayLanguage) } ?? ""
        let displayedTerminus = terminiOverride[segIdx] ?? seg.terminus
        let segDestKo = seg.stations.last ?? displayedTerminus

        let isBoarded = boardedSegmentIdx == segIdx

        return VStack(spacing: 14) {
          ZStack(alignment: .top) {
            if isBoarded, let bt = boardedAt {
                VStack(spacing: 18) {
                    // 제목: "신분당선 신사행" — 타고 있는 열차. 상태 꼬리표("탑승 중")는 뗐다.
                    Text(lineDirectionLabel(seg: seg, terminus: displayedTerminus))
                        .font(.title3).fontWeight(.black)
                        .foregroundStyle(seg.line.color)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                        .accessibilityAddTraits(.isHeader)

                    inTransitSection(seg: seg, boardedAt: bt)
                }
                .frame(maxWidth: .infinity, alignment: .top)
                .transition(.asymmetric(
                    insertion: .move(edge: .trailing).combined(with: .opacity),
                    removal: .move(edge: .leading).combined(with: .opacity)
                ))
            } else {
                VStack(spacing: 18) {
                    // "X호선 ○○행" — the line + bound-for sign to match against
                    // the platform's destination indicator before boarding.
                    rideStatusHeader(icon: "clock.fill", status: preBoardingStatusLabel,
                                     direction: lineDirectionLabel(seg: seg, terminus: displayedTerminus),
                                     color: seg.line.color)

                    if let nk = nextKo {
                        verifyNextStopCard(currentKo: seg.stations.first ?? "", nextKo: nk,
                                           nextDisplay: nextDisplay, lineColor: seg.line.color)
                        directionCameraPane(seg: seg)
                        Divider()
                    }

                    // Line badge + direction ("4  ○○ 방면").
                    HStack(spacing: 12) {
                        Text(seg.line.badgeText)
                            .font(.title).fontWeight(.black)
                            .lineLimit(1)
                            .minimumScaleFactor(0.35)
                            .foregroundStyle(.white)
                            .frame(width: 48, height: 48)
                            .padding(.horizontal, 2)
                            .background(seg.line.color)
                            .clipShape(Circle())
                            .accessibilityLabel(seg.line.localizedName(displayLanguage))
                        directionLabelBlock(seg: seg, displayedTerminus: displayedTerminus, segDestKo: segDestKo)
                        Spacer(minLength: 0)
                    }

                    // 캐리어 모드: 내릴 역 엘리베이터와 가까운 문에서 타라고 안내.
                    LuggageHintCard(seg: seg, lang: displayLanguage, unlocked: exitGuideUnlocked)
                }
                .frame(maxWidth: .infinity, alignment: .top)
                .transition(.asymmetric(
                    insertion: .move(edge: .leading).combined(with: .opacity),
                    removal: .move(edge: .trailing).combined(with: .opacity)
                ))
            }
          }
          .clipped()

          // 페이지 표시도 박스 안에 — 좌우 스와이프가 이 박스의 일이라는 표시.
          pageDotsIndicator(count: j.segments.count + 1, current: segIdx, journey: j)
              .frame(maxWidth: .infinity)
        }
        .padding(16)
        .background(seg.line.color.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(seg.line.color.opacity(0.25), lineWidth: 1.2))
        .animation(.spring(response: 0.38, dampingFraction: 0.88), value: isBoarded)
        // 노선 간 좌우 스와이프는 이 박스 안에서만 듣는다. 박스 밖은 반응하지 않는다.
        .contentShape(RoundedRectangle(cornerRadius: 18))
        .simultaneousGesture(pageSwipeGesture(in: j))
    }

    /// Status pill above a ride block: "⏱ 탑승 전 · 4호선 사당행". Short labels
    /// share one row; when the line name + direction is too long (Latin-script
    /// languages, named lines like AREX) the direction drops to its own full-width
    /// row instead of being truncated, and the status never wraps mid-phrase.
    private func rideStatusHeader(icon: String, status: String, direction: String, color: Color) -> some View {
        let statusRow = HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.callout).fontWeight(.semibold)
            Text(status)
                .font(.callout).fontWeight(.bold)
                .lineLimit(1)
        }
        let directionText = Text(direction)
            .font(.callout).fontWeight(.bold)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                statusRow.fixedSize()
                Spacer(minLength: 8)
                directionText.lineLimit(1).fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                statusRow
                directionText
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(color.opacity(0.15))
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .frame(maxWidth: .infinity)
    }

    /// Two-line station label (display name + Korean Hangul). Single-line +
    /// minimum-scale to preserve layout proportions on long station names.
    @ViewBuilder
    private func stationCol(primary: String, secondary: String, tint: Color?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(primary)
                .font(.title2).fontWeight(.bold)
                .foregroundStyle(tint ?? KoreaNaviTheme.labelPrimary)
                .multilineTextAlignment(.leading)
            Text(secondary)
                .font(.body)
                .foregroundStyle(KoreaNaviTheme.labelSecondary)
                .multilineTextAlignment(.leading)
        }
    }

    // MARK: Pre-boarding verification (wrong-direction defense)

    /// 탑승 전 페이지의 카메라 진입 — 촬영 화면(독립된 전체 화면)을 연다.
    private func directionCameraPane(seg: JourneySegment) -> some View {
        Button { openDirectionCamera() } label: {
            HStack(spacing: 8) {
                Image(systemName: "camera.viewfinder").font(.body).fontWeight(.bold)
                Text(NavLoc.scanDirectionButton.resolved(displayLanguage))
                    .font(.callout).fontWeight(.bold)
                    .multilineTextAlignment(.leading)
                Spacer()
                Image(systemName: "chevron.forward").font(.body).fontWeight(.bold)
            }
            .accessibilityInputLabels([Text(NavLoc.scanDirectionButton.resolved(displayLanguage))])
            .foregroundStyle(seg.line.color)
            .padding(.horizontal, 14).padding(.vertical, 11)
            .frame(maxWidth: .infinity)
            .background(seg.line.color.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }

    /// Show the rider's own reading under a Hangul station name — never for
    /// Korean, and never when there's no distinct reading to add.
    private func showsReading(ko: String, display: String) -> Bool {
        displayLanguage.stationNames != .korean && !display.isEmpty && display != ko
    }

    /// "다음역  ❯❯❯  한남" — the next station, with the chevrons flowing toward
    /// the name so the eye is pulled to what to match against the LED display.
    private func verifyNextStopCard(currentKo: String, nextKo: String, nextDisplay: String, lineColor: Color) -> some View {
        let label = Text(NavLoc.nextStationShort.resolved(displayLanguage))
            .font(.subheadline).fontWeight(.bold)
            .foregroundStyle(lineColor.opacity(0.8))
        // Hangul stays the hero (it's what the LED board shows); the rider's
        // own reading sits underneath as a small single line so it never
        // pushes the card taller than two lines or wraps.
        let name = VStack(alignment: .leading, spacing: 0) {
            Text(nextKo)
                .font(.system(size: 32, weight: .black))
                .foregroundStyle(lineColor)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            if showsReading(ko: nextKo, display: nextDisplay) {
                Text(nextDisplay)
                    .font(.subheadline).fontWeight(.semibold)
                    .foregroundStyle(KoreaNaviTheme.labelSecondary)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
            }
        }
        // 이름표와 역 이름이 한 줄에 다 들어가지 않으면 위아래로 쌓는다 — 이름표가 세로로 찌그러지지 않게.
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                label.fixedSize()
                FlowingChevrons(lineColor: lineColor)
                name.fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 12) {
                    label
                    FlowingChevrons(lineColor: lineColor)
                }
                name
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(lineColor.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(lineColor.opacity(0.45), lineWidth: 2))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(a11yNextStop(currentKo: currentKo, nextKo: nextKo))
        .popoverTip(NextStopVerifyTip(lang: displayLanguage), arrowEdge: .top)
    }

    // MARK: In-transit section (post-boarding)

    /// A short run of right-chevrons (❯❯❯) whose brightness sweeps left→right on
    /// a loop, giving a sense of motion toward the next station without drawing
    /// a moving train.
    private struct FlowingChevrons: View {
        let lineColor: Color
        var count: Int = 3
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        var body: some View {
            // 움직임 줄이기: 밝기가 흐르지 않고 가만히 선 화살표.
            TimelineView(.animation(minimumInterval: 0.05, paused: reduceMotion)) { ctx in
                let phase = ctx.date.timeIntervalSinceReferenceDate * 1.4
                HStack(spacing: 1) {
                    ForEach(0..<count, id: \.self) { i in
                        let angle = phase * .pi * 2 - Double(i) * (.pi * 2 / Double(count))
                        Image(systemName: "chevron.forward")
                            .font(.title3).fontWeight(.black)
                            .foregroundStyle(lineColor.opacity(reduceMotion
                                ? 0.85
                                : 0.2 + 0.75 * max(0, sin(angle))))
                    }
                }
            }
            .fixedSize()
        }
    }

    /// Estimates current train position from `boardedAt` and shows: current
    /// station, stops to alight, and minutes remaining. Refreshes every 5s
    /// via TimelineView so the labels stay live.
    @ViewBuilder
    private func inTransitSection(seg: JourneySegment, boardedAt: Date) -> some View {
        TimelineView(.periodic(from: boardedAt, by: 5)) { context in
            let now = context.date
            let totalStops = max(seg.stopCount, 1)
            let secsPerStop = secondsPerStop(for: seg)
            let elapsed = max(Int(now.timeIntervalSince(boardedAt)), 0)
            // Trust the fused tracker index (realtime > GPS > accelerometer > time,
            // monotonic, gated against overshoot). It already incorporates the
            // time-based floor fed in via the loop below, so no extra max() here —
            // that would re-introduce schedule overshoot on a delayed train.
            let stopsTraveled = min(positionTracker.stationIndex, totalStops)
            let stopsRemaining = max(totalStops - stopsTraveled, 0)
            let currentStationIdx = min(stopsTraveled, seg.stations.count - 1)
            let currentKo = seg.stations[currentStationIdx]
            let alightKo = seg.stations.last ?? ""
            let alightDisplay = MetroLineData.displayName(for: alightKo, language: displayLanguage)
            let secsRemaining = max((totalStops - stopsTraveled) * secsPerStop - (elapsed % secsPerStop), 0)
            let minsRemaining = (secsRemaining + 30) / 60

            Group {
            if newDesign {
                signInTransit(seg: seg, currentIdx: currentStationIdx, stopsRemaining: stopsRemaining,
                              minsRemaining: minsRemaining)
            } else {
            // 지금 화면(새 디자인을 켜지 않았을 때). 들여쓰기는 옛 그대로 둔다.
            VStack(alignment: .leading, spacing: 10) {
                if !guidedRide { basicRideBanner }

                // Station-sign card — tap to correct position estimate.
                let nextStIdx = currentStationIdx + 1
                let nextStKo = nextStIdx < seg.stations.count ? seg.stations[nextStIdx] : nil
                let nextStDisplay = nextStKo.map { MetroLineData.displayName(for: $0, language: displayLanguage) } ?? ""
                let showNextTrans = nextStKo.map { showsReading(ko: $0, display: nextStDisplay) } ?? false
                // When the position is uncertain, wrap the card in orange — the
                // same orange as the "위치가 정확하지 않나요?" prompt below. Once the
                // position firms up the border doesn't blink out: it drains
                // (`uncertainBorderTrim` 1→0) like a countdown so the rider can
                // see it's about to clear.
                inTransitStationCard(
                    seg: seg,
                    currentKo: currentKo,
                    nextStKo: nextStKo,
                    nextStDisplay: nextStDisplay,
                    showNextTrans: showNextTrans
                )
                .padding(uncertainVisible ? 6 : 0)
                .overlay {
                    if uncertainVisible {
                        RoundedRectangle(cornerRadius: 18)
                            .trim(from: 0, to: uncertainBorderTrim)
                            .stroke(KoreaNaviTheme.warn, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .padding(1.25)
                    }
                }
                .background(
                    uncertainVisible
                        ? KoreaNaviTheme.warn.opacity(0.10 * Double(uncertainBorderTrim))
                        : Color.clear,
                    in: RoundedRectangle(cornerRadius: 18)
                )
                .animation(.easeInOut(duration: 0.2), value: uncertainVisible)

                // "Confirmed by announcement" badge — pink, the strongest signal.
                if positionTracker.source == .announcement {
                    HStack(spacing: 6) {
                        Image(systemName: "waveform.and.mic")
                            .font(.footnote).fontWeight(.bold)
                        Text(NavLoc.heardFromAnnouncement.resolved(displayLanguage))
                            .font(.footnote).fontWeight(.bold)
                    }
                    .foregroundStyle(KoreaNaviTheme.accentText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                // Door side from the PA announcement ("내리실 문은 …").
                if let side = announcer.doorSide {
                    let isRight = side == .right
                    HStack(spacing: 8) {
                        Image(systemName: isRight ? "arrow.right.to.line" : "arrow.left.to.line")
                            .font(.callout).fontWeight(.black)
                        Text((isRight ? NavLoc.doorOpensRight : NavLoc.doorOpensLeft).resolved(displayLanguage))
                            .font(.callout).fontWeight(.bold)
                        Spacer()
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(seg.line.color)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .transition(.opacity.combined(with: .scale))
                }

                // Realtime "approaching next" badge — purple, authoritative.
                if positionTracker.arrivingAtNext {
                    HStack(spacing: 6) {
                        Image(systemName: "dot.radiowaves.up.forward")
                            .font(.footnote).fontWeight(.bold)
                        Text(NavLoc.approachingNext.resolved(displayLanguage))
                            .font(.footnote).fontWeight(.bold)
                    }
                    .foregroundStyle(KoreaNaviTheme.jaju)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                // Low-confidence safety prompt — nudge the rider to confirm position.
                // Stays up while the orange border drains, fading in step with it.
                if uncertainVisible {
                    Button { showPositionCorrection = true } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.caption).fontWeight(.bold)
                            Text(NavLoc.positionUncertain.resolved(displayLanguage))
                                .font(.caption).fontWeight(.semibold)
                        }
                        .foregroundStyle(KoreaNaviTheme.warn)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .opacity(Double(uncertainBorderTrim))
                    .transition(.opacity)
                }

                // Stops remaining + ETA — compact single row
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(NavLoc.stopsToAlight.resolved(displayLanguage))
                            .font(.callout)
                            .foregroundStyle(KoreaNaviTheme.labelSecondary)
                        Text(NavLoc.stopsRemaining(stopsRemaining, displayLanguage))
                            .font(.title2).fontWeight(.black)
                            .foregroundStyle(KoreaNaviTheme.labelPrimary)
                            .contentTransition(.numericText(countsDown: true))
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(NavLoc.etaLabel.resolved(displayLanguage))
                            .font(.callout)
                            .foregroundStyle(KoreaNaviTheme.labelSecondary)
                        Text(minsRemaining == 0
                             ? NavLoc.arrivingSoon.resolved(displayLanguage)
                             : NavLoc.aboutMinutes(minsRemaining, displayLanguage))
                            .font(.title3).fontWeight(.bold)
                            .foregroundStyle(seg.line.color)
                            .contentTransition(.numericText(countsDown: true))
                            .animation(reduceMotion ? nil : .default, value: minsRemaining)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(a11yStopsToAlight(alightKo: alightKo, stops: stopsRemaining, mins: minsRemaining))

                inTransitProgressVisual(seg: seg, currentKo: currentKo, alightKo: alightKo)

                // Alight target card — escalates as we approach. `positionConfirmed`
                // gates the strongest cues: an over-counted estimate must NOT issue a
                // definitive "get off now" that could drop the rider a stop early.
                let positionConfirmed = positionTracker.isCurrentStationConfirmed
                alightTargetCard(
                    alightKo: alightKo,
                    alightDisplay: alightDisplay,
                    stopsRemaining: stopsRemaining,
                    lineColor: seg.line.color,
                    positionConfirmed: positionConfirmed
                )
                .modifier(ShakeEffect(animatableData: CGFloat(alightShakeCount)))
            }
            }
            }
            .animation(.spring(response: 0.5, dampingFraction: 0.8), value: currentKo)
            .onChange(of: stopsRemaining) { old, new in
                // 내릴 역이 코앞이면 미리 보기를 걷고 지금 구간(하차 카드)을 보여 준다.
                if new <= 1, previewIdx != nil {
                    pageTransitionForward = false
                    previewIdx = nil
                }
                // 하차 진동은 Pro 안내다. 기본 모드는 화면 안 표시(위 카드)만 바뀐다.
                if guidedRide && old != 1 && new == 1 {
                    // Only fire the urgent warning haptic + shake when the position is
                    // confirmed by an authoritative source. Unconfirmed estimates get a
                    // gentle nudge so a premature flip can't startle the rider off early.
                    if positionTracker.isCurrentStationConfirmed {
                        UINotificationFeedbackGenerator().notificationOccurred(.warning)
                        if !reduceMotion {
                            withAnimation(.linear(duration: 0.5)) { alightShakeCount += 1 }
                        }
                    } else {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }
                }
            }
        }
        .onChange(of: positionTracker.confidence == .low) { _, low in
            if low {
                // Went uncertain again — cancel any in-flight drain and restore
                // the full border.
                uncertainDrainGen += 1
                withAnimation(.easeInOut(duration: 0.2)) {
                    uncertainVisible = true
                    uncertainBorderTrim = 1
                }
            } else if uncertainVisible {
                // Position firmed up — drain the border like a countdown, then
                // clear the whole treatment once it has emptied.
                uncertainDrainGen += 1
                let gen = uncertainDrainGen
                withAnimation(.linear(duration: uncertainDrainSeconds)) {
                    uncertainBorderTrim = 0
                }
                Task {
                    try? await Task.sleep(for: .seconds(uncertainDrainSeconds))
                    guard uncertainDrainGen == gen else { return }
                    withAnimation(.easeInOut(duration: 0.2)) { uncertainVisible = false }
                    uncertainBorderTrim = 1
                }
            }
        }
        .task(id: boardedAt) {
            // Seed the uncertain-border state for this segment before the
            // sensors start publishing confidence changes.
            uncertainVisible = positionTracker.confidence == .low
            uncertainBorderTrim = 1
            // Start GPS + accelerometer tracking for this segment
            positionTracker.start(seg: seg)

            // 기본 모드는 잠금 화면 안내가 없으니 "화면을 켜 두세요" 라는 안내와 짝을 맞춰
            // 화면이 저절로 꺼지지 않게 한다. 이 탑승이 끝나면(task 취소) 되돌린다.
            let keepAwake = !guidedRide
            if keepAwake { UIApplication.shared.isIdleTimerDisabled = true }
            defer { if keepAwake { UIApplication.shared.isIdleTimerDisabled = false } }

            // Listen to PA announcements for ground-truth station confirmation.
            if guidedRide, !ScreenshotScene.isActive, await announcer.requestAuthorization() {
                announcer.start(candidates: seg.stations) { station, isCurrent in
                    positionTracker.confirmAnnouncedStation(station, isCurrent: isCurrent)
                }
            }

            guard #available(iOS 16.1, *) else { return }
            var lastLiveIdx = -1
            var lastWatchIdx = -1
            while !Task.isCancelled {
                // Feed the schedule-based floor every few seconds. Sensor/realtime
                // arrivals publish on their own (event-driven), so the index stays
                // in sync without waiting on this tick.
                let elapsed = max(Int(Date().timeIntervalSince(boardedAt)), 0)
                let timeIdx = min(elapsed / secondsPerStop(for: seg), seg.stopCount)
                positionTracker.integrate(timeBasedIdx: timeIdx)

                // Push the Live Activity only when the station actually changes.
                let idx = positionTracker.stationIndex
                // 손목에도 — 아이폰이 잠들어 더 못 보내도 워치가 이 역부터 혼자 센다.
                if idx != lastWatchIdx {
                    lastWatchIdx = idx
                    KoreaNaviWatchLink.shared.publish(watchRide(seg: seg, index: idx))
                }
                if guidedRide, idx != lastLiveIdx {
                    lastLiveIdx = idx
                    let currentKo = seg.stations[min(idx, seg.stations.count - 1)]
                    let nextKo = idx + 1 < seg.stations.count ? seg.stations[idx + 1] : seg.stations.last ?? ""
                    let stopsLeft = max(seg.stations.count - 1 - idx, 0)
                    await KoreaNaviLiveActivityManager.shared.update(
                        current: MetroLineData.displayName(for: currentKo, language: displayLanguage),
                        next: MetroLineData.displayName(for: nextKo, language: displayLanguage),
                        stopsRemaining: stopsLeft
                    )
                }
                try? await Task.sleep(for: .seconds(5))
            }
            // Task cancelled (segment changed / left the screen) — release the mic.
            announcer.stop()
        }
        .task(id: boardedAt) {
            // Drive inTransitTramY: jump to current interval progress, then animate smoothly
            let sps = Double(secondsPerStop(for: seg))
            let elapsedSecs = max(Date().timeIntervalSince(boardedAt), 0)
            let posInInterval = (elapsedSecs.truncatingRemainder(dividingBy: sps)) / sps
            let remainingInInterval = sps * (1.0 - posInInterval)

            inTransitTramY = CGFloat(posInInterval)
            withAnimation(.linear(duration: remainingInInterval)) {
                inTransitTramY = 1.0
            }
            try? await Task.sleep(for: .seconds(remainingInInterval))

            while !Task.isCancelled {
                inTransitTramY = 0.0
                withAnimation(.linear(duration: sps)) { inTransitTramY = 1.0 }
                try? await Task.sleep(for: .seconds(sps))
            }
        }
    }

    /// Station-sign card shown while in-transit: tram + circles + next-station name.
    @ViewBuilder
    private func inTransitStationCard(
        seg: JourneySegment,
        currentKo: String,
        nextStKo: String?,
        nextStDisplay: String,
        showNextTrans: Bool
    ) -> some View {
        let trackW: CGFloat = 22
        let tramW: CGFloat = 28
        let connectorH: CGFloat = 28
        let totalH: CGFloat = trackW * 2 + connectorH

        Button { showPositionCorrection = true } label: {
            HStack(alignment: .top, spacing: 8) {
                    ZStack(alignment: .top) {
                        Color.clear.frame(width: tramW, height: totalH)
                        Image(systemName: "tram.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(seg.line.color)
                            .frame(width: tramW)
                            .offset(y: inTransitTramY * (connectorH + trackW))
                    }
                    VStack(alignment: .center, spacing: 0) {
                        Circle().fill(seg.line.color).frame(width: trackW, height: trackW)
                        inTransitWaveConnector(lineColor: seg.line.color, width: trackW, height: connectorH)
                        Circle().strokeBorder(seg.line.color, lineWidth: 2.5)
                            .frame(width: 13, height: 13).frame(width: trackW, height: trackW)
                    }
                    .frame(width: trackW)
                    VStack(alignment: .leading, spacing: 0) {
                        // 채운 점 옆 = 지금 역 (작게), 빈 점 옆 = 다음 역 (크게). 꼬리표로 어느 쪽인지 바로 읽힌다.
                        let tag = stationRowTag(NavLoc.currentStationTitle.resolved(displayLanguage),
                                                color: seg.line.color, filled: false)
                        let name = Text(MetroLineData.displayName(for: currentKo, language: displayLanguage))
                            .font(.headline)
                            .foregroundStyle(KoreaNaviTheme.labelSecondary)
                            .lineLimit(1)
                        // 긴 역 이름은 잘리는 대신 꼬리표 아래로 내려간다(바로 아래는 빈 연결선 자리다).
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 8) { tag; name.fixedSize() }
                            VStack(alignment: .leading, spacing: 1) { tag; name.minimumScaleFactor(0.6) }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(height: trackW, alignment: .top)
                        .id(currentKo)
                        .transition(.asymmetric(insertion: .push(from: .bottom), removal: .push(from: .top)))
                        Color.clear.frame(height: connectorH)
                        if let nk = nextStKo {
                            // Hangul row stays level with the hollow "next" circle;
                            // the rider's reading hangs just below it.
                            HStack(alignment: .top, spacing: 8) {
                                stationRowTag(NavLoc.nextStationShort.resolved(displayLanguage),
                                              color: seg.line.color, filled: true)
                                    .frame(height: trackW, alignment: .center)
                                VStack(alignment: .leading, spacing: 0) {
                                    // Full-height Hangul centred on the circle's row: it may
                                    // overhang the 22pt row (instead of being squeezed to fit
                                    // it), so it stays the biggest thing in the card.
                                    Text(nk)
                                        .font(.system(size: 26, weight: .black))
                                        .foregroundStyle(seg.line.color)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.5)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .frame(height: trackW, alignment: .center)
                                    if showNextTrans {
                                        Text(nextStDisplay)
                                            .font(.subheadline).fontWeight(.semibold)
                                            .foregroundStyle(KoreaNaviTheme.labelSecondary)
                                            .lineLimit(2)
                                            .fixedSize(horizontal: false, vertical: true)
                                            .padding(.top, 8)
                                    }
                                }
                            }
                            .padding(.bottom, 6)
                            .id(nk)
                            .transition(.asymmetric(insertion: .push(from: .bottom), removal: .push(from: .top)))
                        }
                    }
                    .clipped()
                    // The Color.clear rows are width-flexible; without priority the
                    // column splits space with the Spacer and long names wrap/clip.
                    .layoutPriority(1)
                    Spacer(minLength: 8)
                    // Location-pin button — tap to correct the current-position
                    // estimate (opens PositionCorrectionSheet).
                    Image(systemName: "mappin.and.ellipse")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(seg.line.color, in: Circle())
                        .frame(height: totalH, alignment: .center)
                }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(seg.line.color.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(seg.line.color.opacity(0.45), lineWidth: 2))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(a11yNearCurrent(currentKo: currentKo, nextKo: nextStKo))
        .accessibilityHint(NavLoc.correctPosition.resolved(displayLanguage))
        .accessibilityAddTraits(.isButton)
    }

    /// 탑승 중 카드의 "현재 역" / "다음역" 꼬리표. 다음역은 노선 색으로 채워 눈이 먼저 가게 한다.
    private func stationRowTag(_ text: String, color: Color, filled: Bool) -> some View {
        Text(text)
            .font(.caption2).fontWeight(.bold)
            .foregroundStyle(filled ? .white : color)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(Capsule().fill(filled ? color : color.opacity(0.12)))
            .accessibilityHidden(true)
    }

    /// Downward-flowing wave chevron connector used between station circles.
    @ViewBuilder
    private func inTransitWaveConnector(lineColor: Color, width: CGFloat, height: CGFloat) -> some View {
        TimelineView(.animation(minimumInterval: 0.05, paused: reduceMotion)) { ctx in
            let phase = ctx.date.timeIntervalSinceReferenceDate * 1.2
            VStack(spacing: 3) {
                ForEach(0..<4, id: \.self) { i in
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(lineColor.opacity(reduceMotion ? 0.7 :
                            0.15 + 0.8 * max(0.0, sin(
                                phase * .pi * 2 - Double(i) * .pi * 2.0 / 4.0
                            ))
                        ))
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .frame(width: width, height: height)
    }

    /// Visual representation of how urgent it is to get off. Color/size/copy
    /// escalate from calm → prepare → imminent → now as `stopsRemaining` drops.
    @ViewBuilder
    private func alightTargetCard(alightKo: String, alightDisplay: String, stopsRemaining: Int, lineColor: Color, positionConfirmed: Bool) -> some View {
        let level = AlightWarningLevel.from(stopsRemaining: stopsRemaining)
        // In the critical last-stop states, always anchor the rider to the station
        // NAME and surface whether the position is confirmed, so an over-counted
        // estimate can't make them step off a station early.
        let showVerify = (level == .imminent || level == .now)

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: level.icon)
                    .font(.title3).fontWeight(.bold)
                    .foregroundStyle(level.accent)
                Text(level.headline(lang: displayLanguage))
                    .font(.body).fontWeight(.bold)
                    .foregroundStyle(level.accent)
            }

            Text(alightKo)
                .font(.system(size: level.koSize, weight: .black))
                .foregroundStyle(KoreaNaviTheme.labelPrimary)
            if displayLanguage != .korean && alightDisplay != alightKo {
                Text(alightDisplay)
                    .font(.title3).fontWeight(.semibold)
                    .foregroundStyle(KoreaNaviTheme.labelSecondary)
            }

            if showVerify {
                if positionConfirmed {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.subheadline).fontWeight(.bold)
                        Text(NavLoc.alightPositionConfirmed.resolved(displayLanguage))
                            .font(.subheadline).fontWeight(.semibold)
                    }
                    .foregroundStyle(KoreaNaviTheme.go)
                } else {
                    // Unconfirmed estimate near the destination — do NOT command;
                    // tell the rider to match the station name / announcement.
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.subheadline).fontWeight(.bold)
                            Text(NavLoc.verifyStationNameAlight.resolved(displayLanguage))
                                .font(.subheadline).fontWeight(.bold)
                        }
                        .foregroundStyle(KoreaNaviTheme.warn)
                        Text(NavLoc.alightPositionUnconfirmed.resolved(displayLanguage))
                            .font(.caption2).fontWeight(.medium)
                            .foregroundStyle(KoreaNaviTheme.labelSecondary)
                    }
                }
            }
        }
        .padding(level.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(level.bgColor)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(level.accent.opacity(level.borderOpacity), lineWidth: level.borderWidth)
        )
        .animation(.spring(response: 0.4, dampingFraction: 0.7), value: stopsRemaining)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(a11yStopsToAlight(alightKo: alightKo, stops: stopsRemaining, mins: nil)
                            + ". " + level.headline(lang: displayLanguage))
    }

    /// Apple Watch 로 보낼 '지금 열차' 한 장. 글은 라이브 액티비티처럼 앱 안 언어로 바꿔 보낸다.
    private func watchRide(seg: JourneySegment, index: Int) -> RideSnapshot {
        let lang = displayLanguage
        let segCount = journey?.segments.count ?? 1
        return RideSnapshot(
            id: seg.id.uuidString,
            line: seg.line.localizedName(lang),
            lineColorHex: seg.line.color.hexString,
            stations: seg.stations.map { MetroLineData.displayName(for: $0, language: lang) },
            index: min(index, max(seg.stations.count - 1, 0)),
            at: Date(),
            secondsPerStop: secondsPerStop(for: seg),
            transfers: boardedSegmentIdx < segCount - 1,
            vibrate: guidedRide,
            // "3 정거장" 에서 숫자를 뺀 말 — 러시아어 · 폴란드어처럼 수에 따라 바뀌는 말도 맞게
            stopsUnits: (0..<max(seg.stations.count, 1)).map { NavLoc.stopsUnitWord($0, lang) },
            labels: .init(
                getOffAt: NavLoc.alightCalm.resolved(lang),
                nextStation: NavLoc.nextStationShort.resolved(lang),
                nextStopGetOff: NavLoc.nextStopGetOff.resolved(lang),
                getOffNow: NavLoc.getOffNow.resolved(lang),
                transfer: NavLoc.transferLabel.resolved(lang)
            )
        )
    }

    /// Average seconds-per-stop for a segment — derived from `SegmentTiming`
    /// if a schedule lookup succeeds, otherwise a 2-minute fallback.
    private func secondsPerStop(for seg: JourneySegment) -> Int {
        let stops = max(seg.stopCount, 1)
        if let timing = SubwayScheduleService.timing(for: seg, at: Date()) {
            let total = max(timing.travelMinutes * 60, stops)
            return max(total / stops, 60)
        }
        return 120
    }

    /// Current estimated Korean station name for the given segment, derived
    /// from `boardedAt` + `secondsPerStop`. Falls back to the boarding station
    /// if not yet boarded.
    private func estimatedCurrentKo(in seg: JourneySegment) -> String {
        guard let bt = boardedAt, !seg.stations.isEmpty else { return seg.stations.first ?? "" }
        let secsPerStop = secondsPerStop(for: seg)
        let elapsed = max(Int(Date().timeIntervalSince(bt)), 0)
        let totalStops = max(seg.stopCount, 1)
        let stopsTraveled = min(elapsed / secsPerStop, totalStops)
        let idx = min(stopsTraveled, seg.stations.count - 1)
        return seg.stations[idx]
    }

    /// Back-calculates `boardedAt` so the time-based estimator now reports
    /// `chosenKo` as the current station. Effectively a one-tap correction.
    private func applyPositionCorrection(to chosenKo: String, in seg: JourneySegment) {
        guard let idx = seg.stations.firstIndex(of: chosenKo) else { return }
        let secsPerStop = secondsPerStop(for: seg)
        let elapsedSecs = idx * secsPerStop + secsPerStop / 2
        boardedAt = Date(timeIntervalSinceNow: -Double(elapsedSecs))
        // Sync all sensor baselines to the manually chosen index
        positionTracker.forceIndex(idx)
        let haptic = UIImpactFeedbackGenerator(style: .light)
        haptic.impactOccurred()
    }

    // MARK: Finished block

    /// 무료 안내 탑승을 다 쓴 뒤의 탑승: 무엇이 꺼졌는지와 화면을 켜 두라는 말.
    /// 결제 화면은 사람이 눌렀을 때만 연다 — 열차 안에서 길을 막지 않는다.
    private var basicRideBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "iphone")
                    .font(.footnote).fontWeight(.bold)
                Text(NavLoc.proBasicRide.resolved(displayLanguage))
                    .font(.footnote).fontWeight(.semibold)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(KoreaNaviTheme.labelSecondary)
            Button {
                paywallReason = "basic_ride"
                showPaywall = true
            } label: {
                Label(NavLoc.proGet.resolved(displayLanguage), systemImage: "bell.badge.fill")
                    .font(.footnote).fontWeight(.bold)
            }
            .tint(KoreaNaviTheme.accent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(KoreaNaviTheme.surface, in: RoundedRectangle(cornerRadius: KoreaNaviTheme.radiusMD))
    }

    /// 도착 화면의 Pro 안내. 마지막 무료 회차를 앞두면 미리 알리고, 다 쓰면 권한다.
    @ViewBuilder
    private var arrivalProNote: some View {
        if let left = pro.freeRidesLeft, left <= 1 {
            VStack(spacing: 10) {
                Text((left == 0 ? NavLoc.proUsedUp : NavLoc.proLastFreeRide).resolved(displayLanguage))
                    .font(.subheadline).fontWeight(.semibold)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(KoreaNaviTheme.labelPrimary)
                Button {
                    paywallReason = "arrival"
                    showPaywall = true
                } label: {
                    Label(NavLoc.proGet.resolved(displayLanguage), systemImage: "bell.badge.fill")
                        .font(.subheadline).fontWeight(.bold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
                .tint(KoreaNaviTheme.accent)
            }
            .padding(16)
            .background(KoreaNaviTheme.surface, in: RoundedRectangle(cornerRadius: KoreaNaviTheme.radiusLG))
        }
    }

    @ViewBuilder
    private func finishedBlock(j: TransferJourney) -> some View {
        if newDesign { signFinishedBlock(j: j) } else { legacyFinishedBlock(j: j) }
    }

    /// 지금 화면(새 디자인을 켜지 않았을 때)의 도착 카드.
    private func legacyFinishedBlock(j: TransferJourney) -> some View {
        let destKo = j.segments.last?.stations.last ?? ""
        // Bilingual on the arrival hero — Hangul is the platform sign anchor.
        let destDisplay = MetroLineData.displayBilingual(for: destKo, language: displayLanguage)
        let color = j.segments.last?.line.color ?? .green

        return VStack(spacing: 18) {
            Image(systemName: "checkmark.seal.fill")
                .font(.largeTitle)
                .foregroundStyle(color)
                .padding(.top, 30)

            Text(NavLoc.arrived.resolved(displayLanguage))
                .font(.largeTitle).fontWeight(.black)
                .foregroundStyle(color)
            // 길게 눌러 복사 — 택시 · 지도 앱에 역 이름을 붙여 넣을 때.
            Text(destDisplay)
                .font(.title2).fontWeight(.bold)
                .multilineTextAlignment(.center)
                .textSelection(.enabled)

            exitGuideButton(destKo, tint: color)
                .padding(.top, 4)

            Button {
                withAnimation(.easeInOut(duration: 0.3)) { resetJourney() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.counterclockwise").font(.body)
                    Text(NavLoc.startOver.resolved(displayLanguage)).font(.body).fontWeight(.semibold)
                    .accessibilityInputLabels([Text(NavLoc.startOver.resolved(displayLanguage))])
                }
                .foregroundStyle(color)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(color.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity)
        .padding(30)
        .background(color.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(color.opacity(highContrast ? 0.8 : 0.25),
                                                           lineWidth: highContrast ? 2 : 1.2))
    }

    private func visualStationDot(station: String, isBoarding: Bool, isTrainHere: Bool, lineColor: Color, railLeft: Bool, railRight: Bool) -> some View {
        progressNode(lineColor: lineColor, railLeft: railLeft, railRight: railRight) {
            // Top slot: train icon if it's here, otherwise a pin on the
            // station to get off at so the right end reads as the destination.
            if isTrainHere {
                Image(systemName: "tram.fill")
                    .font(.title3)
                    .foregroundStyle(KoreaNaviTheme.warn)
                    .symbolEffect(.pulse)
            } else if isBoarding {
                Image(systemName: "mappin.and.ellipse")
                    .font(.title3).fontWeight(.bold)
                    .foregroundStyle(lineColor)
            } else {
                Color.clear
            }
        } marker: {
            Circle()
                .fill(isBoarding ? lineColor : (isTrainHere ? KoreaNaviTheme.warn : Color.gray.opacity(0.5)))
                .frame(width: isBoarding ? 18 : 12,
                       height: isBoarding ? 18 : 12)
                .overlay(
                    Circle()
                        .stroke(.white, lineWidth: isBoarding ? 2 : 0)
                )
        } label: {
            Text(MetroLineData.displayName(for: station, language: displayLanguage))
                .font(.body).fontWeight(isBoarding ? .bold : .regular)
                .foregroundStyle(isBoarding ? KoreaNaviTheme.labelPrimary : KoreaNaviTheme.labelSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
    }

    /// One equal-width column of the progress diagram: fixed-height top slot,
    /// marker centred on its rail halves, and a label row.
    private func progressNode<Top: View, Marker: View, Label: View>(
        lineColor: Color, railLeft: Bool, railRight: Bool,
        @ViewBuilder top: () -> Top,
        @ViewBuilder marker: () -> Marker,
        @ViewBuilder label: () -> Label
    ) -> some View {
        VStack(spacing: 4) {
            top().frame(height: 24)
            ZStack {
                HStack(spacing: 0) {
                    Rectangle().fill(railLeft ? lineColor.opacity(0.4) : .clear)
                    Rectangle().fill(railRight ? lineColor.opacity(0.4) : .clear)
                }
                .frame(height: 3)
                marker()
            }
            .frame(height: 24)
            label().frame(height: 22)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Localized VoiceOver labels

    private func a11yNextStop(currentKo: String, nextKo: String) -> String {
        let cur = MetroLineData.displayName(for: currentKo, language: displayLanguage)
        let nxt = MetroLineData.displayName(for: nextKo, language: displayLanguage)
        return NavLoc.a11yNextStop.fill(displayLanguage, cur, nxt)
    }

    private func a11yNearCurrent(currentKo: String, nextKo: String?) -> String {
        let cur = MetroLineData.displayName(for: currentKo, language: displayLanguage)
        let nxt = nextKo.map { MetroLineData.displayName(for: $0, language: displayLanguage) } ?? ""
        return NavLoc.a11yNearCurrent.fill(displayLanguage, cur, nxt)
    }

    private func a11yStopsToAlight(alightKo: String, stops: Int, mins: Int?) -> String {
        let dest = MetroLineData.displayName(for: alightKo, language: displayLanguage)
        let base = NavLoc.a11yStopsToDest.fill(displayLanguage, NavLoc.stopsRemaining(stops, displayLanguage), dest)
        return mins.map { NavLoc.a11yAboutMinutes.fill(displayLanguage, base, "\($0)") } ?? base
    }

    /// Shows where the user currently is relative to the destination, with an
    /// adaptive level of detail: when the destination is within 2 stops every
    /// station from the current position to the destination is drawn; when it's
    /// farther the middle collapses to "current ⋯ destination", and the dots
    /// progressively reappear as the train closes in.
    private func inTransitProgressVisual(seg: JourneySegment, currentKo: String, alightKo: String) -> some View {
        let destIdx = seg.stations.count - 1
        let curIdx = seg.stations.firstIndex(of: currentKo) ?? 0
        let remaining = max(destIdx - curIdx, 0)

        // Expand every station only when within 2 stops (≤ 3 dots); collapse the
        // middle to an ellipsis beyond that.
        let expanded = remaining <= 2
        let expandedStations = expanded && curIdx <= destIdx
            ? Array(seg.stations[curIdx...destIdx])
            : []

        // Equal-width nodes, each drawing its own rail halves, so the line runs
        // unbroken through every dot centre.
        return HStack(alignment: .top, spacing: 0) {
            if expanded {
                ForEach(Array(expandedStations.enumerated()), id: \.offset) { idx, st in
                    visualStationDot(
                        station: st,
                        isBoarding: st == alightKo,
                        isTrainHere: st == currentKo,
                        lineColor: seg.line.color,
                        railLeft: idx > 0,
                        railRight: idx < expandedStations.count - 1
                    )
                }
            } else {
                // Collapsed: current (tram) ⋯ destination.
                visualStationDot(
                    station: currentKo, isBoarding: false, isTrainHere: true,
                    lineColor: seg.line.color, railLeft: false, railRight: true
                )
                progressEllipsisNode(lineColor: seg.line.color)
                visualStationDot(
                    station: alightKo, isBoarding: true, isTrainHere: false,
                    lineColor: seg.line.color, railLeft: true, railRight: false
                )
            }
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: expanded)
        .padding(10)
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    /// A node with a centered "⋯" standing in for the collapsed run of
    /// intermediate stations between the current position and the destination.
    private func progressEllipsisNode(lineColor: Color) -> some View {
        progressNode(lineColor: lineColor, railLeft: true, railRight: true) {
            Color.clear
        } marker: {
            Text(verbatim: "⋯")
                .font(.system(size: 24, weight: .black))
                .foregroundStyle(lineColor.opacity(0.75))
                .padding(.horizontal, 10)
                .background(Color(.systemBackground))
        } label: {
            Color.clear
        }
    }

    /// Compact chip row showing alternative valid "행" signs — tap to switch displayed terminus.
    private func alternativeTerminiRow(alts: [String], segIdx: Int, lineColor: Color) -> some View {
        let orLabel = NavLoc.anyDirectionWorks.resolved(displayLanguage)
        // Show at most 2 alternatives; collapse the rest behind a "+N" chip
        let visible = Array(alts.prefix(2))
        let hiddenCount = max(0, alts.count - 2)
        return VStack(alignment: .leading, spacing: 4) {
            Text(orLabel)
                .font(.caption2).fontWeight(.medium)
                .foregroundStyle(KoreaNaviTheme.labelTertiary)
            HStack(spacing: 6) {
                ForEach(visible, id: \.self) { terminus in
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        terminiOverride[segIdx] = terminus
                    } label: {
                        Text(self.terminusSign(terminus))
                            .font(.caption).fontWeight(.semibold)
                            .foregroundStyle(lineColor)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(lineColor.opacity(0.1))
                            .clipShape(Capsule())
                            .overlay(Capsule().strokeBorder(lineColor.opacity(0.4), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                if hiddenCount > 0 {
                    Text(verbatim: "+\(hiddenCount)")
                        .font(.caption).fontWeight(.medium)
                        .foregroundStyle(KoreaNaviTheme.labelTertiary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.secondary.opacity(0.08))
                        .clipShape(Capsule())
                }
            }
        }
    }

    private func terminusSign(_ ko: String) -> String {
        NavLoc.trainBoundFor.fill(displayLanguage, MetroLineData.displayName(for: ko, language: displayLanguage))
    }

    /// Shows landmark stations ahead in the direction of travel so the user can
    /// match the text to the actual physical platform direction signs.
    /// e.g. "시청 · 왕십리 방향" at 홍대입구 내선순환.
    private func platformDirectionHint(landmarks: [String], lineColor: Color) -> some View {
        let names = landmarks.map { MetroLineData.displayName(for: $0, language: displayLanguage) }
        return Text(NavLoc.landmarksDirection.fill(displayLanguage, names.joined(separator: " · ")))
            .font(.largeTitle).fontWeight(.black)
            .foregroundStyle(lineColor)
            .lineLimit(2)
            .minimumScaleFactor(0.65)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Direction label translated for current display language.
    /// Direction display shown above the approach visual: circular landmark hint,
    /// or the destination-oriented "○○ 방면" for linear lines.
    @ViewBuilder
    private func directionLabelBlock(seg: JourneySegment, displayedTerminus: String, segDestKo: String) -> some View {
        let isCircularLabel = displayedTerminus == "내선순환" || displayedTerminus == "외선순환"
        if isCircularLabel {
            let landmarks = MetroLineData.aheadLandmarks(
                from: seg.stations.first ?? "",
                toward: displayedTerminus,
                lineNumber: seg.line.number
            )
            if !landmarks.isEmpty {
                platformDirectionHint(landmarks: landmarks, lineColor: seg.line.color)
            } else {
                Text(directionLabel(terminus: displayedTerminus))
                    .font(.title3).fontWeight(.heavy)
                    .foregroundStyle(seg.line.color)
            }
        } else {
            Text(towardDirectionLabel(segDestKo))
                .font(.title3).fontWeight(.heavy)
                .foregroundStyle(seg.line.color)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Destination-oriented direction label, e.g. "경마공원 방면" — used instead of a
    /// single "○○행" terminus, which can mislead (some same-direction trains stop
    /// short of the destination).
    private func towardDirectionLabel(_ destKo: String) -> String {
        let name = MetroLineData.displayName(for: destKo, language: displayLanguage)
        return NavLoc.towardDestination.fill(displayLanguage, name)
    }

    private func directionLabel(terminus: String) -> String {
        // Circular direction labels are already descriptive — translate directly.
        if terminus == "내선순환" { return NavLoc.innerLoop.resolved(displayLanguage) }
        if terminus == "외선순환" { return NavLoc.outerLoop.resolved(displayLanguage) }
        let display = MetroLineData.displayName(for: terminus, language: displayLanguage)
        return NavLoc.towardTerminus.fill(displayLanguage, display)
    }

    /// Terminus names that make a train VALID (green) vs the ones to avoid (red),
    /// for the camera scanner reading a train's destination display.
    ///
    /// A train is valid only if its terminus is at the destination or BEYOND it.
    /// Crucially, a same-direction train that terminates *before* the destination
    /// (e.g. a 사당행 when you're heading to 경마공원) is invalid — so "green" is
    /// "destination and beyond", and "red" is "everything before the destination"
    /// (which includes both short-turn termini and the opposite direction).
    ///
    /// Two exceptions, because riders also aim at the platform's station sign
    /// ("← 잠원 | 고속터미널 | 교대 →"):
    /// - The boarding station itself is on every sign here, so it's no marker at all.
    /// - The next stop is returned separately as `nextStop` (a weak green): a sign
    ///   pointing to it means this platform — it's no short-turn terminus.
    /// Station-skipping train types (급행) on the route this segment rides.
    private func trainServices(for seg: JourneySegment) -> [TrainService] {
        let boarding = seg.stations.first ?? ""
        let dest = seg.stations.last ?? ""
        return seg.line.routes.first { $0.stations.contains(boarding) && $0.stations.contains(dest) }?.services ?? []
    }

    private func directionMarkers(for seg: JourneySegment) -> (forward: Set<String>, backward: Set<String>, nextStop: Set<String>) {
        let boarding = seg.stations.first ?? ""
        let dest = seg.stations.last ?? ""
        guard let route = seg.line.routes.first(where: { $0.stations.contains(boarding) && $0.stations.contains(dest) }),
              let bi = route.stations.firstIndex(of: boarding),
              let di = route.stations.firstIndex(of: dest), bi != di,
              !route.isCircular else {
            // Circular / unknown route: green = the actual path this train takes.
            // 순환선은 배열 순서가 방향이 아니다(이음매를 넘는 길은 배열에서 거꾸로 보인다).
            return (Set(seg.stations.dropFirst()), [], [])
        }
        let stations = route.stations
        let step = di > bi ? 1 : -1
        let next = stations[bi + step]
        var green = Set<String>()
        var red = Set<String>()
        if di > bi {
            green.formUnion(stations[di...])     // destination and beyond
            red.formUnion(stations[..<di])       // before destination (incl. opposite dir)
        } else {
            green.formUnion(stations[...di])
            red.formUnion(stations[(di + 1)...])
        }
        red.subtract(green)
        red.remove(boarding)
        let nextStop: Set<String> = green.contains(next) ? [] : [next]
        red.subtract(nextStop)
        return (forward: green, backward: red, nextStop: nextStop)
    }

    private func resetJourney() {
        withAnimation(.easeInOut(duration: 0.3)) {
            toStation = nil
            currentBlockIdx = 0
            previewIdx = nil
            selectedJourneyIdx = 0
            boardedAt = nil
            boardedSegmentIdx = -1
            maxCompletedIdx = -1
            revisitFromIdx = nil
        }
    }

    // MARK: Current-station header (top of screen, line-colored)

    /// Top-of-screen current station card. Modeled after the iconic Seoul
    /// subway station sign — thick colored border on a white capsule with the
    /// line number badge on the left, station name centered, and a tap
    /// affordance on the right.
    private var currentStationHeader: some View {
        let ko = fromStation ?? ""
        // Bilingual on the prominent current-station header.
        let display = MetroLineData.displayBilingual(for: ko, language: displayLanguage)
        let lines = MetroLineData.linesContaining(ko)
        let primaryColor = lines.first.map { MetroLineData.lineColor($0) } ?? KoreaNaviTheme.accent

        let lineNames = lines.map { MetroLineData.lineSpokenName($0, displayLanguage) }.joined(separator: ", ")
        let stationName = MetroLineData.displayName(for: ko, language: displayLanguage)
        let lineSuffix = lines.isEmpty ? "" : ", \(lineNames)"
        let headerLabel = NavLoc.currentStationA11y.fill(displayLanguage, stationName, lineSuffix)

        return Button {
            showFromPicker = true
        } label: {
            HStack(alignment: .center, spacing: 12) {
                stationCardLayout {
                    lineBadges(lines)

                    VStack(alignment: .leading, spacing: 2) {
                        // Prefer one line (scale down slightly if needed).
                        // Only wrap (as many lines as needed) when the name is genuinely too
                        // long to fit on one — avoids a single-character orphan.
                        ViewThatFits {
                            Text(display)
                                .font(.title).fontWeight(.black)
                                .foregroundStyle(KoreaNaviTheme.labelPrimary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.72)
                            Text(display)
                                .font(.title).fontWeight(.black)
                                .foregroundStyle(KoreaNaviTheme.labelPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                Spacer()

                Text(NavLoc.changeDepartureStation.resolved(displayLanguage))
                    .font(.caption).fontWeight(.semibold)
                    .foregroundStyle(primaryColor)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(primaryColor.opacity(0.12), in: Capsule())
            }
            .padding(.vertical, 12)
            .padding(.leading, 10)
            .padding(.trailing, 20)
            .background(
                RoundedRectangle(cornerRadius: 20)
                    .fill(Color(.systemBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20)
                    .strokeBorder(primaryColor, lineWidth: 4)
            )
            .contentShape(RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .accessibilityLabel(headerLabel)
        .accessibilityHint(NavLoc.longPressLanguageHint.resolved(displayLanguage))
        .accessibilityInputLabels([Text(NavLoc.currentStationTitle.resolved(displayLanguage)),
                                   Text(NavLoc.changeDepartureStation.resolved(displayLanguage))])
        .highPriorityGesture(
            LongPressGesture(minimumDuration: 0.6).onEnded { _ in
                let haptic = UIImpactFeedbackGenerator(style: .medium)
                haptic.impactOccurred()
                showLanguagePicker = true
                Task { await LanguageLongPressTip.didLongPress.donate() }
            }
        )
        .accessibilityAction(named: Text(NavLoc.changeLanguageAction.resolved(displayLanguage))) { showLanguagePicker = true }
        .popoverTip(languageTipPopover, arrowEdge: .top)
    }

    // MARK: Destination-focused body (no journey yet)

    /// From + To capsules centered vertically with a directional arrow connector.
    private var destinationFocusBody: some View {
        // 평소에는 가운데에 서고, 큰 글자로 화면보다 길어지면 넘겨 본다(위아래가 잘리지 않게).
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)

                    VStack(spacing: 0) {
                        fromInputCard

                        if dynamicTypeSize.isAccessibilitySize {
                            TipView(LanguageLongPressTip(lang: displayLanguage))
                                .padding(.horizontal, 16)
                        }

                        // Vertical arrow connector between departure and destination
                        VStack(spacing: 2) {
                            Rectangle()
                                .fill(KoreaNaviTheme.accent.opacity(0.6))
                                .frame(width: 3, height: 16)
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.title)
                                .foregroundStyle(KoreaNaviTheme.accent)
                            Rectangle()
                                .fill(KoreaNaviTheme.accent.opacity(0.6))
                                .frame(width: 3, height: 16)
                        }
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 4)

                        destinationCTA

                        recentDestinationsRow
                    }

                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    // MARK: Recent destinations

    /// 지금 보여 줄 최근 도착역 — 출발역과 같은 역은 뺀다.
    private var recentDestinations: [String] {
        recentDestinationsRaw.split(separator: "\n").map(String.init).filter { $0 != fromStation }
    }

    private func rememberDestination(_ ko: String) {
        #if DEBUG
        if ScreenshotScene.current != nil { return }
        #endif
        let rest = recentDestinationsRaw.split(separator: "\n").map(String.init).filter { $0 != ko }
        recentDestinationsRaw = ([ko] + rest).prefix(Self.recentDestinationLimit).joined(separator: "\n")
    }

    /// 도착역 카드 아래의 작은 칩 한 줄. 기록이 없으면 아무것도 그리지 않는다.
    @ViewBuilder
    private var recentDestinationsRow: some View {
        let recents = recentDestinations
        if !recents.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.subheadline).fontWeight(.semibold)
                        .foregroundStyle(KoreaNaviTheme.labelSecondary)
                        .accessibilityHidden(true)
                    ForEach(recents, id: \.self) { ko in
                        recentDestinationChip(ko)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 4)
            }
            .padding(.top, 6)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(NavLoc.recentDestinations.resolved(displayLanguage))
        }
    }

    private func recentDestinationChip(_ ko: String) -> some View {
        let color = MetroLineData.linesContaining(ko).first.map { MetroLineData.lineColor($0) } ?? KoreaNaviTheme.accent
        return Button {
            selectedJourneyIdx = 0
            toStation = ko
        } label: {
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(MetroLineData.displayName(for: ko, language: displayLanguage))
                    .font(.subheadline).fontWeight(.semibold)
                    .foregroundStyle(KoreaNaviTheme.labelPrimary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Capsule().fill(Color(.secondarySystemBackground)))
            .contentShape(Capsule())
        }
        .buttonStyle(PressScaleButtonStyle())
        .accessibilityIdentifier("chip.recent")
    }

    /// 역 카드 왼쪽의 노선 배지들. 배지 글자(GTX-A 등)는 줄이거나 자르지 않는다 —
    /// 큰 글자에서는 카드가 배지와 역 이름을 위아래로 세워 자리를 내준다(stationCardLayout).
    private func lineBadges(_ lines: [Int]) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(BadgeFlowLayout(spacing: 4))
            : AnyLayout(VStackLayout(spacing: 4))
        return layout {
            ForEach(lines, id: \.self) { num in
                let compact = lines.count >= 3
                Text(MetroLineData.lineBadgeText(num))
                    .font(compact ? .subheadline : .body).fontWeight(.black)
                    .foregroundStyle(.white)
                    .fixedSize()
                    .padding(.horizontal, 4)
                    .frame(minWidth: compact ? 30 : 36, minHeight: compact ? 30 : 36)
                    .background(MetroLineData.lineColor(num))
                    .clipShape(Capsule())
                    .accessibilityLabel(MetroLineData.lineSpokenName(num, displayLanguage))
            }
        }
    }

    /// 역 카드 안 배지 · 역 이름 묶음. 평소에는 나란히, 큰 글자에서는 위아래로.
    private var stationCardLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
    }

    /// 언어 바꾸기 말풍선. 큰 글자에서는 말풍선이 아래 카드를 통째로 덮으므로
    /// 띄우지 않고 카드 사이에 글로 끼워 둔다(destinationFocusBody).
    private var languageTipPopover: LanguageLongPressTip? {
        dynamicTypeSize.isAccessibilitySize ? nil : LanguageLongPressTip(lang: displayLanguage)
    }

    /// Departure input card — shows selected station or a placeholder when nil.
    @ViewBuilder
    private var fromInputCard: some View {
        let ko = fromStation
        let lines = ko.map { MetroLineData.linesContaining($0) } ?? []
        let primaryColor = lines.first.map { MetroLineData.lineColor($0) } ?? KoreaNaviTheme.accent

        Button {
            showFromPicker = true
        } label: {
            HStack(alignment: .center, spacing: 12) {
                if let ko = ko {
                    stationCardLayout {
                        lineBadges(lines)
                        VStack(alignment: .leading, spacing: 2) {
                            let display = MetroLineData.displayBilingual(for: ko, language: displayLanguage)
                            ViewThatFits {
                                Text(display)
                                    .font(.title).fontWeight(.black)
                                    .foregroundStyle(KoreaNaviTheme.labelPrimary)
                                    .lineLimit(1).minimumScaleFactor(0.72)
                                Text(display)
                                    .font(.title).fontWeight(.black)
                                    .foregroundStyle(KoreaNaviTheme.labelPrimary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                } else {
                    ZStack {
                        Circle()
                            .fill(KoreaNaviTheme.accent.opacity(0.12))
                            .frame(width: 36, height: 36)
                        if isLocating {
                            ProgressView().tint(KoreaNaviTheme.accent).scaleEffect(0.8)
                        } else {
                            Image(systemName: "location.fill")
                                .font(.body).fontWeight(.black)
                                .foregroundStyle(KoreaNaviTheme.accentText)
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(departurePlaceholderLabel)
                            .font(.title).fontWeight(.black)
                            .foregroundStyle(isLocating ? KoreaNaviTheme.labelSecondary : KoreaNaviTheme.labelPrimary)
                            // 큰 글씨에서도 잘리지 않게 줄을 늘린다.
                            .fixedSize(horizontal: false, vertical: true)
                        if isLocating {
                            Text(locatingLabel)
                                .font(.body)
                                .foregroundStyle(KoreaNaviTheme.labelSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            Text(departureHintLabel)
                                .font(.subheadline)
                                .foregroundStyle(KoreaNaviTheme.accentText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                Spacer()

                Image(systemName: "chevron.forward")
                    .font(.body).fontWeight(.bold)
                    .foregroundStyle(ko != nil ? primaryColor : KoreaNaviTheme.accentText)
            }
            .padding(.vertical, 12)
            .padding(.leading, 10)
            .padding(.trailing, 20)
            .background(RoundedRectangle(cornerRadius: 20).fill(Color(.systemBackground)))
            .overlay(
                RoundedRectangle(cornerRadius: 20)
                    .strokeBorder(ko != nil ? primaryColor : KoreaNaviTheme.accent,
                                  lineWidth: 4)
            )
            .shadow(color: (ko != nil ? primaryColor : KoreaNaviTheme.accent).opacity(0.18), radius: 10, x: 0, y: 4)
            .contentShape(RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(PressScaleButtonStyle())
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .accessibilityInputLabels([Text(NavLoc.currentStationTitle.resolved(displayLanguage)),
                                   Text(departurePlaceholderLabel)])
        .accessibilityIdentifier("card.departure")
        .highPriorityGesture(
            LongPressGesture(minimumDuration: 0.6).onEnded { _ in
                let haptic = UIImpactFeedbackGenerator(style: .medium)
                haptic.impactOccurred()
                showLanguagePicker = true
                Task { await LanguageLongPressTip.didLongPress.donate() }
            }
        )
        .accessibilityAction(named: Text(NavLoc.changeLanguageAction.resolved(displayLanguage))) { showLanguagePicker = true }
        .popoverTip(languageTipPopover, arrowEdge: .top)
    }

    private var departurePlaceholderLabel: String {
        NavLoc.departurePlaceholder.resolved(displayLanguage)
    }

    private var departureHintLabel: String {
        NavLoc.departureHint.resolved(displayLanguage)
    }

    private var locatingLabel: String {
        NavLoc.locating.resolved(displayLanguage)
    }

    private var preBoardingStatusLabel: String {
        NavLoc.preBoardingStatus.resolved(displayLanguage)
    }

    /// Compact "line + bound-for" sign, e.g. "4호선 사당행", shown on the
    /// pre-boarding status row so the rider can match it to the platform's
    /// destination indicator.
    private func lineDirectionLabel(seg: JourneySegment, terminus: String) -> String {
        let dir = directionLabel(terminus: terminus)
        // Named lines (GTX-A, 경춘선, 부산 1호선 …) don't read as "N号線" —
        // show the proper name instead of the internal number.
        if seg.line.code != nil {
            switch displayLanguage {
            case .korean:   return "\(seg.line.name) \(dir)"
            default:        return "\(seg.line.localizedName(displayLanguage)) · \(dir)"
            }
        }
        switch displayLanguage {
        case .korean:   return "\(seg.line.name) \(dir)"
        case .japanese: return "\(seg.line.badgeText)号線 \(dir)"
        case .english:  return "Line \(seg.line.badgeText) · \(dir)"
        case .chinese:  return "\(seg.line.badgeText)号线 \(dir)"
        case .chineseTraditional: return "\(seg.line.badgeText)號線 \(dir)"
        default:        return "\(seg.line.localizedName(displayLanguage)) · \(dir)"
        }
    }

    private var boardingSwipeHintLabel: String {
        NavLoc.slideToBoard.resolved(displayLanguage)
    }

    private var transferSwipeHintLabel: String {
        NavLoc.slideToTransfer.resolved(displayLanguage)
    }

    private var alightSliderLabel: String {
        // 마지막 노선의 슬라이더: 밀면 안내를 끝내고 도착 화면으로 간다.
        endGuidanceLabel
    }

    private var revisitAlertTitle: String {
        NavLoc.revisitAlertTitle.resolved(displayLanguage)
    }

    private var revisitConfirmLabel: String {
        NavLoc.revisitContinue.resolved(displayLanguage)
    }

    private var revisitStayLabel: String {
        NavLoc.revisitGoBack.resolved(displayLanguage)
    }

    private var destinationCTA: some View {
        let ko = toStation
        let lines = ko.map { MetroLineData.linesContaining($0) } ?? []
        let primaryColor = lines.first.map { MetroLineData.lineColor($0) } ?? KoreaNaviTheme.accent

        return Button {
            showToPicker = true
        } label: {
            HStack(alignment: .center, spacing: 12) {
                if let ko = ko {
                    stationCardLayout {
                        lineBadges(lines)
                        VStack(alignment: .leading, spacing: 2) {
                            let display = MetroLineData.displayBilingual(for: ko, language: displayLanguage)
                            ViewThatFits {
                                Text(display)
                                    .font(.title).fontWeight(.black)
                                    .foregroundStyle(KoreaNaviTheme.labelPrimary)
                                    .lineLimit(1).minimumScaleFactor(0.72)
                                Text(display)
                                    .font(.title).fontWeight(.black)
                                    .foregroundStyle(KoreaNaviTheme.labelPrimary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                } else {
                    ZStack {
                        Circle()
                            .fill(KoreaNaviTheme.accent.opacity(0.12))
                            .frame(width: 36, height: 36)
                        Image(systemName: "magnifyingglass")
                            .font(.body).fontWeight(.black)
                            .foregroundStyle(KoreaNaviTheme.accentText)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(NavLoc.whereToGo.resolved(displayLanguage))
                            .font(.title).fontWeight(.black)
                            .foregroundStyle(KoreaNaviTheme.labelPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(NavLoc.tapStationForRoute.resolved(displayLanguage))
                            .font(.body).fontWeight(.medium)
                            .foregroundStyle(KoreaNaviTheme.labelGuide)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer()

                Image(systemName: "chevron.forward")
                    .font(.body).fontWeight(.bold)
                    .foregroundStyle(ko != nil ? primaryColor : KoreaNaviTheme.accentText)
            }
            .padding(.vertical, 12)
            .padding(.leading, 10)
            .padding(.trailing, 20)
            .background(RoundedRectangle(cornerRadius: 20).fill(Color(.systemBackground)))
            .overlay(
                RoundedRectangle(cornerRadius: 20)
                    .strokeBorder(ko != nil ? primaryColor : KoreaNaviTheme.accent, lineWidth: 4)
            )
            .shadow(color: (ko != nil ? primaryColor : KoreaNaviTheme.accent).opacity(0.18), radius: 10, x: 0, y: 4)
            .contentShape(RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(PressScaleButtonStyle())
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .accessibilityLabel(NavLoc.whereToGo.resolved(displayLanguage))
        .accessibilityHint(NavLoc.tapStationForRoute.resolved(displayLanguage))
        .accessibilityInputLabels([Text(NavLoc.destinationTitle.resolved(displayLanguage)),
                                   Text(NavLoc.whereToGo.resolved(displayLanguage))])
        .accessibilityIdentifier("card.destination")
        .highPriorityGesture(
            LongPressGesture(minimumDuration: 0.6).onEnded { _ in
                let haptic = UIImpactFeedbackGenerator(style: .medium)
                haptic.impactOccurred()
                showLanguagePicker = true
                Task { await LanguageLongPressTip.didLongPress.donate() }
            }
        )
        .accessibilityAction(named: Text(NavLoc.changeLanguageAction.resolved(displayLanguage))) { showLanguagePicker = true }
    }

    #if DEBUG
    /// App Store screenshots: puts the screen in a fixed state from a launch
    /// argument (`-KoreaNaviShotScene route|board|ride|search|language`) so every
    /// language is captured with the same journey. Debug builds only.
    private func applyScreenshotScene() {
        guard let scene = ScreenshotScene.current else { return }
        fromStation = UserDefaults.standard.string(forKey: "KoreaNaviShotFrom") ?? "홍대입구"
        switch scene {
        case .home:
            return
        case .search:
            showToPicker = true
            return
        case .language:
            showLanguagePicker = true
            return
        case .paywall:
            // 심사 제출용 결제 화면 스크린샷 (가격은 Xcode 실행 + KoreaNavi.storekit 에서만 뜬다).
            paywallReason = "settings"
            showPaywall = true
            return
        case .exits:
            screenshotExitGuide = true
            return
        default:
            break
        }
        toStation = UserDefaults.standard.string(forKey: "KoreaNaviShotTo") ?? "명동"
        guard scene != .route else { return }
        Task { @MainActor in
            // Let the journey-change resets run first.
            try? await Task.sleep(for: .milliseconds(400))
            journeyConfirmed = true
            guard scene == .ride else { return }
            try? await Task.sleep(for: .milliseconds(300))
            boardedSegmentIdx = 0
            boardedAt = Date(timeIntervalSinceNow: -100)
        }
    }
    #endif

    private func autoLocateIfNeeded() {
        guard !didAutoLocate, !isLocating else { return }
        // 세이프 모드에서는 시작하자마자 위치를 찾지 않는다 — 사용자가 직접 출발역을 누르면 찾는다.
        guard !KoreaNaviLaunch.isSafeMode else { return }
        guard hasCompletedOnboarding || ScreenshotScene.isActive else { return }
        didAutoLocate = true
        Task { await detectCurrentStation(automatic: true) }
    }

    /// 저장해 둔 역 이름이 지금 노선도에도 있을 때만 돌려준다.
    static func rememberedStation(_ saved: String) -> String? {
        MetroLineData.linesContaining(saved).isEmpty ? nil : saved
    }

    // MARK: Alight warning escalation

    /// Visual urgency state for the alight-target card during in-transit.
    /// Each case packages headline, accent color, sizing, and borders so the
    /// card escalates smoothly: calm → prepare → imminent → now.
    private enum AlightWarningLevel {
        case calm, prepare, imminent, now

        static func from(stopsRemaining: Int) -> AlightWarningLevel {
            switch stopsRemaining {
            case 0:    return .now
            case 1:    return .imminent
            case 2, 3: return .prepare
            default:   return .calm
            }
        }

        var icon: String {
            switch self {
            case .calm:     return "flag.checkered"
            case .prepare:  return "exclamationmark.triangle.fill"
            case .imminent: return "exclamationmark.circle.fill"
            case .now:      return "figure.walk.departure"
            }
        }

        var accent: Color {
            switch self {
            case .calm:     return KoreaNaviTheme.labelSecondary
            case .prepare:  return KoreaNaviTheme.warn
            case .imminent: return KoreaNaviTheme.accentText
            case .now:      return KoreaNaviTheme.go
            }
        }

        var bgColor: Color {
            switch self {
            case .calm:     return Color.clear
            case .prepare:  return KoreaNaviTheme.warn.opacity(0.12)
            case .imminent: return KoreaNaviTheme.accent.opacity(0.14)
            case .now:      return KoreaNaviTheme.go.opacity(0.18)
            }
        }

        var borderOpacity: Double {
            switch self {
            case .calm:     return 0.0
            case .prepare:  return 0.55
            case .imminent: return 0.75
            case .now:      return 0.85
            }
        }

        var borderWidth: CGFloat {
            switch self {
            case .calm:     return 0
            case .prepare:  return 2
            case .imminent: return 3
            case .now:      return 4
            }
        }

        var padding: CGFloat {
            switch self {
            case .calm:     return 12
            case .prepare:  return 13
            case .imminent: return 14
            case .now:      return 16
            }
        }

        var koSize: CGFloat {
            switch self {
            case .calm:     return 24
            case .prepare:  return 30
            case .imminent: return 36
            case .now:      return 42
            }
        }

        func headline(lang: StationLanguage) -> String {
            switch self {
            case .calm:     return NavLoc.alightCalm.resolved(lang)
            case .prepare:  return NavLoc.prepareToGetOff.resolved(lang)
            case .imminent: return NavLoc.nextStopGetOff.resolved(lang)
            case .now:      return NavLoc.getOffNow.resolved(lang)
            }
        }
    }

    // MARK: Setup bar

    /// `automatic`: 사용자가 누르지 않았는데 앱이 스스로 찾는 것. 그사이 출발역을 고르거나 출발했으면 바꾸지 않는다.
    private func detectCurrentStation(automatic: Bool = false) async {
        let before = fromStation
        isLocating = true
        locationError = nil
        let signpost = KoreaNaviSignpost.location.beginInterval("detectCurrentStation")
        defer {
            isLocating = false
            KoreaNaviSignpost.location.endInterval("detectCurrentStation", signpost)
        }
        do {
            let coord = try await withThrowingTaskGroup(of: CLLocationCoordinate2D.self) { group in
                group.addTask { try await self.locationService.requestOnce() }
                group.addTask {
                    try await Task.sleep(for: .seconds(8))
                    throw LocationService.LocationError.timeout
                }
                defer { group.cancelAll() }
                guard let first = try await group.next() else { throw LocationService.LocationError.timeout }
                return first
            }

            if let local = MetroLineData.nearestStation(
                latitude: coord.latitude,
                longitude: coord.longitude
            ) {
                if automatic, fromStation != before || journeyConfirmed { return }
                fromStation = local.name
                selectedJourneyIdx = 0
                return
            }

            KoreaNaviLog.location.notice("현재 위치 근처에 지원하는 역이 없습니다")
            locationError = NavLoc.locationErrorNoStation.resolved(displayLanguage)
        } catch let e as LocationService.LocationError {
            KoreaNaviLog.location.error("현재 역 찾기 실패: \(String(describing: e), privacy: .public)")
            locationError = e.message(displayLanguage)
        } catch {
            KoreaNaviLog.location.error("현재 역 찾기 실패: \(error.localizedDescription, privacy: .public)")
            locationError = NavLoc.locationErrorFetchFailed.resolved(displayLanguage)
        }
    }

    // MARK: - Journey confirmation

    @ViewBuilder
    private func confirmView(for j: TransferJourney) -> some View {
        if newDesign { signConfirmView(for: j) } else { journeyConfirmView(for: j) }
    }

    /// 지금 화면(새 디자인을 켜지 않았을 때)의 경로 확인.
    private func journeyConfirmView(for j: TransferJourney) -> some View {
        let toKo = toStation ?? ""

        return ScrollView {
            VStack(spacing: 20) {

                // ── Route summary card ────────────────────────────────
                // 펼친 화면에서는 결과 쪽 판에 같은 경로가 서므로 여기서는 그리지 않는다.
                if !fold.isUnfolded {
                    routeSummaryCard(for: j)
                }

                // 고를 길이 여럿이면 시간 · 환승을 견주어 고른다.
                routeChoicesView
                fareRow(for: j)

                // 밤에는 이 경로의 막차 (Pro, 1~9호선만).
                LastTrainCard(journey: j, lang: displayLanguage, unlocked: exitGuideUnlocked) {
                    paywallReason = "last_train"
                    showPaywall = true
                }

                // 내릴 역의 출구를 미리 본다 (Pro).
                exitGuideButton(toKo, tint: KoreaNaviTheme.accent)

                // 짐이 많으면 엘리베이터 가까운 칸 안내를 켠다 (Pro, 1~8호선).
                LuggageModeRow(lang: displayLanguage, unlocked: exitGuideUnlocked) {
                    paywallReason = "luggage"
                    showPaywall = true
                }

                // 목적지 다시 선택 — 캐리어 모드 아래, 출발하기(화면 최하단) 위.
                Button {
                    toStation = nil
                    selectedJourneyIdx = 0
                } label: {
                    Text(changeDestinationLabel)
                        .font(.body).fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(KoreaNaviTheme.accent.opacity(0.1))
                        .foregroundStyle(KoreaNaviTheme.accent)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
        .scrollIndicators(.hidden)
        // 우측 상단 카메라 — 출발하기 전에도 방향을 찍어 볼 수 있다.
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack {
                Spacer()
                cameraButton
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 2)
            .background(KoreaNaviTheme.background)
        }
        // 출발하기는 화면 최하단에 붙어 있다 (내용이 길어도 늘 그 자리).
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
                    journeyConfirmed = true
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "tram.fill")
                        .font(.body).fontWeight(.semibold)
                    Text(startJourneyLabel)
                        .font(.body).fontWeight(.bold)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(KoreaNaviTheme.accent)
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("journey.start")
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 12)
            .background(reduceTransparency ? AnyShapeStyle(KoreaNaviTheme.background) : AnyShapeStyle(.ultraThinMaterial))
        }
        .overlay(alignment: .trailing) { cameraEdgeSwipe }
    }

    // MARK: - 경로 고르기

    /// 길이 여럿이면 한 줄씩: 노선 · 가장 빠름/환승 적게/다른 길 · 약 N분 · 환승 수. 누르면 그 길로 안내한다.
    @ViewBuilder
    private var routeChoicesView: some View {
        let all = journeys
        if all.count > 1 {
            VStack(alignment: .leading, spacing: 8) {
                Text(NavLoc.routeChoices.resolved(displayLanguage))
                    .font(.headline)
                    .foregroundStyle(.secondary)
                ForEach(Array(all.enumerated()), id: \.element.id) { idx, j in
                    routeChoiceRow(j, label: routeChoiceLabel(j, in: all), selected: idx == selectedJourneyIdx) {
                        withAnimation(.snappy) { selectedJourneyIdx = idx }
                    }
                }
            }
            .accessibilityIdentifier("journey.choices")
        }
    }

    /// 고른 길의 교통카드 요금 (Pro). 규칙을 아는 수도권 길에만 선다.
    @ViewBuilder
    private func fareRow(for j: TransferJourney) -> some View {
        if let won = TransitFare.won(for: j, among: journeys) {
            if exitGuideUnlocked {
                Label(NavLoc.fareEstimate.fill(displayLanguage, won.formatted(.number.locale(Locale(identifier: "en_US")))),
                      systemImage: "wonsign.circle.fill")
                    .font(.body).fontWeight(.semibold)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .accessibilityIdentifier("journey.fare")
            } else {
                Button {
                    paywallReason = "fare"
                    showPaywall = true
                } label: {
                    HStack {
                        Label(NavLoc.fareSee.resolved(displayLanguage), systemImage: "wonsign.circle")
                        Spacer(minLength: 0)
                        Image(systemName: "lock.fill").accessibilityHidden(true)
                    }
                    .font(.body).fontWeight(.semibold)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("journey.fare.locked")
            }
        }
    }

    private func routeChoiceLabel(_ j: TransferJourney, in all: [TransferJourney]) -> String {
        guard let first = all.first, j.id != first.id else { return NavLoc.routeFastest.resolved(displayLanguage) }
        return j.transferCount < first.transferCount
            ? NavLoc.routeFewerTransfers.resolved(displayLanguage)
            : NavLoc.routeOther.resolved(displayLanguage)
    }

    private func routeChoiceRow(_ j: TransferJourney, label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        let minutes = NavLoc.routeMinutes.fill(displayLanguage, "\(j.estimatedMinutes)")
        let detail = "\(minutes) · \(transferSummary(j.transferCount))"
        let lines = j.segments.map(\.line.number)
        return Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(label).font(.body).fontWeight(.bold)
                        Text(minutes).font(.body).fontWeight(.semibold).monospacedDigit()
                    }
                    BadgeFlowLayout(spacing: 4) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, num in
                            Text(MetroLineData.lineBadgeText(num))
                                .font(.body).fontWeight(.black)
                                .foregroundStyle(.white)
                                .fixedSize()
                                .padding(.horizontal, 6)
                                .frame(minWidth: 32, minHeight: 28)
                                .background(MetroLineData.lineColor(num))
                                .clipShape(Capsule())
                        }
                    }
                    Text(transferSummary(j.transferCount))
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(selected ? KoreaNaviTheme.accent : Color.secondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.systemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(selected ? KoreaNaviTheme.accent : .clear, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label), \(detail), \(lines.map { MetroLineData.lineSpokenName($0, displayLanguage) }.joined(separator: ", "))")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    /// 출발 → 갈아타는 역 → 도착을 한 장에. 경로 확인 화면과 펼친 화면의 결과 쪽이 같이 쓴다.
    private func routeSummaryCard(for j: TransferJourney) -> some View {
        let fromKo = fromStation ?? ""
        let toKo   = toStation   ?? ""
        let fromDisplay = MetroLineData.displayBilingual(for: fromKo, language: displayLanguage)
        let toDisplay   = MetroLineData.displayBilingual(for: toKo,   language: displayLanguage)
        let fromRelevantLines = j.segments.isEmpty ? [] : [j.segments[0].line.number]
        let toRelevantLines   = j.segments.last.map { [$0.line.number] } ?? []

        return VStack(spacing: 0) {
            // Departure
            routeStationRow(display: fromDisplay, lines: fromRelevantLines)

            // Per-segment: connector rail then transfer station (except last)
            ForEach(j.segments.indices, id: \.self) { idx in
                let seg = j.segments[idx]
                routeSegmentRail(seg: seg)
                if idx < j.segments.count - 1, let xfrKo = seg.stations.last {
                    let xfrDisplay = MetroLineData.displayBilingual(for: xfrKo, language: displayLanguage)
                    let xfrLines   = [seg.line.number, j.segments[idx + 1].line.number]
                    routeStationRow(display: xfrDisplay, lines: xfrLines)
                }
            }

            // Destination
            routeStationRow(display: toDisplay, lines: toRelevantLines)
        }
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .shadow(color: .black.opacity(0.06), radius: 8, x: 0, y: 2)
    }

    // MARK: - 아이폰 듀오: 결과 쪽

    /// 펼친 화면의 결과 쪽 판. 경로가 있으면 그 경로(타는 중에도 어디로 가는지 늘 보인다),
    /// 아직 없으면 역 지도. 지도에서 고른 역은 출발역이 없으면 출발역, 있으면 도착역이 된다.
    @ViewBuilder
    private var foldResultPane: some View {
        if let j = journey {
            ScrollView {
                routeSummaryCard(for: j)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 24)
            }
            .scrollIndicators(.hidden)
            .background(KoreaNaviTheme.background)
        } else {
            NavigationStack {
                StationMapPicker(excluding: fromStation, lang: displayLanguage,
                                 category: foldMapCategory) { picked in
                    if fromStation == nil {
                        fromStation = picked
                    } else {
                        toStation = picked
                    }
                    selectedJourneyIdx = 0
                }
            }
        }
    }

    /// 지도는 출발역이 있는 권역에서 시작한다.
    private var foldMapCategory: MetroCategory {
        let line = fromStation.flatMap { MetroLineData.linesContaining($0).first }
        return MetroLineData.seoulLines.first { $0.number == line }?.category ?? .seoulGyeonggi
    }

    private func routeStationRow(display: String, lines: [Int]) -> some View {
        HStack(alignment: .center, spacing: 14) {
            // Line badges — fixed-size circles
            HStack(spacing: 5) {
                ForEach(lines.prefix(3), id: \.self) { num in
                    Text(MetroLineData.lineBadgeText(num))
                        .font(.callout).fontWeight(.black)
                        .foregroundStyle(.white)
                        .minimumScaleFactor(0.45)
                        .lineLimit(1)
                        .frame(width: 36, height: 36)
                        .background(MetroLineData.lineColor(num))
                        .clipShape(Circle())
                        .accessibilityLabel(MetroLineData.lineSpokenName(num, displayLanguage))
                }
            }
            .frame(minWidth: 40)
            // display 가 이미 "한글 (번역)" 이라 한글 이름을 아래에 또 적지 않는다.
            Text(display)
                .font(.title2).fontWeight(.black)
                .foregroundStyle(KoreaNaviTheme.labelPrimary)
                .lineLimit(2)
            Spacer()
        }
        .padding(.horizontal, 18).padding(.vertical, 16)
    }

    private func routeSegmentRail(seg: JourneySegment) -> some View {
        HStack(spacing: 0) {
            seg.line.color.opacity(0.5)
                .frame(width: 3)
                .padding(.leading, 35)
            Text(verbatim: NavLoc.stopsRemaining(seg.stopCount, displayLanguage))
                .font(.body).fontWeight(.semibold)
                .foregroundStyle(KoreaNaviTheme.labelSecondary)
                .padding(.leading, 10)
            Spacer()
        }
        .frame(height: 32)
    }

    private var transferLabel: String {
        NavLoc.transferLabel.resolved(displayLanguage)
    }

    private func summaryChip(icon: String, label: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.caption).fontWeight(.semibold)
                .foregroundStyle(KoreaNaviTheme.accent)
            Text(label)
                .font(.callout).fontWeight(.semibold)
                .foregroundStyle(KoreaNaviTheme.labelPrimary)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(KoreaNaviTheme.accent.opacity(0.08))
        .clipShape(Capsule())
    }

    private var departureLabel: String {
        NavLoc.departureLabel.resolved(displayLanguage)
    }

    private var arrivalLabel: String {
        NavLoc.arrivalLabel.resolved(displayLanguage)
    }


    private func transferSummary(_ count: Int) -> String {
        count == 0 ? NavLoc.noTransfer.resolved(displayLanguage) : NavLoc.transfers(count, displayLanguage)
    }

    private var startJourneyLabel: String {
        NavLoc.startJourney.resolved(displayLanguage)
    }

    private var changeDestinationLabel: String {
        NavLoc.changeDestination.resolved(displayLanguage)
    }

    private var noRouteView: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "exclamationmark.triangle")
                .font(.largeTitle)
                .foregroundStyle(KoreaNaviTheme.labelSecondary.opacity(0.25))
            VStack(spacing: 4) {
                Text(NavLoc.noRouteFound.resolved(displayLanguage))
                    .font(.body).fontWeight(.semibold)
                    .foregroundStyle(KoreaNaviTheme.labelSecondary)
                Text(NavLoc.noRouteHint.resolved(displayLanguage))
                    .font(.body)
                    .foregroundStyle(KoreaNaviTheme.labelSecondary.opacity(0.6))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
            Button {
                toStation = nil
                selectedJourneyIdx = 0
            } label: {
                Text(NavLoc.pickAnotherDestination.resolved(displayLanguage))
                    .font(.body).fontWeight(.semibold)
                    .foregroundStyle(KoreaNaviTheme.onAccent)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(KoreaNaviTheme.accent)
                    .clipShape(Capsule())
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - 새 짜임: 표지판
//
// 설정 ▸ 앞으로 만들 기능 ▸ 새 디자인(`design.new`)을 켰을 때의 화면.
// 승강장 방면 표지판과 열차 안 노선 안내에서 짜임을 가져왔다: 노선 색 띠 아래 답 하나를 가장 크게
// (타기 전에는 어느 방면, 탄 뒤에는 몇 정거장), 그 밖은 작은 줄로. 그림 조각은 KoreaNaviSignViews.swift.
// 판단 · 상태 · 센서는 옛 짜임과 같은 것을 쓴다 — 여기는 놓는 자리만 다르다.

extension SubwayNavigatorView {

    // MARK: 밀어서 타기 막대의 글자색

    /// 새 짜임은 노선 색 글자를 쓰지 않는다(밝은 노선 색은 읽히지 않는다).
    private func sliderInk(_ seg: JourneySegment) -> Color {
        newDesign ? KoreaNaviTheme.labelPrimary : seg.line.color
    }

    private func sliderThumbInk(_ seg: JourneySegment) -> Color {
        newDesign ? seg.line.color.signInk : .white
    }

    // MARK: 내비게이션 바

    private var signCameraButton: some View {
        Button { openDirectionCamera() } label: {
            Image(systemName: "camera.viewfinder")
        }
        .accessibilityLabel(NavLoc.scanDirectionButton.resolved(displayLanguage))
        .accessibilityInputLabels([Text(NavLoc.scanDirectionButton.resolved(displayLanguage))])
        .accessibilityIdentifier("camera.open")
    }

    /// 바 가운데의 경로명 "홍대입구 → 명동".
    private func signRouteTitle(for j: TransferJourney) -> some View {
        let name = { (ko: String) in MetroLineData.displayName(for: ko, language: displayLanguage) }
        let from = name(j.segments.first?.stations.first ?? fromStation ?? "")
        let to = name(j.segments.last?.stations.last ?? toStation ?? "")
        return HStack(spacing: 6) {
            Text(from).lineLimit(1)
            Image(systemName: "arrow.forward")
                .font(.footnote.weight(.bold))
                .foregroundStyle(KoreaNaviTheme.labelSecondary)
            Text(to).lineLimit(1)
        }
        .font(.headline)
        .foregroundStyle(KoreaNaviTheme.labelPrimary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(from) → \(to)")
        .accessibilityAddTraits(.isHeader)
    }

    // MARK: 첫 화면

    /// 출발 · 도착 두 줄과 최근 도착역. 언어 · 설정은 바 오른쪽 단추 하나.
    private var signHomeBody: some View {
        let recents = recentDestinations
        return List {
            Section {
                signStationButton(ko: fromStation,
                                  placeholder: isLocating ? locatingLabel : departurePlaceholderLabel,
                                  isBusy: isLocating, id: "card.departure",
                                  inputLabel: NavLoc.currentStationTitle.resolved(displayLanguage)) {
                    showFromPicker = true
                }
            } header: {
                Text(departureLabel)
            }
            Section {
                signStationButton(ko: toStation,
                                  placeholder: NavLoc.whereToGo.resolved(displayLanguage),
                                  isBusy: false, id: "card.destination",
                                  inputLabel: NavLoc.destinationTitle.resolved(displayLanguage)) {
                    showToPicker = true
                }
                .accessibilityHint(NavLoc.tapStationForRoute.resolved(displayLanguage))
            } header: {
                Text(arrivalLabel)
            }
            if !recents.isEmpty {
                Section {
                    ForEach(recents, id: \.self) { ko in
                        Button {
                            selectedJourneyIdx = 0
                            toStation = ko
                        } label: {
                            HStack(spacing: 10) {
                                Circle()
                                    .fill(MetroLineData.linesContaining(ko).first.map { MetroLineData.lineColor($0) }
                                          ?? KoreaNaviTheme.labelSecondary)
                                    .frame(width: 10, height: 10)
                                    .accessibilityHidden(true)
                                Text(MetroLineData.displayName(for: ko, language: displayLanguage))
                                    .font(.body)
                                    .foregroundStyle(KoreaNaviTheme.labelPrimary)
                                Spacer(minLength: 0)
                            }
                            .frame(minHeight: 32)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("chip.recent")
                    }
                } header: {
                    Text(NavLoc.recentDestinations.resolved(displayLanguage))
                }
            }
        }
        .listStyle(.plain)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showLanguagePicker = true } label: {
                    Image(systemName: "globe")
                }
                .accessibilityLabel(NavLoc.changeLanguageAction.resolved(displayLanguage))
                .accessibilityInputLabels([Text(NavLoc.changeLanguageAction.resolved(displayLanguage))])
                .accessibilityIdentifier("settings.open")
            }
        }
    }

    private func signStationButton(ko: String?, placeholder: String, isBusy: Bool, id: String,
                                   inputLabel: String, action: @escaping () -> Void) -> some View {
        let lines = ko.map { MetroLineData.linesContaining($0) } ?? []
        return Button(action: action) {
            SignStationRow(
                name: ko.map { MetroLineData.displayBilingual(for: $0, language: displayLanguage) },
                placeholder: placeholder,
                lines: lines.map {
                    (badge: MetroLineData.lineBadgeText($0), color: MetroLineData.lineColor($0),
                     spoken: MetroLineData.lineSpokenName($0, displayLanguage))
                },
                isBusy: isBusy)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
        .accessibilityInputLabels([Text(inputLabel), Text(placeholder)])
        // 사용법 안내가 가르친 대로, 역 줄을 길게 눌러도 언어를 바꾼다.
        .highPriorityGesture(
            LongPressGesture(minimumDuration: 0.6).onEnded { _ in
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                showLanguagePicker = true
                Task { await LanguageLongPressTip.didLongPress.donate() }
            }
        )
    }

    // MARK: 경로 확인

    /// 세로 노선 한 줄 + 고를 것 두 줄 + 출발하기. 목적지 다시 선택은 바 왼쪽의 뒤로 가기가 맡는다.
    private func signConfirmView(for j: TransferJourney) -> some View {
        let name = { (ko: String) in MetroLineData.displayBilingual(for: ko, language: displayLanguage) }
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                // 밤에는 이 경로의 막차 (Pro, 1~9호선만).
                LastTrainCard(journey: j, lang: displayLanguage, unlocked: exitGuideUnlocked) {
                    paywallReason = "last_train"
                    showPaywall = true
                }
                // 펼친 화면에서는 결과 쪽 판에 같은 경로가 서므로 여기서는 그리지 않는다.
                if !fold.isUnfolded {
                    SignRouteList(
                        origin: name(fromStation ?? ""),
                        legs: j.segments.enumerated().map { idx, seg in
                            SignRouteList.Leg(id: idx, color: seg.line.color, badge: seg.line.badgeText,
                                              lineName: seg.line.localizedName(displayLanguage),
                                              stops: NavLoc.stopsRemaining(seg.stopCount, displayLanguage),
                                              alight: name(seg.stations.last ?? ""))
                        },
                        transferLabel: transferLabel)
                }
                routeChoicesView
                fareRow(for: j)
                VStack(spacing: 0) {
                    exitGuideButton(toStation ?? "", tint: KoreaNaviTheme.accent, flat: true)
                    LuggageModeRow(lang: displayLanguage, unlocked: exitGuideUnlocked, flat: true) {
                        paywallReason = "luggage"
                        showPaywall = true
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
        .scrollIndicators(.hidden)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    toStation = nil
                    selectedJourneyIdx = 0
                } label: {
                    Image(systemName: "chevron.backward")
                }
                .accessibilityLabel(changeDestinationLabel)
                .accessibilityInputLabels([Text(changeDestinationLabel)])
                .accessibilityIdentifier("journey.back")
            }
            ToolbarItem(placement: .topBarTrailing) { signCameraButton }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
                    journeyConfirmed = true
                }
            } label: {
                Label(startJourneyLabel, systemImage: "tram.fill")
                    .font(.body.weight(.bold))
                    .foregroundStyle(KoreaNaviTheme.onAccent)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(KoreaNaviTheme.accent)
            .accessibilityIdentifier("journey.start")
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 12)
            .background(KoreaNaviTheme.background)
        }
        .overlay(alignment: .trailing) { cameraEdgeSwipe }
    }

    // MARK: 표지판 (한 번 타는 열차)

    /// 노선 색 띠 + 답. 타기 전에는 방면, 탄 뒤에는 남은 정거장.
    private func signRideBlock(seg: JourneySegment, segIdx: Int, j: TransferJourney) -> some View {
        let displayedTerminus = terminiOverride[segIdx] ?? seg.terminus
        let isBoarded = boardedSegmentIdx == segIdx
        return VStack(spacing: 14) {
            VStack(spacing: 0) {
                // 띠의 "4호선 오이도행" 은 열차 · 전광판의 행선지와 맞춰 보는 글자다.
                SignBand(color: seg.line.color, badge: seg.line.badgeText,
                         title: lineDirectionLabel(seg: seg, terminus: displayedTerminus),
                         lineName: seg.line.localizedName(displayLanguage))
                Group {
                    if isBoarded, let bt = boardedAt {
                        inTransitSection(seg: seg, boardedAt: bt)
                    } else {
                        signBoarding(seg: seg, displayedTerminus: displayedTerminus)
                    }
                }
                .padding(16)
            }
            .signPlate()

            // 갈아타는 여정에서만 — 몇 번째 열차인지.
            if j.segments.count > 1 {
                pageDotsIndicator(count: j.segments.count + 1, current: segIdx, journey: j)
                    .frame(maxWidth: .infinity)
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.88), value: isBoarded)
        // 좌우 스와이프(뒤 구간 미리 보기)는 표지판 위에서만 듣는다.
        .contentShape(Rectangle())
        .simultaneousGesture(pageSwipeGesture(in: j))
    }

    /// 타기 전: 어느 방면 열차인가(가장 크게), 다음 역, 내릴 역과 정거장 수.
    private func signBoarding(seg: JourneySegment, displayedTerminus: String) -> some View {
        let lang = displayLanguage
        let nextKo: String? = seg.stations.count > 1 ? seg.stations[1] : nil
        let alightKo = seg.stations.last ?? displayedTerminus
        let alightDisplay = MetroLineData.displayName(for: alightKo, language: lang)
        return VStack(alignment: .leading, spacing: 12) {
            Text(signDirection(seg: seg, displayedTerminus: displayedTerminus, alightKo: alightKo))
                .font(.system(size: min(signHeroSize, 68), weight: .black))
                .foregroundStyle(KoreaNaviTheme.labelPrimary)
                .lineLimit(3)
                .minimumScaleFactor(0.5)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)

            if let nk = nextKo {
                let nextDisplay = MetroLineData.displayName(for: nk, language: lang)
                Divider()
                // 한글이 주인공(전광판에 뜨는 글자), 읽는 법은 그 아래.
                SignRow(label: NavLoc.nextStationShort.resolved(lang), value: nk,
                        reading: showsReading(ko: nk, display: nextDisplay) ? nextDisplay : nil)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(a11yNextStop(currentKo: seg.stations.first ?? "", nextKo: nk))
                    .popoverTip(NextStopVerifyTip(lang: lang), arrowEdge: .top)
            }

            Divider()
            SignRow(label: NavLoc.alightCalm.resolved(lang), value: alightKo,
                    reading: showsReading(ko: alightKo, display: alightDisplay) ? alightDisplay : nil,
                    trailing: NavLoc.stopsRemaining(seg.stopCount, lang))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(a11yStopsToAlight(alightKo: alightKo, stops: seg.stopCount, mins: nil))

            // 캐리어 모드: 내릴 역 엘리베이터와 가까운 문.
            LuggageHintCard(seg: seg, lang: lang, unlocked: exitGuideUnlocked, flat: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 표지판의 큰 글자 — 순환선은 앞쪽 큰 역들("시청 · 왕십리 방향"), 그 밖은 내릴 역 방면.
    private func signDirection(seg: JourneySegment, displayedTerminus: String, alightKo: String) -> String {
        guard displayedTerminus == "내선순환" || displayedTerminus == "외선순환" else {
            return towardDirectionLabel(alightKo)
        }
        let landmarks = MetroLineData.aheadLandmarks(from: seg.stations.first ?? "", toward: displayedTerminus,
                                                     lineNumber: seg.line.number)
        guard !landmarks.isEmpty else { return directionLabel(terminus: displayedTerminus) }
        let names = landmarks.map { MetroLineData.displayName(for: $0, language: displayLanguage) }
        return NavLoc.landmarksDirection.fill(displayLanguage, names.joined(separator: " · "))
    }

    /// 탄 뒤: 몇 정거장 남았나(가장 크게), 내릴 역, 열차 안 노선 안내.
    private func signInTransit(seg: JourneySegment, currentIdx: Int, stopsRemaining: Int,
                               minsRemaining: Int) -> some View {
        let lang = displayLanguage
        let currentKo = seg.stations[currentIdx]
        let nextKo: String? = currentIdx + 1 < seg.stations.count ? seg.stations[currentIdx + 1] : nil
        let alightKo = seg.stations.last ?? ""
        let alightDisplay = MetroLineData.displayName(for: alightKo, language: lang)
        let level = AlightWarningLevel.from(stopsRemaining: stopsRemaining)
        return VStack(alignment: .leading, spacing: 14) {
            SignStopsHero(count: stopsRemaining,
                          unit: NavLoc.stopsUnitWord(stopsRemaining, lang),
                          eta: minsRemaining == 0 ? NavLoc.arrivingSoon.resolved(lang)
                                                  : NavLoc.aboutMinutes(minsRemaining, lang),
                          nowText: NavLoc.getOffNow.resolved(lang))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(a11yStopsToAlight(alightKo: alightKo, stops: stopsRemaining, mins: minsRemaining))

            VStack(alignment: .leading, spacing: 2) {
                // 가까워지면 이름표가 "곧 내릴 준비하세요" · "한 정거장 더 가세요" 로 바뀐다.
                if level == .prepare || level == .imminent {
                    Label(level.headline(lang: lang), systemImage: level.icon)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(level.accent)
                } else {
                    Text(NavLoc.alightCalm.resolved(lang))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(KoreaNaviTheme.labelSecondary)
                }
                Text(alightKo)
                    .font(.largeTitle).fontWeight(.black)
                    .foregroundStyle(KoreaNaviTheme.labelPrimary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                if showsReading(ko: alightKo, display: alightDisplay) {
                    Text(alightDisplay)
                        .font(.title3).fontWeight(.semibold)
                        .foregroundStyle(KoreaNaviTheme.labelSecondary)
                }
                // 마지막 한두 정거장: 위치가 확인됐는지 밝힌다 — 어림만으로 "내리세요" 하지 않는다.
                if level == .imminent || level == .now {
                    signAlightCheck(confirmed: positionTracker.isCurrentStationConfirmed)
                        .padding(.top, 4)
                }
            }
            .modifier(ShakeEffect(animatableData: CGFloat(alightShakeCount)))
            .accessibilityElement(children: .combine)

            Divider()

            // 열차 안 노선 안내. 누르면 지금 위치를 고친다.
            Button { showPositionCorrection = true } label: {
                SignRouteStrip(
                    nodes: SignRouteStrip.nodes(
                        stations: seg.stations,
                        names: seg.stations.map { MetroLineData.displayName(for: $0, language: lang) },
                        currentIndex: currentIdx),
                    color: seg.line.color)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(a11yNearCurrent(currentKo: currentKo, nextKo: nextKo))
            .accessibilityHint(NavLoc.correctPosition.resolved(lang))
            .accessibilityAddTraits(.isButton)

            signRideNotes
            if !guidedRide { basicRideBanner }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func signAlightCheck(confirmed: Bool) -> some View {
        if confirmed {
            Label(NavLoc.alightPositionConfirmed.resolved(displayLanguage), systemImage: "checkmark.seal.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(KoreaNaviTheme.go)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Label(NavLoc.verifyStationNameAlight.resolved(displayLanguage),
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(KoreaNaviTheme.warn)
                Text(NavLoc.alightPositionUnconfirmed.resolved(displayLanguage))
                    .font(.caption)
                    .foregroundStyle(KoreaNaviTheme.labelSecondary)
            }
        }
    }

    /// 탑승 중 표지판 아래의 작은 줄들: 내리실 문, 안내방송 확인, 다음 역 접근, 위치 고치기.
    private var signRideNotes: some View {
        let lang = displayLanguage
        return VStack(alignment: .leading, spacing: 6) {
            if let side = announcer.doorSide {
                let isRight = side == .right
                Label((isRight ? NavLoc.doorOpensRight : NavLoc.doorOpensLeft).resolved(lang),
                      systemImage: isRight ? "arrow.right.to.line" : "arrow.left.to.line")
                    .font(.headline)
                    .foregroundStyle(KoreaNaviTheme.labelPrimary)
            }
            if positionTracker.source == .announcement {
                Label(NavLoc.heardFromAnnouncement.resolved(lang), systemImage: "waveform.and.mic")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(KoreaNaviTheme.labelSecondary)
            }
            if positionTracker.arrivingAtNext {
                Label(NavLoc.approachingNext.resolved(lang), systemImage: "dot.radiowaves.up.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(KoreaNaviTheme.jaju)
            }
            // 위치가 흐릴 때는 같은 줄이 황토색 물음으로 바뀐다.
            Button { showPositionCorrection = true } label: {
                Label((uncertainVisible ? NavLoc.positionUncertain : NavLoc.correctPosition).resolved(lang),
                      systemImage: uncertainVisible ? "exclamationmark.triangle.fill" : "mappin.and.ellipse")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(uncertainVisible ? KoreaNaviTheme.warn : KoreaNaviTheme.accentText)
                    .frame(minHeight: 32, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)   // 같은 일을 위의 노선 안내가 맡는다
        }
    }

    // MARK: 도착

    private func signFinishedBlock(j: TransferJourney) -> some View {
        let lang = displayLanguage
        let destKo = j.segments.last?.stations.last ?? ""
        let line = j.segments.last?.line
        return VStack(spacing: 0) {
            SignBand(color: line?.color ?? KoreaNaviTheme.go, badge: line?.badgeText ?? "",
                     title: NavLoc.arrived.resolved(lang), lineName: line?.localizedName(lang) ?? "")
            VStack(alignment: .leading, spacing: 0) {
                // 길게 눌러 복사 — 택시 · 지도 앱에 역 이름을 붙여 넣을 때.
                Text(MetroLineData.displayBilingual(for: destKo, language: lang))
                    .font(.system(size: min(signHeroSize, 68), weight: .black))
                    .foregroundStyle(KoreaNaviTheme.labelPrimary)
                    .lineLimit(3)
                    .minimumScaleFactor(0.5)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .padding(.bottom, 12)

                exitGuideButton(destKo, tint: KoreaNaviTheme.accent, flat: true)

                Divider()
                Button {
                    withAnimation(.easeInOut(duration: 0.3)) { resetJourney() }
                } label: {
                    Label(NavLoc.startOver.resolved(lang), systemImage: "arrow.counterclockwise")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(KoreaNaviTheme.accentText)
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityInputLabels([Text(NavLoc.startOver.resolved(lang))])
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 4)
        }
        .signPlate()
    }
}

// MARK: - Station Search Sheet

struct StationSearchSheet: View {
    let title: String
    let excluding: String?
    let displayLanguage: StationLanguage
    /// When true, a GPS-based "nearby stations" section is shown at the top
    /// (used for the departure picker).
    var showNearby: Bool = false
    let onSelect: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @State private var query = ""
    @State private var showMap = false
    @State private var selectedLineNumber: Int? = nil
    @State private var nearby: [String] = []
    @State private var isLocatingNearby = false
    private let locationService = LocationService()

    /// Persisted region category (서울/경기·인천·부산·대구·광주·대전).
    /// Once chosen it sticks across launches.
    @AppStorage("KoreaNavi.metroCategory") private var metroCategoryRaw: String
        = MetroCategory.seoulGyeonggi.rawValue

    private var selectedCategory: MetroCategory {
        MetroCategory(rawValue: metroCategoryRaw) ?? .seoulGyeonggi
    }

    /// Lines belonging to the selected region category.
    private var allLines: [SeoulMetroLineInfo] {
        MetroLineData.seoulLines.filter { $0.category == selectedCategory }
    }

    /// Deduped station names across the selected category's lines.
    private var categoryStations: [String] {
        var seen = Set<String>()
        var out: [String] = []
        for line in allLines {
            for route in line.routes {
                for s in route.stations where seen.insert(s).inserted {
                    out.append(s)
                }
            }
        }
        return out
    }

    // Stations on the selected line, sorted in the display language's natural
    // order (한글 가나다 / 五十音 / A-Z / 中文). Deduped across line branches.
    private var stationsOnSelectedLine: [String] {
        guard let num = selectedLineNumber,
              let line = allLines.first(where: { $0.number == num }) else { return [] }
        var seen = Set<String>()
        var out: [String] = []
        for route in line.routes {
            for s in route.stations where seen.insert(s).inserted {
                out.append(s)
            }
        }
        return out.sorted { a, b in
            MetroLineData.sortKey(for: a, language: displayLanguage)
                < MetroLineData.sortKey(for: b, language: displayLanguage)
        }
    }

    private var filtered: [String] {
        let q = query.trimmingCharacters(in: .whitespaces)
        // Browsing shows the selected category only; a non-empty search
        // sweeps the whole country so cross-network picks stay possible.
        let base = (selectedLineNumber == nil
                    ? (q.isEmpty ? categoryStations : MetroLineData.allStationNames)
                        .sorted { MetroLineData.sortKey(for: $0, language: displayLanguage)
                                < MetroLineData.sortKey(for: $1, language: displayLanguage) }
                    : stationsOnSelectedLine)
            .filter { $0 != excluding }
        guard !q.isEmpty else { return base }
        // 잘 맞는 역이 위로 온다 (같은 점수끼리는 위 정렬 그대로).
        return StationSearch.rank(base, query: q)
    }

    /// 검색어에 맞는 명소 (코엑스 → 삼성 · 봉은사). 검색할 때만.
    private var matchingAttractions: [Attraction] { KoreaNaviAttractions.search(query) }

    /// True when the list should be grouped under section headers — uses the
    /// display language's natural collation (한글 / 五十音 / A-Z). Chinese mode
    /// uses a flat sorted list since there's no clean single-letter system.
    private var shouldUseLanguageSections: Bool {
        MetroLineData.usesSections(for: displayLanguage)
            && query.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private var languageSections: [(key: String, stations: [String])] {
        var dict: [String: [String]] = [:]
        for s in filtered {
            let key = MetroLineData.sectionInitial(for: s, language: displayLanguage)
            dict[key, default: []].append(s)
        }
        return MetroLineData.sectionOrder(for: displayLanguage).compactMap { key in
            guard let arr = dict[key], !arr.isEmpty else { return nil }
            return (key, arr)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                categoryFilterBar
                lineFilterBar
                Divider()

                if filtered.isEmpty && matchingAttractions.isEmpty {
                    emptyState
                } else if shouldUseLanguageSections {
                    sectionedListView
                } else {
                    flatListView
                }
            }
            .searchable(text: $query, prompt: NavLoc.searchPrompt.resolved(displayLanguage))
            // 검색 키보드의 버튼은 '검색'. 결과가 하나뿐이거나 이름이 똑같은 역이 하나면 바로 그 역을 고른다.
            .submitLabel(.search)
            .onSubmit(of: .search) {
                if let only = StationSearch.confidentPick(filtered, query: query.trimmingCharacters(in: .whitespaces)) {
                    onSelect(only)
                    dismiss()
                } else if filtered.isEmpty, matchingAttractions.count == 1,
                          let best = matchingAttractions.first?.stations.first(where: { $0.station != excluding }) {
                    onSelect(best.station)
                    dismiss()
                }
            }
            // 목록을 끌어 내리면 키보드도 따라 내려가 결과를 가리지 않는다.
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: {
                        Label(NavLoc.done.resolved(displayLanguage), systemImage: "xmark")
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showMap = true
                    } label: {
                        Image(systemName: "map")
                    }
                    .accessibilityLabel(NavLoc.pickOnMap.resolved(displayLanguage))
                    .accessibilityIdentifier("search.map")
                }
            }
            .navigationDestination(isPresented: $showMap) {
                StationMapPicker(excluding: excluding, lang: displayLanguage, category: selectedCategory,
                                 startsAtUserLocation: showNearby) { onSelect($0); dismiss() }
            }
            .task {
                #if DEBUG
                // 스크린샷용: `-KoreaNaviShotQuery 코엑스`, `-KoreaNaviShotMap YES`.
                if let q = UserDefaults.standard.string(forKey: "KoreaNaviShotQuery") { query = q }
                if UserDefaults.standard.bool(forKey: "KoreaNaviShotMap") {
                    try? await Task.sleep(for: .milliseconds(600))   // after the sheet has settled
                    showMap = true
                }
                #endif
                if showNearby { await loadNearby() }
            }
        }
        .presentationDragIndicator(.visible)
    }

    // MARK: - Nearby (GPS) stations

    /// Show the GPS "nearby" section only on the unfiltered, unsearched list.
    private var showNearbySection: Bool {
        showNearby && !nearby.isEmpty
            && selectedLineNumber == nil
            && query.trimmingCharacters(in: .whitespaces).isEmpty
    }

    @ViewBuilder private var nearbySection: some View {
        Section {
            ForEach(nearby, id: \.self) { station in
                Button {
                    onSelect(station)
                    dismiss()
                } label: {
                    stationRow(station)
                }
                .buttonStyle(.plain)
            }
        } header: {
            HStack(spacing: 6) {
                Image(systemName: "location.fill")
                    .font(.footnote)
                    .foregroundStyle(KoreaNaviTheme.accent)
                Text(NavLoc.nearbyStations.resolved(displayLanguage))
                    .font(.body).fontWeight(.bold)
                    .foregroundStyle(KoreaNaviTheme.accent)
                Spacer()
            }
        }
    }

    private func loadNearby() async {
        guard nearby.isEmpty, !isLocatingNearby else { return }
        isLocatingNearby = true
        defer { isLocatingNearby = false }
        guard let coord = try? await locationService.requestOnce() else { return }
        nearby = MetroLineData
            .nearestStations(latitude: coord.latitude, longitude: coord.longitude)
            .map(\.name)
            .filter { $0 != excluding }
    }

    // MARK: - List bodies

    private var flatListView: some View {
        List {
            if showNearbySection { nearbySection }
            if !matchingAttractions.isEmpty {
                Section {
                    ForEach(matchingAttractions) { attraction in
                        AttractionCard(attraction: attraction, lang: displayLanguage, excluding: excluding) {
                            onSelect($0)
                            dismiss()
                        }
                        .listRowSeparator(.hidden)
                    }
                } header: {
                    Text(NavLoc.attractionsHeader.resolved(displayLanguage))
                        .font(.body).fontWeight(.bold)
                        .foregroundStyle(KoreaNaviTheme.accent)
                }
            }
            ForEach(filtered, id: \.self) { station in
                Button {
                    onSelect(station)
                    dismiss()
                } label: {
                    stationRow(station)
                }
                .buttonStyle(.plain)
            }
        }
        .listStyle(.plain)
    }

    private var sectionedListView: some View {
        let sections = languageSections
        return ScrollViewReader { proxy in
            ZStack(alignment: .trailing) {
                List {
                    if showNearbySection { nearbySection }
                    ForEach(sections, id: \.key) { group in
                        Section {
                            ForEach(group.stations, id: \.self) { station in
                                Button {
                                    onSelect(station)
                                    dismiss()
                                } label: {
                                    stationRow(station)
                                }
                                .buttonStyle(.plain)
                            }
                        } header: {
                            HStack(spacing: 8) {
                                Text(displayLanguage == .japanese ? group.key + "行" : group.key)
                                    .font(.body).fontWeight(.bold)
                                    .foregroundStyle(KoreaNaviTheme.accent)
                                Text(verbatim: "\(group.stations.count)")
                                    .font(.body).fontWeight(.semibold)
                                    .foregroundStyle(KoreaNaviTheme.labelSecondary)
                                Spacer()
                            }
                            .id(group.key)
                        }
                    }
                }
                .listStyle(.plain)

                kanaSideIndex(keys: sections.map(\.key), proxy: proxy)
            }
        }
    }

    private func kanaSideIndex(keys: [String], proxy: ScrollViewProxy) -> some View {
        VStack(spacing: 1) {
            ForEach(keys, id: \.self) { key in
                Button {
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo(key, anchor: .top)
                    }
                } label: {
                    Text(key)
                        .font(.body).fontWeight(.bold)
                        .foregroundStyle(KoreaNaviTheme.accent)
                        .frame(width: 22, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 2)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(.systemBackground).opacity(reduceTransparency ? 1 : 0.85))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(KoreaNaviTheme.separator, lineWidth: 0.5)
                )
        )
        .padding(.trailing, 4)
    }

    // MARK: - Region category filter

    private var categoryFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(MetroCategory.allCases, id: \.rawValue) { cat in
                    categoryChip(cat)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 2)
        }
        .background(Color(.systemBackground))
    }

    private func categoryChip(_ cat: MetroCategory) -> some View {
        let isSelected = (cat == selectedCategory)
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                metroCategoryRaw = cat.rawValue    // @AppStorage → persisted
                selectedLineNumber = nil
            }
        } label: {
            Text(cat.displayName(displayLanguage))
                .font(.subheadline).fontWeight(isSelected ? .bold : .medium)
                .foregroundStyle(isSelected ? KoreaNaviTheme.onAccent : KoreaNaviTheme.labelSecondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(isSelected ? KoreaNaviTheme.accent : Color(.secondarySystemBackground))
                .clipShape(Capsule())
        }
    }

    // MARK: - Line filter

    private var lineFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                allChip
                ForEach(allLines, id: \.number) { line in
                    lineChip(line)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .background(Color(.systemBackground))
    }

    private var allChip: some View {
        let isSelected = (selectedLineNumber == nil)
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) { selectedLineNumber = nil }
        } label: {
            Text(NavLoc.allLines.resolved(displayLanguage))
                .font(.body).fontWeight(isSelected ? .bold : .medium)
                .foregroundStyle(isSelected ? .white : KoreaNaviTheme.labelSecondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(isSelected ? Color(.systemGray) : Color(.secondarySystemBackground))
                .clipShape(Capsule())
        }
    }

    private func lineChip(_ line: SeoulMetroLineInfo) -> some View {
        let isSelected = (selectedLineNumber == line.number)
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) { selectedLineNumber = line.number }
        } label: {
            HStack(spacing: 6) {
                Text(line.badgeText)
                    .font(.body).fontWeight(.black)
                    .foregroundStyle(isSelected ? line.color : .white)
                    .frame(minWidth: 20, minHeight: 20)
                    .padding(.horizontal, 4)
                    .background(isSelected ? Color.white : line.color)
                    .clipShape(Capsule())
                Text(line.localizedName(displayLanguage))
                    .font(.body).fontWeight(isSelected ? .bold : .medium)
                    .foregroundStyle(isSelected ? .white : line.color)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(isSelected ? line.color : line.color.opacity(0.12))
            .clipShape(Capsule())
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(line.localizedName(displayLanguage))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - Row

    private func stationRow(_ station: String) -> some View {
        let primary = MetroLineData.displayName(for: station, language: displayLanguage)
        let subtitle = MetroLineData.subtitle(for: station, language: displayLanguage)
        let romaji = displayLanguage.stationNames == .english
            ? nil
            : MetroLineData.displayName(for: station, language: .english)
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(primary)
                    .font(.body).fontWeight(.medium)
                    .foregroundStyle(KoreaNaviTheme.labelPrimary)
                HStack(spacing: 5) {
                    if let subtitle {
                        Text(subtitle)
                            .font(.body)
                            .foregroundStyle(KoreaNaviTheme.labelSecondary)
                    }
                    if let romaji, !romaji.isEmpty, subtitle != romaji {
                        Text(subtitle == nil ? romaji : "· \(romaji)")
                            .font(.body)
                            .foregroundStyle(colorSchemeContrast == .increased
                                             ? KoreaNaviTheme.labelSecondary : KoreaNaviTheme.labelTertiary)
                    }
                }
            }
            Spacer()
            HStack(spacing: 3) {
                ForEach(linesForStation(station), id: \.self) { num in
                    Text(MetroLineData.lineBadgeText(num))
                        .font(.caption).fontWeight(.bold)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .frame(minWidth: 20, minHeight: 18)
                        .background(MetroLineData.lineColor(num))
                        .clipShape(Capsule())
                        .accessibilityLabel(MetroLineData.lineSpokenName(num, displayLanguage))
                }
            }
        }
        .contentShape(Rectangle())
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label(NavLoc.noMatchingStation.resolved(displayLanguage), systemImage: "magnifyingglass")
        } description: {
            Text(NavLoc.noMatchingStationHint.resolved(displayLanguage))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("search.empty")
    }

    private func linesForStation(_ station: String) -> [Int] {
        var result: [Int] = []
        for line in MetroLineData.seoulLines {
            guard !result.contains(line.number) else { continue }
            if line.routes.contains(where: { $0.stations.contains(station) }) {
                result.append(line.number)
            }
        }
        return result
    }
}

#Preview {
    SubwayNavigatorView()
}

// MARK: - Language picker sheet

/// Bottom sheet for choosing display language. Reached by long-pressing the
/// station header (or the welcome title before a station is picked).
// MARK: - Position correction sheet

/// Lists every station in the current segment so the user can pick the one
/// they're actually at. Two hint sources surface as suggestion rows:
///   • GPS-based: nearest segment station to the device's current coordinates
///     (only useful above ground, but it's a free signal when available).
///   • Time-based: the existing schedule-derived estimate.
struct PositionCorrectionSheet: View {
    let seg: JourneySegment
    let displayLanguage: StationLanguage
    let estimatedStation: String
    let onPick: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var locationSuggestion: String? = nil
    @State private var isFetchingLocation = false
    private let locationService = LocationService()

    var body: some View {
        NavigationStack {
            List {
                // GPS-based suggestion (only if it resolved to a station inside
                // the current segment — otherwise we'd be misleading).
                if let gps = locationSuggestion, gps != estimatedStation {
                    Section {
                        suggestionRow(ko: gps, icon: "location.circle.fill", iconColor: .blue,
                                      caption: NavLoc.gpsSuggestion.resolved(displayLanguage))
                    }
                } else if isFetchingLocation {
                    Section {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text(NavLoc.searchingLocation.resolved(displayLanguage))
                                .font(.body)
                                .foregroundStyle(KoreaNaviTheme.labelSecondary)
                        }
                    }
                }

                Section {
                    ForEach(seg.stations, id: \.self) { ko in
                        let display = MetroLineData.displayName(for: ko, language: displayLanguage)
                        let isEstimate = (ko == estimatedStation)
                        let isGPS = (ko == locationSuggestion)
                        Button {
                            onPick(ko)
                            dismiss()
                        } label: {
                            HStack(alignment: .center, spacing: 12) {
                                Circle()
                                    .fill(seg.line.color)
                                    .frame(width: 14, height: 14)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(display)
                                        .font(.body).fontWeight(isEstimate || isGPS ? .bold : .regular)
                                        .foregroundStyle(KoreaNaviTheme.labelPrimary)
                                    if displayLanguage != .korean {
                                        Text(ko)
                                            .font(.body)
                                            .foregroundStyle(KoreaNaviTheme.labelSecondary)
                                    }
                                }
                                Spacer()
                                if isGPS {
                                    Image(systemName: "location.circle.fill")
                                        .font(.body)
                                        .foregroundStyle(.blue)
                                } else if isEstimate {
                                    Image(systemName: "clock.fill")
                                        .font(.body)
                                        .foregroundStyle(seg.line.color)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .foregroundStyle(KoreaNaviTheme.labelPrimary)
                    }
                } header: {
                    Text(NavLoc.pickCurrentStation.resolved(displayLanguage))
                }
            }
            .navigationTitle(NavLoc.correctPosition.resolved(displayLanguage))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: {
                        Label(NavLoc.done.resolved(displayLanguage), systemImage: "checkmark")
                    }
                }
            }
            .task { await tryLocate() }
        }
    }

    @ViewBuilder
    private func suggestionRow(ko: String, icon: String, iconColor: Color, caption: String) -> some View {
        let display = MetroLineData.displayName(for: ko, language: displayLanguage)
        Button {
            onPick(ko)
            dismiss()
        } label: {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundStyle(iconColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(caption)
                        .font(.body).fontWeight(.semibold)
                        .foregroundStyle(iconColor)
                    Text(display)
                        .font(.title3).fontWeight(.bold)
                        .foregroundStyle(KoreaNaviTheme.labelPrimary)
                    if displayLanguage != .korean {
                        Text(ko)
                            .font(.body)
                            .foregroundStyle(KoreaNaviTheme.labelSecondary)
                    }
                }
                Spacer()
                Image(systemName: "chevron.forward")
                    .font(.body)
                    .foregroundStyle(KoreaNaviTheme.labelTertiary)
            }
            .contentShape(Rectangle())
        }
        .foregroundStyle(KoreaNaviTheme.labelPrimary)
    }

    private func tryLocate() async {
        guard locationSuggestion == nil, !isFetchingLocation else { return }
        isFetchingLocation = true
        defer { isFetchingLocation = false }
        do {
            let coord = try await locationService.requestOnce()
            locationSuggestion = nearestStation(in: seg.stations, to: coord)
        } catch {
            // Underground / denied / unavailable — silently skip the suggestion.
            locationSuggestion = nil
        }
    }

    /// Nearest station from the candidate list to a coordinate, using an
    /// equirectangular approximation (good enough for ranking within Seoul).
    private func nearestStation(in candidates: [String], to coord: CLLocationCoordinate2D) -> String? {
        var bestKo: String? = nil
        var bestDist = Double.infinity
        let cosLat = cos(coord.latitude * .pi / 180)
        for ko in candidates {
            guard let c = MetroLineData.stationCoordinates[ko] else { continue }
            let dlat = c.lat - coord.latitude
            let dlng = (c.lng - coord.longitude) * cosLat
            let d = dlat * dlat + dlng * dlng
            if d < bestDist {
                bestDist = d
                bestKo = ko
            }
        }
        // Reject GPS hints that put us > ~3 km from any segment station —
        // most likely indoor noise rather than a real fix.
        let metersSquared = bestDist * 111_000 * 111_000
        guard metersSquared < 3_000 * 3_000 else { return nil }
        return bestKo
    }

}

struct LanguagePickerSheet: View {
    @Binding var languagePref: String
    @Environment(\.dismiss) private var dismiss
    @State private var showOnboarding = false
    @State private var showWhatsNew = false

    /// Language used to render this sheet's chrome (title, "Auto", Done button).
    /// Pinned to the user's resolved preference at sheet-open time so toggling
    /// a row instantly changes the visible labels.
    private var sheetLang: StationLanguage {
        guard !languagePref.isEmpty,
              let explicit = StationLanguage(rawValue: languagePref)
        else { return StationLanguage.resolveFromSystemLocale() }
        return explicit
    }

    var body: some View {
        NavigationStack {
            List {
                // 요금제와 응원: Pro, 개발자 응원하기, 선물
                KoreaNaviPlanSection(lang: sheetLang)

                Section {
                    Button {
                        languagePref = ""
                        dismiss()
                    } label: {
                        HStack {
                            Label(
                                "\(NavLoc.autoLabel.resolved(sheetLang)) (\(StationLanguage.resolveFromSystemLocale().displayName))",
                                systemImage: "sparkles"
                            )
                            Spacer()
                            if languagePref.isEmpty {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(KoreaNaviTheme.accent)
                            }
                        }
                    }
                    .foregroundStyle(KoreaNaviTheme.labelPrimary)
                }

                Section {
                    ForEach(StationLanguage.allCases, id: \.self) { lang in
                        Button {
                            languagePref = lang.rawValue
                            dismiss()
                        } label: {
                            HStack {
                                Text(lang.displayName)
                                Spacer()
                                if languagePref == lang.rawValue {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(KoreaNaviTheme.accent)
                                }
                            }
                        }
                        .foregroundStyle(KoreaNaviTheme.labelPrimary)
                    }
                }

                Section {
                    Button {
                        showOnboarding = true
                    } label: {
                        Label(NavLoc.onboardingReplay.resolved(sheetLang), systemImage: "questionmark.circle")
                    }
                    .foregroundStyle(KoreaNaviTheme.labelPrimary)
                    if !KoreaNaviWhatsNew.currentItems.isEmpty {
                        Button {
                            showWhatsNew = true
                        } label: {
                            Label(NavLoc.whatsNewTitle.resolved(sheetLang), systemImage: "sparkles.rectangle.stack")
                        }
                        .foregroundStyle(KoreaNaviTheme.labelPrimary)
                    }
                    NavigationLink(LeeoRoadmapText.entry) { RoadmapScreen() }
                }

                DeveloperContactSection(lang: sheetLang)

                // 같은 개발자의 다른 앱 — 지금 쓰는 앱이 등장하는 장면부터 보여 준다.
                Section {
                    LeeoFamilySettingsRow<KoreaNaviSpec>()
                }
            }
            .fullScreenCover(isPresented: $showOnboarding) {
                KoreaNaviOnboardingView(lang: sheetLang) { showOnboarding = false }
                    .foldConfined()
            }
            .sheet(isPresented: $showWhatsNew) {
                WhatsNewView(lang: sheetLang, items: KoreaNaviWhatsNew.currentItems)
            }
            .navigationTitle(NavLoc.languagePickerTitle.resolved(sheetLang))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: {
                        Label(NavLoc.done.resolved(sheetLang), systemImage: "checkmark")
                    }
                    .accessibilityInputLabels([Text(NavLoc.done.resolved(sheetLang))])
                }
            }
        }
    }
}

// MARK: - 개발자 문의
struct DeveloperContactSection: View {
    let lang: StationLanguage

    var body: some View {
        Section {
            // 의견 보내기 · 보낸 의견의 답장 · 리뷰 남기기 · 개인정보처리방침 · 앱 버전.
            LeeoSupportSection<KoreaNaviSpec>(showFamily: false)
            LeeoShareAppLink<KoreaNaviSpec>()
        } header: {
            Text(NavLoc.contactSectionTitle.resolved(lang))
        }
    }
}

// Horizontal shake — drives alightTargetCard warning animation.
private struct PressScaleButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.96

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.6), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, isPressed in
                if isPressed {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
            }
    }
}

private struct ShakeEffect: GeometryEffect {
    var amount: CGFloat = 7
    var shakesPerUnit: CGFloat = 3
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        .init(.init(translationX: amount * sin(animatableData * .pi * shakesPerUnit), y: 0))
    }
}


/// 노선 배지를 한 줄에 놓다가 넘치면 다음 줄로 넘긴다 (큰 글자에서 배지가 카드 밖으로 밀려 잘리지 않게).
private struct BadgeFlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: .unspecified)
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let added = rows[rows.count - 1].indices.isEmpty ? size.width : rows[rows.count - 1].width + spacing + size.width
            if added > width, !rows[rows.count - 1].indices.isEmpty {
                rows.append(Row(indices: [index], width: size.width, height: size.height))
            } else {
                rows[rows.count - 1].indices.append(index)
                rows[rows.count - 1].width = added
                rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
            }
        }
        return rows
    }
}

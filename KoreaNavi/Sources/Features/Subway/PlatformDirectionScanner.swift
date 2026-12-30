import SwiftUI
import LeeoKit
import TrainBoardKit
import AVFoundation
import Vision

// MARK: - Platform Direction Scanner
//
// At a station the rider faces two platforms/trains signed with different
// destinations — e.g. at 서울역 (Line 4): "진접·충무로" one way, "사당·오이도"
// the other. This view points the camera at a destination sign and tells the
// rider whether THAT sign is their direction, by reading it with on-device
// Vision OCR (Korean) and matching against the route's forward/backward markers.
// The text is split into board rows and judged by `TrainBoardJudge`, which also
// catches a train type (급행) that passes the rider's station.

// MARK: - 판정 재료

/// 열차 한 번(구간 하나)을 판정할 재료. 경로가 정해질 때 구간마다 하나씩 만들어 둔다.
struct DirectionScanTarget: Identifiable {
    let id: Int                  // 구간 번호
    let title: String            // "신분당선 신사행"
    let color: Color
    let judge: TrainBoardJudge
}

/// 여러 구간의 판정을 하나로 모은다 — 카메라는 어느 구간에 서 있는지 모른 채 열린다.
///
/// `verdicts` 는 먼저 볼 순서대로 온다(지금 보고 있는 구간, 그다음 구간들, 지나온 구간들).
/// 환승역처럼 한 번 찍은 것이 여러 구간에 걸리면:
///   1) 어느 구간이든 "타세요"가 있으면 그 구간 (여럿이면 앞 순서)
///   2) 없으면 "이 열차는 서지 않는다"
///   3) 없으면 "반대 방향"
///   4) 그것도 없으면 "둘 다 적혀 있다"
enum DirectionScanDecision {
    static func decide(_ verdicts: [(target: Int, verdict: TrainBoardJudge.Verdict?)])
        -> (target: Int, verdict: TrainBoardJudge.Verdict)? {
        func first(_ match: (TrainBoardJudge.Verdict) -> Bool) -> (target: Int, verdict: TrainBoardJudge.Verdict)? {
            for item in verdicts {
                if let v = item.verdict, match(v) { return (item.target, v) }
            }
            return nil
        }
        return first { if case .board = $0 { return true } else { return false } }
            ?? first { if case .skipsStop = $0 { return true } else { return false } }
            ?? first { if case .wrongDirection = $0 { return true } else { return false } }
            ?? first { $0 == .ambiguous }
    }

    /// 볼 순서: 지금 구간 → 뒤 구간들 → 지나온 구간들(가까운 것부터).
    static func order(count: Int, preferred: Int) -> [Int] {
        guard count > 0 else { return [] }
        let p = min(max(preferred, 0), count - 1)
        return Array(p..<count) + Array((0..<p).reversed())
    }
}

// MARK: - 급행 타도 되나

extension TrainBoardJudge {
    /// `judge(rows:)` 와 같은 판정에, 판정을 낸 줄에 적힌 열차 종류(급행)를 붙인다.
    ///
    /// 판정기는 급행이 내 역을 건너뛸 때만 따로 알려 준다(`.skipsStop`). 급행이 두 역에
    /// 다 서면 그냥 `.board` 라서, 급행을 봐도 되는 건지 탄 사람은 알 수 없었다.
    /// 그 줄에 급행이 적혀 있었으면 `serviceWord` 로 돌려줘 "급행도 서요"라고 말하게 한다.
    func judgeWithService(rows: [String]) -> (verdict: Verdict, serviceWord: String?)? {
        for row in rows {
            guard let v = judge(row: row) else { continue }
            guard case .board = v else { return (v, nil) }
            let norm = Self.normalize(row)
            let word = services.flatMap(\.signWords)
                .filter { norm.contains(Self.normalize($0)) }
                .max { $0.count < $1.count }
            return (v, word)
        }
        return nil
    }
}

// MARK: - 촬영 화면 (독립된 전체 화면)
//
// 경로 화면 · 노선 화면 어디서든 열린다. 좌상단 X 로 닫으면 열었던 화면으로 돌아간다.
// 행선지를 비추면 경로의 모든 구간에서 찾아 초록(타세요) / 빨강(반대 방향 · 서지 않는 열차)으로 답한다.
struct DirectionCameraScreen: View {
    let targets: [DirectionScanTarget]
    /// 먼저 볼 구간 (연 화면이 보여 주던 구간).
    let preferred: Int
    let displayLanguage: StationLanguage

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @StateObject private var cam = DirectionCameraModel()
    /// 핀치를 시작할 때의 배율.
    @State private var pinchBase: CGFloat?

    var body: some View {
        ZStack {
            CameraPreview(session: cam.session)
                .ignoresSafeArea()
                .gesture(
                    MagnifyGesture()
                        .onChanged { value in
                            if pinchBase == nil { pinchBase = cam.zoom }
                            cam.setZoom((pinchBase ?? 1) * value.magnification)
                        }
                        .onEnded { _ in pinchBase = nil }
                )

            // 위아래 글자가 읽히게 어둡게.
            LinearGradient(colors: [.black.opacity(0.6), .clear, .black.opacity(0.7)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            // 화면 테두리 — 초록 = 맞는 방향, 빨강 = 아니다.
            if let c = borderColor {
                Rectangle()
                    .strokeBorder(c, lineWidth: 16)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .shadow(color: c.opacity(0.7), radius: 12)
                    .transition(.opacity)
            }

            VStack(spacing: 0) {
                header
                Spacer()
                if cam.verdict != .denied {
                    zoomControl
                        .padding(.bottom, 14)
                }
                verdictCard
                    // 반대 방향 · 서지 않는 열차로 바뀌면 카드가 살짝 흔들린다.
                    .leeoShake(trigger: cam.verdict, when: cam.verdict == .wrong || cam.verdict == .skips)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 40)
            }
        }
        .background(Color.black.ignoresSafeArea())
        .animation(.easeOut(duration: 0.2), value: cam.verdict)
        .task {
            cam.configure(targets: targets, preferred: preferred)
            await cam.start()
        }
        .onDisappear { cam.stop() }
    }

    private var borderColor: Color? {
        switch cam.verdict {
        case .correct: return .green
        case .wrong, .skips: return .red
        default:       return nil
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.title3).fontWeight(.bold)
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(.black.opacity(reduceTransparency ? 0.85 : 0.45), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(NavLoc.close.resolved(displayLanguage))
            .accessibilityInputLabels([Text(NavLoc.close.resolved(displayLanguage))])
            .accessibilityIdentifier("camera.close")

            Text(NavLoc.scanAnytime.resolved(displayLanguage))
                .font(.title3).fontWeight(.black)
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
                .shadow(color: .black.opacity(0.5), radius: 4, y: 1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 12)
    }

    /// 확대 버튼 (1× · 2× · 5×). 멀리 있는 행선지 안내판을 크게 비춘다.
    /// 지금 배율이 버튼 사이에 있으면(핀치) 아래 버튼이 지금 배율을 보여 준다 — 기본 카메라 앱처럼.
    private var zoomControl: some View {
        let presets = cam.zoomPresets
        let active = presets.last { $0 <= cam.zoom + 0.05 } ?? presets.first
        return HStack(spacing: 8) {
            ForEach(presets, id: \.self) { preset in
                let isActive = preset == active
                Button { cam.setZoom(preset, animated: true) } label: {
                    Text(Self.zoomLabel(isActive ? cam.zoom : preset))
                        .font(.body).fontWeight(.bold).monospacedDigit()
                        .foregroundStyle(isActive ? .yellow : .white)
                        .frame(minWidth: 52, minHeight: 44)
                        .background(.black.opacity(reduceTransparency ? 0.85 : 0.45), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(NavLoc.cameraZoom.resolved(displayLanguage)) \(Self.zoomLabel(preset))")
                .accessibilityAddTraits(isActive ? .isSelected : [])
                .accessibilityIdentifier("camera.zoom.\(Int(preset))")
            }
        }
        .environment(\.layoutDirection, .leftToRight)   // 배율은 아랍어에서도 작은 것부터
    }

    private static func zoomLabel(_ z: CGFloat) -> String {
        let rounded = (z * 10).rounded() / 10
        return rounded == rounded.rounded() ? "\(Int(rounded))×" : String(format: "%.1f×", rounded)
    }

    /// 걸린 구간 ("신분당선 신사행") — 여러 구간 가운데 어느 열차 얘기인지 알려 준다.
    private var matchedTarget: DirectionScanTarget? {
        cam.matchedTarget.flatMap { id in targets.first { $0.id == id } }
    }

    /// 읽은 역 이름의 사용자 언어 표기 (カンナム / Gangnam / 江南). 한국어와 같으면 nil.
    private var localizedReading: String? {
        guard let s = cam.matchedText, !s.isEmpty, displayLanguage != .korean else { return nil }
        let reading = MetroLineData.displayName(for: s, language: displayLanguage)
        return reading == s ? nil : reading
    }

    @ViewBuilder private var verdictCard: some View {
        switch cam.verdict {
        case .correct where MetroLineData.line10Direct.signWords.contains(cam.serviceWord ?? ""):
            // 공항철도 직통: 서기는 하지만 교통카드로는 못 탄다.
            verdictBox(icon: "ticket.fill",
                       title: NavLoc.scanDirectTicket.resolved(displayLanguage),
                       station: cam.matchedText, reading: localizedReading,
                       color: .yellow)
        case .correct where cam.serviceWord != nil:
            // 급행이지만 탈 역 · 내릴 역 둘 다 선다 — 타도 된다는 걸 분명히 말한다.
            verdictBox(icon: "hare.fill",
                       title: NavLoc.scanExpressOK.resolved(displayLanguage),
                       station: cam.matchedText,
                       reading: [NavLoc.trainTypeExpress.resolved(displayLanguage), localizedReading]
                           .compactMap { $0 }.joined(separator: " · "),
                       color: .green)
        case .correct:
            verdictBox(icon: "checkmark.circle.fill",
                       title: NavLoc.scanCorrect.resolved(displayLanguage),
                       station: cam.matchedText, reading: localizedReading,
                       color: .green)
        case .wrong:
            verdictBox(icon: "xmark.octagon.fill",
                       title: NavLoc.scanWrong.resolved(displayLanguage),
                       station: cam.matchedText, reading: localizedReading,
                       color: .red)
        case .skips:
            // 열차 종류(급행)가 이유다 — 전광판에 적힌 그대로 보여 준다.
            verdictBox(icon: "forward.fill",
                       title: NavLoc.scanSkipsStop.fill(displayLanguage,
                           MetroLineData.displayName(for: cam.skippedStation ?? "", language: displayLanguage)),
                       station: cam.matchedText,
                       reading: displayLanguage == .korean ? nil : NavLoc.trainTypeExpress.resolved(displayLanguage),
                       color: .red)
        case .searching, .ambiguous:
            verdictBox(icon: "viewfinder",
                       title: NavLoc.scanAimPrompt.resolved(displayLanguage),
                       station: nil, reading: nil,
                       color: .white.opacity(0.85))
        case .denied:
            verdictBox(icon: "video.slash.fill",
                       title: NavLoc.scanNoCamera.resolved(displayLanguage),
                       station: nil, reading: nil,
                       color: .orange)
        }
    }

    private func verdictBox(icon: String, title: String, station: String?, reading: String?, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let target = matchedTarget, station != nil {
                Text(target.title)
                    .font(.body).fontWeight(.bold)
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(target.color, in: Capsule())
            }
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 38, weight: .black))
                    .foregroundStyle(color)
                VStack(alignment: .leading, spacing: 3) {
                    if let station, !station.isEmpty {
                        // 한글이 기준이다 — 승강장 표지에 적힌 글자와 맞춰 본다.
                        Text(station)
                            .font(.system(size: 44, weight: .black))
                            .foregroundStyle(.white)
                            .minimumScaleFactor(0.4)
                            .lineLimit(1)
                        if let reading {
                            Text(reading)
                                .font(.title3).fontWeight(.heavy)
                                .foregroundStyle(.white.opacity(0.9))
                                .minimumScaleFactor(0.5).lineLimit(1)
                        }
                    }
                    Text(title)
                        .font(.title3).fontWeight(.black)
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(reduceTransparency ? AnyShapeStyle(Color.black.opacity(0.9)) : AnyShapeStyle(.ultraThinMaterial))
        .background(color.opacity(0.18))
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(color.opacity(0.6), lineWidth: 2))
        .animation(.spring(response: 0.35, dampingFraction: 0.75), value: cam.verdict)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Camera + OCR model

// @unchecked Sendable: @Published state is only mutated on the main thread; the
// capture session/output are confined to `videoQueue`. We manage that manually.
final class DirectionCameraModel: ObservableObject, @unchecked Sendable {

    /// `skips`: right direction, but this train type (급행) passes the rider's station.
    enum Verdict { case searching, correct, wrong, skips, ambiguous, denied }

    @Published private(set) var verdict: Verdict = .searching
    @Published private(set) var matchedText: String?
    /// For `.skips`: the station the train passes without stopping.
    @Published private(set) var skippedStation: String?
    /// 판정이 걸린 구간 (`DirectionScanTarget.id`).
    @Published private(set) var matchedTarget: Int?
    /// `.correct` 일 때 그 줄에 적힌 열차 종류("급행") — 급행인데 타도 되는 경우.
    @Published private(set) var serviceWord: String?

    /// 지금 배율과 고를 수 있는 배율. 장치를 열면 실제 한도로 다시 정한다.
    @Published private(set) var zoom: CGFloat = 1
    @Published private(set) var zoomPresets: [CGFloat] = [1, 2]
    private var maxZoom: CGFloat = 2
    /// 촬영 장치. `videoQueue` 에서만 만진다.
    private var device: AVCaptureDevice?

    let session = AVCaptureSession()
    private let videoQueue = DispatchQueue(label: "kora.direction.scanner")
    private let output = AVCaptureVideoDataOutput()
    private let delegate = SampleHandler()

    /// 배율을 바꾼다 (메인에서 부른다). 버튼은 부드럽게, 핀치는 손가락을 바로 따라간다.
    @MainActor
    func setZoom(_ factor: CGFloat, animated: Bool = false) {
        let z = min(max(factor, 1), maxZoom)
        zoom = z
        videoQueue.async { [weak self] in
            guard let device = self?.device, (try? device.lockForConfiguration()) != nil else { return }
            let clamped = min(z, device.maxAvailableVideoZoomFactor)
            if animated {
                device.ramp(toVideoZoomFactor: clamped, withRate: 8)
            } else {
                device.cancelVideoZoomRamp()
                device.videoZoomFactor = clamped
            }
            device.unlockForConfiguration()
        }
    }

    /// 볼 순서대로 놓인 구간별 판정기.
    private var judges: [(target: Int, judge: TrainBoardJudge)] = []
    private var missStreak = 0   // consecutive frames with no matching destination

    func configure(targets: [DirectionScanTarget], preferred: Int) {
        let position = targets.firstIndex { $0.id == preferred } ?? 0
        judges = DirectionScanDecision.order(count: targets.count, preferred: position)
            .map { (targets[$0].id, targets[$0].judge) }
        delegate.onText = { [weak self] boxes in
            self?.evaluate(TrainBoardJudge.rows(from: boxes))
        }
    }

    @MainActor
    func start() async {
        let granted = await AVCaptureDevice.requestAccess(for: .video)
        guard granted else { verdict = .denied; return }
        videoQueue.async { [weak self] in
            self?.setupSession()
        }
    }

    func stop() {
        videoQueue.async { [session] in
            if session.isRunning { session.stopRunning() }
        }
    }

    /// Runs on `videoQueue`.
    private func setupSession() {
        session.beginConfiguration()
        // 확대하면 화면 일부만 쓰므로 원본이 클수록 멀리 있는 글자를 잘 읽는다.
        session.sessionPreset = session.canSetSessionPreset(.hd1920x1080) ? .hd1920x1080 : .hd1280x720
        // 망원이 있는 기기는 광각 + 망원 묶음: 1× 는 광각, 확대하면 저절로 망원으로 넘어가 선명하다.
        // (초광각이 든 묶음은 1× 가 초광각이라 쓰지 않는다.)
        let camera = AVCaptureDevice.default(.builtInDualCamera, for: .video, position: .back)
            ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        if let camera,
           let input = try? AVCaptureDeviceInput(device: camera),
           session.canAddInput(input) {
            session.addInput(input)
            device = camera
            let maxZoom = min(camera.maxAvailableVideoZoomFactor, 10)
            let presets = ([1, 2, 5] as [CGFloat]).filter { $0 <= maxZoom }
            DispatchQueue.main.async { [weak self] in
                self?.maxZoom = maxZoom
                self?.zoomPresets = presets
            }
        }
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(delegate, queue: videoQueue)
        if session.canAddOutput(output) { session.addOutput(output) }
        session.commitConfiguration()
        session.startRunning()
    }

    /// Called on `videoQueue` from the OCR delegate; publishes on the main thread.
    private func evaluate(_ rows: [String]) {
        let results = judges.map { (target: $0.target, result: $0.judge.judgeWithService(rows: rows)) }
        let decision = DirectionScanDecision.decide(results.map { ($0.target, $0.result?.verdict) })
        let word = results.first { $0.target == decision?.target }?.result?.serviceWord

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.matchedTarget = decision?.target ?? (self.missStreak >= 2 ? nil : self.matchedTarget)
            switch decision?.verdict {
            case .board(let station):
                self.missStreak = 0
                self.verdict = .correct; self.matchedText = station; self.skippedStation = nil
                self.serviceWord = word
            case .wrongDirection(let station):
                self.missStreak = 0
                self.verdict = .wrong; self.matchedText = station; self.skippedStation = nil
                self.serviceWord = nil
            case .skipsStop(let word, let station):
                self.missStreak = 0
                self.verdict = .skips; self.matchedText = word; self.skippedStation = station
                self.serviceWord = nil
            case .ambiguous:
                self.missStreak = 0
                self.verdict = .ambiguous; self.matchedText = nil; self.skippedStation = nil
                self.serviceWord = nil
            case nil:
                // No destination read. Hold briefly to avoid flicker, then go neutral
                // so a stale verdict can't linger when nothing is in frame.
                self.missStreak += 1
                if self.missStreak >= 3 {
                    self.verdict = .searching
                    self.matchedText = nil; self.skippedStation = nil; self.serviceWord = nil
                }
            }
        }
    }
}

// MARK: - Sample buffer → Vision OCR

private final class SampleHandler: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    var onText: (([TrainBoardJudge.TextBox]) -> Void)?
    private var lastRun = Date.distantPast
    private let minInterval: TimeInterval = 0.5   // ~2 fps OCR

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        let now = Date()
        guard now.timeIntervalSince(lastRun) >= minInterval else { return }
        lastRun = now
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        let request = VNRecognizeTextRequest { [weak self] req, _ in
            let results = req.results as? [VNRecognizedTextObservation] ?? []
            let boxes = results.compactMap { obs -> TrainBoardJudge.TextBox? in
                guard let text = obs.topCandidates(1).first?.string else { return nil }
                let r = obs.boundingBox
                return .init(text: text, minY: r.minY, maxY: r.maxY, minX: r.minX)
            }
            // Always report (even empty) so a stale verdict resets when nothing is read.
            self?.onText?(boxes)
        }
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["ko-KR", "en-US"]

        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .right, options: [:])
        try? handler.perform([request])
    }
}

// MARK: - Camera preview

private struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewView {
        let v = PreviewView()
        v.videoPreviewLayer.session = session
        v.videoPreviewLayer.videoGravity = .resizeAspectFill
        return v
    }
    func updateUIView(_ uiView: PreviewView, context: Context) {}

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var videoPreviewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}

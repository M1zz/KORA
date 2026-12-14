# 한국길찾기 Todo

## 카메라 확대 · 급행 타도 되나 (2026-12-14, 아이폰 빌드 · 단위 시험 통과 · 실기기 확인 안 함 · 커밋 안 함)
- [x] 촬영 화면 확대: 핀치 + 1× · 2× · 5× 버튼(기기 한도를 넘는 버튼은 숨김, 최대 10×). 망원이 있는 기기는 광각+망원 묶음(`builtInDualCamera`)으로 열어 확대하면 망원으로 넘어간다. 원본을 1080p 로 올려 확대해도 글자를 읽게
- [x] 급행 타도 되나: 판정을 낸 줄에 "급행"이 적혀 있고 탈 역 · 내릴 역 둘 다 서면 "급행도 두 역에 다 서요 — 타세요" (`TrainBoardJudge.judgeWithService`, 24개 언어 `scanExpressOK`). 건너뛰면 원래대로 "○○에 서지 않는 열차예요"
- [ ] 실기기 확인: 핀치 · 버튼 확대, 망원 전환 때 화면이 튀는지, 5× 에서 안내판을 읽는지, 9호선 급행 안내판으로 초록 "급행도 서요"
- [ ] 급행 정차역 자료는 아직 9호선뿐이다. 1호선 · 4호선 · 경의중앙선 · 수인분당선 · 경춘선 · 공항철도 직통 급행 정차역을 공식 자료로 넣어야 이 노선들도 판정된다 (`MetroRoute.services`)
- [ ] 새 문구 `scanExpressOK` · `cameraZoom` 의 한국어 · 영어 외 번역 검수

## 화면 변경 요청 (2026-12-04, 아이폰 빌드 · 단위/UI 시험 통과 · 시뮬레이터에서 경로/탑승 전/노선 화면 확인 · 실기기 확인 안 함 · 커밋 안 함)
결정: 탑승 전 페이지는 남긴다(3번 취소). 카메라는 무료. 아랍어는 좌우를 뒤집는다. 박스 스와이프는 미리 보기, 중간 노선은 "밀어서 환승" 유지.
- [x] 1 경로 화면: 캐리어 모드 → 목적지 다시 선택 → 출발하기. 출발하기는 화면 최하단에 고정
- [x] 2 카메라 진입: 경로 화면 · 노선 화면 우측 상단 버튼 + 화면 끝(16pt, 아랍어는 왼쪽 끝)에서 안으로 스와이프
- [x] 5 노선 화면 박스: 제목("신분당선 신사행") · 안내 · 페이지 표시를 한 박스에. 좌우 스와이프는 박스 안에서만. 앞으로 밀면 뒤 구간 미리 보기(탑승 상태 · 역 세기는 그대로), 한 정거장 남으면 저절로 돌아온다
- [x] 6 노선 화면 헤더: 가운데 경로명(말줄임), 오른쪽 카메라
- [x] 7 마지막 노선 슬라이더 "밀어서 내리기" → "안내 종료하기" (24개 언어)
- [x] 8 촬영 화면: 독립된 전체 화면, 좌상단 X, 문구 "방향이 궁금할 때, 언제든지 찍어보세요" (24개 언어). 탑승 전 페이지 안의 카메라는 이 화면을 여는 버튼으로
- [x] 9 카메라 판단: 경로가 정해질 때 구간마다 판정기를 만들어 두고, 찍은 행선지를 모든 구간에서 찾는다. 여러 구간에 걸리면 "타세요"가 있는 구간(여럿이면 보고 있던 구간)을 고르고 어느 열차인지 꼬리표로 보여 준다 (`DirectionScanDecision`)
- [ ] 실기기 확인: 카메라 판정(시뮬레이터에는 카메라가 없다), 화면 끝 스와이프와 박스 스와이프가 서로 안 걸리는지, 미리 보기 중 역 세기 · 잠금 화면이 이어지는지, 아랍어 화면
- [ ] 4번 항목이 표에 없었다. 빠진 것인지 확인
- [ ] 새 문구 3개(scanAnytime · endGuidance · backToCurrentRide)의 한국어 · 영어 외 번역 검수
- [ ] 스토어 스크린샷의 탑승 전 · 탑승 중 장면이 새 화면과 달라졌다. 배포 때 다시 찍기
- [ ] 탑승 자동 감지(가속도 + 걸음 + 실시간 도착)는 이야기만 했고 만들지 않았다

## 사용자 제보 3건 (2026-12-04, 아이폰 빌드 · 단위 시험 통과 · 워치 빌드 통과 · 실기기 확인 안 함)
- [x] 8호선 남위례역이 없었다. 노선(복정 ↔ 산성 사이) · 좌표 · 일본어 · 영어 · 중국어 이름에 추가 (`SubwayLineData.line8`)
- [x] 한 정거장 남았을 때 문구 "다음 정거장에서 내리세요 / Get off at the next stop" 이 앞 역(건대입구)에 닿는 순간 떠서 지금 내리라는 말로 읽혔다. "한 정거장 더 가세요 / One more stop to go" 로 24개 언어 교체 (`navloc.json` 의 `nextStopGetOff`, 워치 화면 · 워치 알림 제목 · 워치 데모 포함)
- [x] 역 검색에 "성수역"처럼 "역"까지 치면 결과가 없었다. 끝의 역 · 駅 · 站 · Station 을 떼고도 찾고, 대소문자 · 띄어쓰기 · 문장부호를 무시한다 (`MetroLineData.stationMatches`)
- [x] 역 검색을 가장 넓게: 조금이라도 걸리면 보여 주고 잘 맞는 역을 위에 둔다 (`StationSearch.swift`, 점수 기반). 치는 중인 한글("성ㅅ") · 초성("ㅎㄷㅇㄱ") · 오타("선수", "gangnm") · 옛 로마자("Chamsil") · 이름보다 긴 검색어("성수동", "Hongik University") · 히라가나. 검색 버튼은 이름이 똑같은 역이 하나면 바로 고른다
- [ ] 느슨한 검색은 시험만 돌렸다. 실제 화면에서 쳐 보며 엉뚱한 역이 너무 많이 딸려 오는지 확인 (오타 허용 폭은 `StationSearch.score` 의 `limit`)
- [ ] 남위례는 출구 안내 · 빠른 하차 · 막차 데이터(`station_exits.json` · `quick_exits.json` · `last_trains.json`)가 없다. 원본 공공데이터가 개통(2021-12) 전 것이라 다시 받아 `scripts/station-data/build_*.py` 로 만들어야 한다
- [ ] 남위례 좌표는 복정 · 산성 사이 값을 기억으로 넣었다(37.46288, 127.13912). 공식 좌표와 대조
- [ ] 한 정거장 남은 빨간 카드는 앞 역에 닿는 순간 진동 · 흔들림과 같이 뜬다. 문구만 바꿨으니 실제로 타면서 아직도 내리라는 느낌인지 확인
- [ ] 다음 배포 때 릴리즈 노트에 위 3건 넣기

## 스토어 스크린샷 (2026-11-23)
- [x] 한국어 스토어 스크린샷이 초창기 디자인(초록 · 탭 · 지도) 4장 그대로였다. App Store Connect 에 1.1.3 을 "제출 준비 중"으로 만들고 6.5인치 칸을 `docs/screenshots/marketing/ko/` 5장으로 교체 (심사 제출 안 함)
- [ ] 1.1.3 빌드를 올려 심사에 내야 한국어 스크린샷이 스토어에 반영된다
- [ ] 다른 언어 스토어 스크린샷은 주황 강조색(10월 9일분)이다. 태극 빨강으로 다시 찍은 것(10월 21일)으로 교체할지 정하기
- [ ] 리포의 `Version.xcconfig` 는 1.1.1 빌드 17 인데 스토어는 1.1.2 다. 1.1.2 배포분 버전 올림이 푸시됐는지 확인

## 아이폰 듀오 대응 (2026-10-31, 듀오 시뮬레이터 빌드 · `-FoldPretend` 화면 확인 · 실기기 확인 안 함)
- [x] 앱 루트에 `.foldAware()` (LeeoKit Fold). 시트 · 알림창이 접힌 선을 비킨다
- [x] 펴면 고르는 쪽(가로면 왼쪽, 세로면 아래)에 지금 길찾기 화면, 결과 쪽(오른쪽, 위)에 경로 한 장(`routeSummaryCard`). 경로가 없으면 역 지도에서 출발 · 도착역을 고른다 (`SubwayNavigatorView.foldResultPane`)
- [x] `FoldSplitView` 로 나눠 펴고 접어도 고르던 역 · 타는 중 단계가 이어진다. 펼친 화면에서는 경로 확인 화면의 경로 카드를 결과 쪽에만 그린다
- [x] 온보딩 전체 화면은 `.foldConfined()`, 글자만 있던 툴바 버튼(완료 · 닫기)에 아이콘
- [ ] 가로로 편 화면 · 타는 중 화면 · 실기기 확인
- [ ] ⚠️ Xcode 27.0 빌드는 듀오에서 호환 틀(아이폰 크기)로 뜬다. 27.1 로 빌드해야 펼친 배치가 켜진다
- 확인: 듀오 시뮬레이터에 Debug 빌드 → `xcrun simctl launch <기기> com.kora.leeo -FoldPretend -KoreaNaviShotScene route`

## 완료
- [x] Google Analytics(Firebase) 수집 활성화: Firebase SDK(SPM) 연동, KoreaNaviApp에 FirebaseApp.configure()
- [x] GA 데이터 미수집 근본 원인 수정: 앱 타깃에 OTHER_LDFLAGS=-ObjC 추가(정적 Analytics 등록 누락) + Info.plist FIREBASE_ANALYTICS_COLLECTION_ENABLED=YES. 시뮬레이터 실행으로 first_open/session_start 이벤트 기록·measurement DB 생성 확인
- [x] 빌드 에러 수정
- [x] Deprecated Map API 교체 (Map(position:) + Annotation + MapPolyline)
- [x] 일본어 기본 / 한국어 번역 (Localizable.xcstrings)
- [x] 더미 데이터 제거 (Place.samples, Review.samples, NowEvent.samples)
- [x] PlaceStore 공유 데이터 레이어 (UserDefaults 퍼시스턴스)
- [x] 카카오 로컬 API 통합 (KakaoLocalService, KakaoConfig)
- [x] Instagram/YouTube/X 링크 파싱 (OG 태그)
- [x] Apple Maps 경로 안내 (MKDirections, MKMapItem.openInMaps)
- [x] Go 탭 네비게이션 바 타이틀 제거
- [x] 클립보드 링크 감지 → "추가할까요?" 배너 프롬프트
- [x] 링크 추가 + FAB 버튼 (AddPlaceSheet)
- [x] 100% 로컬라이제이션 완성 (일본어 기본 / 한국어 번역)

## 진행 중
- [ ] 카카오 Developer Console 서비스 활성화 필요
  - 카카오맵 서비스 활성화 (developers.kakao.com)
  - iOS 플랫폼 등록: bundle ID `com.kora.leeo`

- [x] 지하철 탭 → 종합 대중교통 탭 (路線図 + 料金・時間 + 漢江バス)
  - PDFKit으로 서울 지하철 노선도 표시 (서울 메트로 공식 PDF)
  - 기본 운임 표 (어른/청소년/어린이 × 카드/현금)
  - 운행 시간 (1~9호선, 공항철도, 신분당선 등)
  - 환승 규칙, 노선 색상 가이드
  - 한강버스 주요 나루터, 요금, 이용 팁

## 완료 (v1.0.1)
- [x] 앱 버전 1.0.1 / 빌드 2로 상향 (전 타깃)
- [x] 지하철 출발·정차 동기화 강화 — 4중 소스 융합 + 안전 장치
  - 서울 열린데이터광장 실시간 도착 API 연동 (RealtimeArrivalService → TransitPositionTracker)
    - 종착역/열차번호 기반 방향·열차 식별, 다음 역 도착/접근 확정
    - SeoulTransitConfig + Secrets(SEOUL_OPEN_API_KEY) + Info.plist 주입, 키 없으면 자동 폴백
  - 안전 장치: 단조 증가, 종점 클램프, 가속도계 과다카운트 캡(maxMotionLead),
    GPS 노후 fix 무시(90s), 실시간 게이트(드리프트 ±1역 제한), 신뢰도 등급
  - UI: 실시간 "다음 역 접근 중" 배지, 저신뢰 시 "위치 보정" 안내
  - Info.plist NSMotionUsageDescription 추가

## 완료 (네비게이터 UI 개선)
- [x] 탑승 전: "탑승 전" 배지 오른쪽에 "X호선 ○○행" 표기 추가
- [x] 탑승 중: "탑승 중" 상태 배지 표시 (호선·방면 함께)
- [x] "여기가 아니라면 탭해서 역 바꾸기"(tapToFixPosition) 문자열 제거
- [x] 탑승 중 현재역 카드 오른쪽에 위치 핀 버튼 → 위치 보정 시트 열기
- [x] 적응형 진행 다이어그램(inTransitProgressVisual): 2정거장 이하 전체 표시, 그보다 멀면 "현재 ⋯ 목적지"로 축약, 가까워질수록 역 확장

## 완료 (v1.0.4)
- [x] 앱 버전 1.0.4 / 빌드 5로 상향 (전 타깃)
- [x] 피드백: GTX-A 노선 추가 (킨텍스 포함, 운정중앙↔서울역 / 수서↔동탄 분리 구간,
      실시간 도착 subwayId 1032, 시각표, 환승 도보시간)
- [x] 전국 지하철 확대 (동일 메커니즘: 노선 데이터 + 좌표 + 일/영/중 표기 + 시각표)
  - 수도권 신규: 경춘선, 경강선, 서해선, 김포골드라인, 신림선, 우이신설선,
    의정부경전철, 용인에버라인, 인천 1호선(검단연장 포함)·2호선
  - 수도권 보정: 1호선 연천 연장·광명셔틀, 5호선 강일, 6호선 응암순환 개별역
    (선형 꼬리 근사), 7호선 산곡·석남, 경의중앙선 홍대입구 누락 수정·
    신촌(경의중앙) 분리·서울역지선 추가, 5호선 양평→양평(서울) 개명
  - 지방: 부산 1~4호선·부산김해경전철·동해선, 대구 1~3호선·대경선,
    광주 1호선, 대전 1호선 — 총 928역/36개 노선 엔트리
  - MetroRegion 도입: 권역 간 환승·경로 차단 검증(0건), 동명이역 개명
    (시청(부산)·용문(대전)·부전(동해선) 등 ~30건), 실시간 API 조회 시 괄호 제거
  - 데이터 생성 스크립트 + 리서치 원본: scripts/station-data/ (재생성 가능)
  - 검증: 전 역 좌표/표기 존재, 사전 중복 키 0, 번역 마커 예외 등록,
    경로 탐색 스모크 테스트 (킨텍스→명동 = GTX-A→4호선 등 12케이스)
- [x] 지역 카테고리 (서울/경기·인천·부산·대구·광주·대전): 역 선택 화면 상단 칩,
      @AppStorage 영구 저장, 둘러보기는 선택 권역만·검색은 전국

## 예정
- [ ] 서울 열린데이터광장 실시간 도착 API 키 발급 후 Secrets.xcconfig에 입력
- [ ] 리뷰 기능 테스트
- [ ] Now 탭 실제 이벤트 데이터
- [ ] Share 탭 UI 개선

## 완료 (방향 스캐너 오판정 수정)
- [x] 역 표지판의 다음역(예: 고속터미널에서 오금행 "교대 →")이 빨강("반대 방향")으로 뜨던 버그 수정
  - 탑승역은 마커에서 제외, 다음역은 약한 초록(양쪽 이웃역이 같이 보이면 판정 보류)
- [x] normalize가 역명 중간의 역/방/행까지 지워 역삼→"삼", 방이→"이", 행당→"당" 등으로 오매칭되던 버그 수정
- [ ] 실기기 확인: 고속터미널 3호선 오금행 승강장에서 표지판·전광판 스캔

## 완료 (탑승 중 레이아웃 깨짐 수정)
- [x] 탑승 중 역 카드: 긴 역명(남부터미널)이 두 줄로 줄바꿈되며 잘리던 문제 — 1줄 고정 + 자동 축소, 텍스트 열 layoutPriority
- [x] 진행 다이어그램: 선이 점과 떨어져 떠 있고 높이도 어긋나던 문제 — 노드별 레일 반쪽으로 점 중심을 관통, 역명 라벨 표시
- [ ] 실기기에서 탑승 중 화면 확인 (긴 역명, 1·2정거장 / 3정거장 이상 축약 모드)

## 완료 (v1.0.5)
- [x] 앱 버전 1.0.5 / 빌드 6으로 상향 (전 타깃)
- [x] 탭뷰 제거 → 전철 화면 1개로 (MainTabView 삭제, 앱 루트 = SubwayView)
- [x] 진행 다이어그램 역명 라벨 .caption → .body (작은 폰트 금지 규칙)
- [x] 앱 종료 시 라이브 액티비티가 남던 문제: willTerminate에서 전부 종료 + 다음 실행 시 잔여 액티비티 정리
- [x] 탑승 중 진행 다이어그램: 하차역(맨 오른쪽) 위에 핀 심볼 표시
- [x] CHANGELOG 1.0.5 항목 작성
- [ ] 실기기 확인: 앱 스와이프 종료 → 라이브 액티비티 사라지는지 / 다시 실행 시 잔여 정리
- [x] 지도·저장(가고 싶은) 화면 제거: Features/Save 전체(SaveView, PlaceMapView, PlaceCardView,
      PlaceDetailSheet, SaveViewModel, LinkParserService) + 전용 의존성(Kakao/Naver 검색,
      PlaceSearchService, CachedAsyncImage, EmptyStateView, SafariView) 삭제, 빌드 확인
- [x] 공유 익스텐션(KoreaNaviShare) 타깃·저장 장소 위젯·Place/PlaceStore/SharedInbox/NavigationCoordinator·
      출구 안내(SubwayExitService, 저장 장소 좌표 전용) 제거
- [x] 다국어: 번체 중국어 추가(StationLanguage.chineseTraditional, NavLoc.zhHant, 역 이름 518건 생성),
      이름 있는 노선 27개 다국어화, 위치 오류 메시지 5개 언어, Live Activity 앱 언어로 표시,
      위젯·InfoPlist 카탈로그 5개 언어, 시뮬레이터에서 번체(zh-TW 자동 선택)·영어 화면 확인
- [x] PrivacyInfo.xcprivacy 를 Firebase Analytics 실제 수집 항목으로, ITSAppUsesNonExemptEncryption = NO
- [x] DeployBar 준비: deploy.env, KoreaNavi/Config/Version.xcconfig(버전 단일 소스), scripts/predeploy.sh, RELEASE_NOTES.md
- [x] docs/: 언어별 소개·지원·개인정보 처리방침(5개 언어 × 3), docs/appstore/ 스토어 메타데이터
- [ ] App Store Connect: 번체 중국어 등 없는 현지화 칸을 웹에서 먼저 추가 (API 로는 못 만든다)
- [ ] App Store Connect: 이름·부제·설명·키워드·프로모션 텍스트·URL 입력 (docs/appstore/*.md), 앱 개인정보 보호 답변 갱신
- [ ] 5개 언어 스크린샷 교체 (docs/appstore/README.md 7항)
- [ ] 변경 사항 커밋·푸시 (GitHub Pages 반영)

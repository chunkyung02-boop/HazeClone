# HazeClone — HazeOver 리버스 엔지니어링 분석(REA) & 독자 구현

HazeOver의 **동작(기능)을 분석**해서 동일한 효과를 내는 macOS 앱을 공개 API만으로
독자 구현한 것입니다. 상용 바이너리를 디컴파일하거나 원본 코드/에셋을 복제하지
않았습니다. "관찰 가능한 동작 → 깨끗한 재구현(clean-room)" 방식입니다.

---

## 1. REA (Reverse Engineering Analysis)

### 무엇을 하는 앱인가
HazeOver는 **지금 포커스된(활성) 창만 밝게 두고, 그 뒤의 모든 배경 창을 어둡게
덮는다.** 작업 중인 창에 시선을 집중시키는 "집중 조명" 유틸리티.

### 핵심 메커니즘 (동작 분석 결과)
겉으로 관찰되는 동작을 역산하면 핵심은 **창 쌓임 순서(z-order) 조작** 하나로 수렴한다:

| 관찰된 현상 | 추론한 구현 |
|---|---|
| 화면 전체가 어두워지되 활성 창만 밝다 | 화면을 덮는 **반투명 검정 창**이 활성 창 **바로 아래**에 있다 |
| 창을 클릭/드래그해도 어둠 레이어가 방해 안 함 | 오버레이가 **클릭 통과**(`ignoresMouseEvents`) |
| 앱을 전환하면 밝은 창이 즉시 따라 바뀜 | 활성 창이 바뀔 때마다 오버레이를 **새 활성 창 아래로 재정렬** |
| 메뉴바/Dock은 어두워지지 않음 | 오버레이가 `.normal` 레벨이라 상위 레벨 UI엔 영향 없음 |
| 멀티 모니터 전부 적용 | 오버레이 프레임 = 모든 스크린의 합집합, `canJoinAllSpaces` |

### 재구현 설계
1. 모든 스크린을 덮는 테두리 없는 검정 `NSWindow` 2개(뒤 앱용·배경용) — 클릭 통과, `.normal` 레벨.
2. `NSWorkspace.didActivateApplicationNotification` + 0.1초 타이머로 활성 앱 추적.
3. 활성 앱의 **최상위 일반 창**을 `CGWindowListCopyWindowInfo`로 찾는다
   (PID 일치 + `layer == 0` + 맨 앞). → 그 창의 `windowNumber` 획득.
4. `overlay.order(.below, relativeTo: windowNumber)` 로 오버레이를 그 창 바로 밑에 끼워넣음.
5. 밝기 슬라이더 = 오버레이 `alphaValue` (0 ~ 0.95), 값은 `UserDefaults`에 저장.

> **권한 불필요:** 3번은 창의 **기하/식별 정보만** 읽는다. 창 제목·내용은 읽지 않으므로
> 화면 녹화·손쉬운 사용(Accessibility) 권한이 **필요 없다.** 설치 즉시 동작.

### 원본과 다른 점 (의도적 단순화)
- 핫코너, 색조(tint) 커스터마이즈, 앱별 예외 규칙 등은 포함하지 않음 → 필요하면 확장 가능 (아래 TODO).

---

## 2. 빌드 & 실행 (Xcode 불필요)

```bash
cd HazeClone
./build.sh
open HazeClone.app
```

- 빌드 결과물: `HazeClone.app` (메뉴바 앱, Dock 아이콘 없음 `LSUIElement`).
- 실행하면 메뉴바에 🌙 아이콘이 생긴다.
- 로그를 보며 실행하려면: `./HazeClone.app/Contents/MacOS/HazeClone`

### 메뉴
- **Dimming On/Off** — 어둠 효과 켜기/끄기 (전역 단축키 **⌃⌥⌘H** 로도 토글)
- **Hide / Restore All Windows** (**⌃⌥⌘D**) — 모든 앱을 숨기고, 다시 누르면 숨겼던 앱을 되돌림.
  전체화면 앱은 숨겨지지 않고 자기 Space에 남음.
- **Highlight All Windows of Active App** — 다중 창 모드. 켜면 활성 앱의
  **모든 창**이 밝게 유지됨(기본값은 최상위 창 1개만).
- **Dim — Apps behind / Dim — Background** — 뒤에 있는 앱들과 바탕(배경)의 어둡기를 따로 조절하는
  슬라이더 두 개. 맨 앞 창은 항상 그대로 밝다. 배경은 앱보다 밝아지지 않는다(순서 고정).
- **Presets** — 두 슬라이더 값을 이름으로 저장하고 불러오기·삭제.
- **Launch at Login** — 로그인 시 자동 실행 (macOS 13+)

### 특수 상황 처리
- **전체화면(영상 등):** 앞 앱이 화면을 가득 채우면 어둠 막을 숨김.
- **바탕화면 클릭(바탕화면 보기):** 창이 모두 비켜나면 어둠 막을 숨김. 가장자리에 남는 창 테두리는 macOS 기본 동작.
- **창을 닫았을 때:** 앞 앱에 일반 창이 더 없으면(마지막 창을 닫음, Finder 바탕화면 등)
  화면에서 **가장 위에 있는 다음 창**이 자동으로 강조됨. 화면에 창이 하나도 없으면 어둠 효과 없음.
- **Finder:** 얇은 툴바 띠(높이 52px)는 무시하고 본체 창을 기준으로 정렬.
- **Mission Control / Launchpad / App Exposé:** 화면에 나타나는 동안 어둠 막을 자동으로 숨김.
- **스크린샷·Spotlight 같은 임시 창 앱:** 앞 앱이 바뀐 것으로 취급하지 않고 현재 상태 유지.
- **Usage Heatmap…** — 버튼별 클릭 횟수를 열화상(파랑→빨강)과 순위로 표시. 기록은 이 Mac에만 저장되고 네트워크로 보내지 않음.
- **Quit HazeClone** — 종료

### 확장 기능 상세
- **전역 단축키(⌃⌥⌘H):** Carbon `RegisterEventHotKey` 사용 → 손쉬운 사용 권한
  없이 어디서나 동작. (`Sources/HotKeyManager.swift`)
- **로그인 자동 실행:** `SMAppService.mainApp` 사용. 등록은 앱이 **고정된 경로**
  (예: `/Applications`)에 있어야 안정적으로 동작하므로, 먼저 `/Applications`로
  옮긴 뒤 켜는 것을 권장. 실패 시 경고음으로 알림. (`Sources/LoginItem.swift`)
- **다중 창 모드:** 활성 앱의 **가장 뒤쪽 창 아래**로 오버레이를 정렬 →
  앱 전환 시 함께 올라오는 그 앱의 모든 창이 밝게 남음. (`OverlayController.reposition`)

### 첫 실행 시 Gatekeeper 경고가 뜨면
ad-hoc 서명 상태라 Apple 공증이 없어 경고가 날 수 있다. 한 번만:
- 시스템 설정 → 개인정보 보호 및 보안 → 맨 아래 "확인 없이 열기", 또는
- Finder에서 앱을 우클릭 → 열기.

---

## 3. 코드 구조

```
HazeClone/
├─ Sources/
│  ├─ main.swift              # 앱 부트스트랩 (accessory 정책)
│  ├─ AppDelegate.swift       # 메뉴바 상태 아이템 + 슬라이더/토글 UI
│  ├─ OverlayController.swift # 오버레이 창 + z-order 재정렬 핵심 로직
│  ├─ HotKeyManager.swift     # 전역 단축키 (Carbon)
│  ├─ PresetStore.swift       # 프리셋 저장
│  ├─ WindowHider.swift       # 모든 창 숨기기/되돌리기
│  ├─ LoginItem.swift         # 로그인 자동 실행 (SMAppService)
│  ├─ UsageTracker.swift      # 버튼 클릭 횟수 (로컬 저장)
│  └─ UsageWindow.swift       # 열화상/순위 창
├─ Tools/make_icon.swift      # 앱 아이콘 생성 스크립트
├─ Resources/AppIcon.icns     # 앱 아이콘
├─ build.sh                   # swiftc로 .app 번들 생성
├─ LICENSE
└─ README.md
```

핵심 로직은 `OverlayController.reposition()` 과 `zOrderedWindows()` 두 함수.

---

## 4. 알려진 한계 / 확장 아이디어 (TODO)

- **화면 가득 키운 창**: Dock 자동 숨김 상태에서는 전체화면으로 판단해 어둠 막이 꺼질 수 있음.
- **색조(tint) 조절**: 현재는 검정 고정. 색상 선택 추가 가능.
- **앱별 on/off 규칙**: 특정 앱에서 자동으로 끄기 등.
- **단축키 커스터마이즈**: 현재 ⌃⌥⌘H, ⌃⌥⌘D 고정.
- 밝기 전환 애니메이션 커브/시간 조절.

---

## 5. 라이선스 / 주의

MIT License (`LICENSE` 참고).

이 코드는 HazeOver의 **기능을 독자 구현**한 것으로, 원본의 소스·리소스를 포함하지
않는다. 공개 Cocoa/CoreGraphics API만 사용한다. 재배포·상용화 전에는 유사 기능
상표/트레이드드레스 측면을 별도로 검토하길 권장.

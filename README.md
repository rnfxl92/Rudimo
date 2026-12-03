# Rudimo

iPhone · iPad용 드럼 루디먼트 연습 앱 (SwiftUI, iOS 17+).

## 기능

- **루디먼트 라이브러리**: PAS 국제 표준 40개 루디먼트 + 워밍업 / 악센트 연습 19개(16분 · 셋잇단 안에서 악센트 하나 또는 둘을 옮기는 연습 포함). 이름이나 스티킹(`RLRR`)으로 검색, 즐겨찾기, 루디먼트별 연습 시간을 색으로 표시(덜 연습한 순 정렬)
- **루디먼트 설명**: 내장 59개 루디먼트마다 악보 아래에 한 줄 소개가 보이고, 펼치면 연주 방법과 연습 팁을 읽을 수 있어요. 펼친 상태는 다음 루디먼트에서도 유지돼요. 10개 언어로 들어 있어요
- **스티킹 표기**: 박 단위로 화면 폭에 맞춰 줄바꿈, 박마다 세는 법(1 e & a / 1 & a)과 칸 · 잇단음 괄호, 재생 중 현재 음 하이라이트, 악센트 · 플램 · 드래그 · 버즈 표기. 기호 설명에서 누르면 소리를 들려줘요
- **샘플 단위로 정확한 오디오 엔진**: `AVAudioSourceNode` 기반 자체 시퀀서. 드럼 가이드 소리(좌우 패닝)와 메트로놈(4종) 지원
- **템포**: 20–240 BPM, ±1 / ±5, TAP 템포, 루디먼트별 최근 · 최고 BPM 기억
- **연습 모드**
  - 좌우 전환(왼손 리드), 자동 좌우 전환(N회마다)
  - 손 모드: 오른손 / 왼손 소리만 들려주기
  - 가속(스피드 빌더): 목표까지 / 왕복 / 자유
  - 랜덤 루디먼트: 분류 선택, N회마다 변경, 다음 루디먼트 미리 표시
  - 카운트인, 박 강세(마디 길이 패턴 · 2–8박, 박마다 강 / 보통 / 약 / 무음), 서브디비전(8분 · 엇박 · 셋잇단 · 셔플 · 16분 · 16분 엇박 · 6잇단)
- **반주 그루브**: 록 · 펑크 · 셔플 · 힙합 · 마칭. 킥 · 하이햇 · 클랩 · 베이스를 합성해 템포에 맞춰 재생
- **곡 스테이지**에서 도트 드러머와 합주해요. 연습 화면의 챌린지 카드나 라이브러리에서 8곡의 16개 연주 중 하나를 고르세요. 선택 화면에는 각 Take의 평균 BPM이, 연주 중에는 곡 제목 아래에 현재 마디의 BPM이 표시돼요. *Backbeat Steps*로 백비트를 짚고, *Pocket Diddle*로 파라디들을, *Flam Parade*와 *Roll Circuit*으로 플램과 롤을 연주해요. 네 번의 카운트 뒤에 왼쪽(L)·오른쪽(R) 패드나 키보드 F/J를 눌러요. 각 녹음의 박자에 맞춘 채보와 음원이 앱에 들어 있어 오프라인에서도 플레이할 수 있어요.
  - 두 패드는 같은 어쿠스틱 스네어를 연주해요. 일반 타격, 악센트, 플램은 각각 다른 녹음을 사용해요. 가까이서 받은 스네어 소리에 오버헤드 마이크로 담은 방 울림을 조금 섞었어요. [Virtuosity Drums 원본 녹음과 CC0 라이선스](https://github.com/sfzinstruments/virtuosity_drums/tree/9f04cf9a734527edfbb0a4eee1f674e45bbf71bc)
  - 작은 도트 무대 아래로 왼손(민트색)과 오른손(주황색) 노트가 떨어져요. 두 레인 가운데 숫자로 박을 읽고, 노트가 아래 판정선에 닿을 때 같은 쪽 패드를 누르세요. 맞힌 노트 자리에는 짧은 도트 효과가 남아요.
  - 곡 선택 화면의 **화면 패드 지연 보정**을 열면 클릭 16번에 맞춰 터치 타이밍을 측정할 수 있어요. 슬라이더로 직접 조절한 값도 다음 연주에 적용돼요.
  - 일반 곡 8곡에는 초급·중급·상급 난이도가 표시돼요. 튜토리얼이나 곡을 끝까지 연주하면 해당 Take의 최고 점수와 최고 등급이 각각 저장돼요. 결과 화면과 곡 선택 화면에서 다시 확인할 수 있어요.
- **First Count 튜토리얼**은 곡 스테이지 맨 위에서 시작해요. 먼저 민트색 왼손 패드와 주황색 오른손 패드를 눌러 본 뒤, 1분 동안 음악에 맞춰 번갈아 치기, 두 번씩 치기, 싱글 파라디들을 연주해요. 연주가 끝나면 패턴별로 맞힌 타격을 확인할 수 있어요. **첫 곡 연주하기**를 누르면 초급곡 *Backbeat Steps*의 Take 01이 시작돼요. 튜토리얼을 다시 연주하거나 다른 곡을 골라도 돼요.
- **챌린지 (리듬 게임)**: 32박 이상(패턴을 합쳐서 32박이 될 때까지, 최소 2번 반복) 화면 패드(왼쪽 L, 오른쪽 R)나 iPad 키보드 F/J로 따라 치면 판정해요
  - 전용 무대: 곡 스테이지와 같은 어두운 무대예요. 위에 HUD와 정지 버튼, 그 아래 스티킹 띠와 큰 노트 하이웨이, 하이웨이 바로 아래에 레인과 같은 색의 패드(낮은 화면에서는 옆, 마이크 입력이면 그 자리에 마이크 레벨). 챌린지 동안에는 아래 재생 바를 숨겨서 패드 밑에 다른 버튼이 없어요. 재생 바에 있던 세션 시계는 챌린지가 끝나면 다시 보이고, 좌우 전환은 키보드 ⌘F로만 할 수 있어요. 카운트인(최소 4박)을 숫자로 센 뒤 GO!
  - 판정: Perfect / Good / OK / 손 틀림 / Miss, Good · OK에는 FAST / SLOW 표시, 화면 패드 입력은 판정마다 햅틱. 판정선을 지난 노트는 아직 칠 수 있는 동안(늦은 OK 판정이 끝날 때까지) 화면에 남아요. 화면 패드 지연 보정 값이 있으면 챌린지 무대와 곡 스테이지를 그만큼 옮겨 그려서(양수면 소리보다 늦게, 음수면 이르게), 노트가 판정선에 닿을 때 누르면 정확한 타이밍이에요. 마이크 입력은 소리에 맞춰 그대로 그려요
  - 콤보 10개마다 점수 배수가 올라 최대 ×4, ×4에서는 피버
  - 결과 화면: 정확도로 매기는 S–D 등급, 점수 카운트업, 루디먼트별 별 0–3개(정확도 65% · 85% · 95%)
  - 스피드 사다리: 정확도 90% 이상이면 +5 BPM 단계가 열림
  - 입력 지연 자동 보정
  - 마이크 판정: 실제 연습 패드 타격을 감지해 타이밍을 채점(손 구분 없음, 에코 제거 지원)
- **표기**: 표준 악보(기본. 스네어 오선, 빔 · 잇단음 · 꾸밈음, 음표 아래 스티킹) · 스티킹 · 노트 하이웨이. 하이웨이는 곡 스테이지와 같은 모양이에요. 왼손 네모 · 오른손 동그라미 노트가 판정선으로 내려오고, 가운데 숫자로 박을 읽어요. 연습 화면에서 고르면 표기 카드가 머리줄 아래 남은 화면 높이를 채우고, 노트 속도는 느리게 / 보통 / 빠르게 가운데 골라요. 가로로 돌린 폰처럼 카드가 들어갈 높이가 없는 화면에서는 하이웨이만으로 화면 높이를 채우고, 재생을 시작하면 그 자리로 스크롤해요(루틴 화면의 하이웨이는 높이가 고정이에요)
- **빠른 옵션**: 메트로놈 · 드럼 소리 · 카운트인 · 가속 모드 · 랜덤 · 자동 좌우 전환 · 갭 클릭을 칩으로 켜고 꺼요. 켠 칩은 색을 채우고 끈 칩은 옅게 두어서, 색을 구분하기 어려워도 밝기로 상태를 알 수 있어요
- **손 색**: 악보 · 스티킹 · 하이웨이 · 패드 어디서나 왼손은 민트, 오른손은 주황이에요. 밝은 화면에서는 글자가 잘 읽히도록 같은 계열의 진한 색을 써요
- **타이밍 분석**: 챌린지마다 빠름/늦음 분포, 손별 오차, 약한 음, 루디먼트별 기록 추이 그래프
- **연습 알림**: 매일 정한 시간에 오늘의 챌린지와 연속 기록 알림(이미 연습한 날은 생략)
- **갭 클릭**: 정해진 반복 동안 메트로놈·반주(선택적으로 가이드 소리까지)를 꺼서 혼자 템포를 유지하는 연습
- **루틴**: 여러 루디먼트를 반복 횟수·템포와 함께 이어서 연습. 내장 루틴 6개 + 직접 만들기, 템포 배율
- **진행**: 연습·챌린지·루틴으로 XP와 레벨, 배지 17개, 매일 바뀌는 오늘의 챌린지
- **나만의 루디먼트 에디터**: 8분 · 셋잇단 · 16분 · 6잇단 · 32분 그리드. 기본 루디먼트를 복사해서 수정할 수도 있음
- **기록**: 오늘 / 연속 일수 / 전체 연습 시간, 최근 7일 차트, 루디먼트별 시간과 최고 BPM
- **세션**: 연습 중 화면 켜두기, 자세 알림, 백그라운드 재생
- **키보드 · 페달**: iPhone과 iPad에서 하드웨어 키보드 단축키. 페달 모드를 켜면 블루투스 페이지 넘김 페달(← ↑ Page Up / → ↓ Page Down)에 재생 · 템포 · 탭 · 다음 루디먼트 등을 맡길 수 있어요
- **iPad**: `NavigationSplitView` 2단 레이아웃, 큰 표기와 컨트롤, 모든 방향, 멀티태스킹
- **키보드 단축키**
  - Space: 재생 / 정지
  - ⌘↑ / ⌘↓: 템포 ±1 (⇧ 추가 시 ±5)
  - ⌘T: 탭 템포
  - ⌘F: 좌우 전환

## 다국어

한국어, English, 日本語, 简体中文, 繁體中文, Español, Français, Deutsch, Português (Brasil), Русский를 지원해요. 지원하지 않는 언어를 쓰는 기기에서는 영어로 표시돼요.

- 화면 문구는 `String(localized: "한국어 원문")`으로 쓰고, 번역은 `Rudimo/Localizable.xcstrings`(String Catalog)에 있어요. 마이크 권한 문구는 `Rudimo/InfoPlist.xcstrings`에 있어요.
- 문구를 추가하거나 바꾼 뒤에는 `python3 Scripts/check_localizations.py`를 실행해 누락된 번역과 형식 지정자(`%lld`, `%@`) 불일치를 확인하세요.
- 문구 안에 들어가는 문자열 값은 스크립트의 `STRING_EXPRS`에 추가해야 해요. 정수는 `%lld`, 문자열은 `%@`로 키가 만들어져요.
- 루디먼트 이름(Single Paradiddle 등)은 국제적으로 쓰이는 영어 명칭이라 번역하지 않아요.
- 루디먼트 설명(`Model/RudimentGuide.swift`)은 패턴에 맞춰 쓴 문구예요. 패턴을 바꾸면 설명도 확인하세요. 한국어 원문이 형식 문자열로 읽히는 카탈로그 키가 되므로 `%`와 큰따옴표는 쓰지 않아요.

## 출시 자료

`fastlane/metadata/`에 10개 언어의 App Store 이름 · 부제 · 키워드 · 설명 · 지원 URL · 개인정보처리방침 URL이 있고, `fastlane/metadata/review_information/notes.txt`에 심사 메모(마이크 · 백그라운드 오디오 확인 방법)가 있어요. `fastlane/PRIVACY.md`에는 App Store Connect 개인정보 항목 답변이 있어요.

지원 페이지와 개인정보처리방침은 공개 저장소 [rnfxl92/rudimo-site](https://github.com/rnfxl92/rudimo-site)의 GitHub Pages(https://rnfxl92.github.io/rudimo-site/)에 있어요. 앱의 데이터 처리 방식이 바뀌면 그 페이지도 함께 고쳐야 해요.

### 스크린샷

`Scripts/screenshots/capture.py`가 시뮬레이터에서 한 기기 · 한 언어의 스크린샷 6장(챌린지 무대, 결과, 악보, 기록 추이, 라이브러리, 진행)을 찍어 `fastlane/screenshots/<언어>/`에 저장해요. 매번 같은 연습 기록(`demo_data.py`)과 기본 설정에서 시작하고, 챌린지는 자동으로 연주돼요. 피버 중 HUD 숫자가 굴러가지 않는 프레임을 골라 써요.

```sh
xcodebuild -project Rudimo.xcodeproj -scheme Rudimo -derivedDataPath DerivedData \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro Max' build
python3 Scripts/screenshots/capture.py --udid <iPhone 17 Pro Max UDID> --device iphone --lang ko
python3 Scripts/screenshots/capture.py --udid <iPad Pro 13-inch UDID> --device ipad --lang ko
python3 Scripts/screenshots/capture.py --udid <iPhone Duo UDID> --device duo --lang ko
```

- 기기: iPhone은 6.9"(1320×2868, iPhone 17 Pro Max), iPad는 13"(2064×2752)여야 App Store 규격과 맞아요.
- iPhone Duo는 접힌 채로 찍어요. 앱이 커버 디스플레이에 떠 있으니 그 화면(1398×2034)을 `iPhoneDuo-`로 시작하는 이름으로 저장해요. 안쪽 디스플레이는 접혀 있는 동안 검게 나와요.
- 필요한 것: [idb](https://fbidb.io), Pillow(`pip install pillow`).
- `--lang`에는 `ko en ja zh-Hans zh-Hant es fr de pt-BR ru`를 쓸 수 있어요. 버튼은 String Catalog의 번역으로 찾아요.
- Debug 빌드에만 있는 실행 인자를 써요. `-autoplayChallenges`는 챌린지를 자동으로 연주하고, `-screenshotRudiment <id>`는 그 루디먼트를 연 채로 시작해요.
- 언어를 바꾸면 시뮬레이터를 재부팅해요(상태 표시줄 날짜도 그 언어로 나오게). 챌린지 무대와 결과 화면만 다시 찍으려면 `--only stage`를, 나머지 네 화면만 다시 찍으려면 `--only screens`를 붙이세요. HUD가 또렷한 프레임이 없으면 챌린지를 최대 네 번까지 다시 연주해요.
- 챌린지 무대의 HUD와 하이웨이 위치는 접근성 식별자(`hud-score`, `hud-judgment`, `hud-combo`, `note-highway`)로 찾아요. 무대 배치를 바꿔도 좌표를 다시 잴 필요가 없어요.
- 화면마다 그 화면에만 있는 요소(라이브러리의 곡 스테이지 버튼, "내 진행" · "최근 기록" · "챌린지 결과" 제목)가 보일 때만 그 이름으로 저장해요. 탭이 빗나가 다른 화면이 떠 있거나, 화면에 아무것도 없거나(펼친 Duo의 커버 디스플레이는 꺼져 있어요), 크기가 기기와 다르거나, idb · simctl이 응답하지 않으면 저장하지 않고 멈춰요.
- iPad는 여섯 화면 모두에 사이드바(라이브러리)가 보여요. 라이브러리 모양을 바꿨다면 iPad는 `05-library`만이 아니라 여섯 장을 다 다시 찍으세요.
- 스크립트의 테스트는 시뮬레이터 없이 돌아요: `python3 -m unittest discover -s Scripts/screenshots`.

## 빌드

`Rudimo.xcodeproj`를 열고 `Rudimo` 스킴을 실행하세요. 테스트는 `RudimoTests`에 있습니다.
실기기에서 실행하려면 Signing & Capabilities에서 Team을 지정해야 합니다.

## 구조

오디오 엔진은 로컬 Swift 패키지 `Packages/RudimoAudio`에 있어요. 렌더 스레드는 메모리 할당이 없어야 하는데, 최적화 없이 빌드한 Swift 코드는 일반적인 값 변경에도 할당을 해요. 그래서 이 패키지는 Debug 빌드에서도 항상 `-O`로 컴파일돼요.

```
Packages/RudimoAudio/            오디오 엔진 패키지 (항상 최적화 빌드)
  Stroke.swift, PracticeTypes.swift  손 · 스트로크 · 설정 기본 타입
  SequencerCore.swift            시퀀서 / 믹서 (렌더 중 할당 없음)
  RealtimeBridge.swift           메인 ↔ 오디오 스레드 메시지 교환 (오디오 스레드는 잠금을 기다리지 않음)
  RequestedSettings.swift        요청한 템포 · 리드와 시퀀서가 스스로 바꾼 값(가속 · 자동 좌우 전환) 구분
  PracticeEngine.swift           AVAudioEngine 래퍼, 마이크 입력
  OnsetDetector.swift            마이크 타격 감지 (순수 DSP)
  Groove.swift, SoundBank.swift  반주 · 소리 합성
Rudimo/
  App/RudimoApp.swift            앱 진입점, 루트 SplitView
  Model/Rudiment.swift           Rudiment 모델, 패턴 표기 파서
  Model/RudimentLibrary.swift    내장 루디먼트 정의
  Model/RudimentGuide.swift      내장 루디먼트 설명(소개 · 연주 방법 · 연습 팁)
  Model/PracticeSettings.swift   연습 설정(UserDefaults)
  Model/UserLibrary.swift        사용자 루디먼트 · 기록(JSON, Application Support)
  Model/PracticeController.swift UI ↔ 오디오 엔진 연결
  Model/PracticeSegments.swift   연습 시간 집계(루디먼트 · 템포 구간별)
  Model/RudimentEditorModel.swift 에디터 그리드 모델
  Model/ScoreKeeper.swift        챌린지 판정 · 점수
  Model/GameSession.swift        챌린지 · 지연 보정 한 판의 진행(HUD · 결과), 오디오 · 화면과 분리
  Model/TimingAnalysis.swift     챌린지 타이밍 분석
  Model/PracticeReminder.swift   연습 알림(로컬 알림)
  Model/Routine.swift            루틴 모델과 내장 루틴
  Model/Progress.swift           XP · 레벨 · 배지 · 오늘의 챌린지
  Views/                         SwiftUI 화면
```

내장 패턴 표기법(`RudimentLibrary`): 토큰은 공백으로 구분합니다. `R` / `L`은 손, `.`은 쉼표, `>`는 악센트, 앞에 붙는 `f` / `d`는 플램 / 드래그, 뒤에 붙는 `z`는 버즈, `*n`은 음 길이(n단위)입니다.
예: 16분음표 단위의 `"fR> L R R fL> R L L"`는 Flam Paradiddle입니다.

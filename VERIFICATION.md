# ClassicChat v1.0.0 후보 검증

정식 출시 대기 중입니다. [출시 기준](MILESTONES.md)과 아래 v0.1.0 미확인 항목을 함께 적용합니다.

## 실제 포인터 기반 모니터 선택

Windows 빌드 26300에서 ./tests/dual-screen.ps1로 두 번째 화면에 숨겨진 WebView2 미니 창을 배치했다. 마우스를 움직이지 않고 실제 포인터 기반 재호출을 실행하자 첫 화면 (740,448)로 옮겨졌다. 같은 화면에서 (60,42)로 변경하고 재호출하자 해당 위치가 유지됐다. 실제 전역 단축키 입력과 전경 전환, 혼합 배율, 화면 분리까지 확인한 것은 아니다.

[ARM64 포커스 실패 기록](https://github.com/stack1245/ClassicChat/actions/runs/51285829987)의 125% 및 150% 모두 종료 시점에 미니 창은 표시 중이고 최소화되지 않았으며 전경은 WindowsTerminal이었다. 최초 포커스 이동 원인은 미확정이다. 제품의 외부 창 포커스 보호 동작은 유지했다.

## dbc9103 입력란 안내 문구와 초안 구분

[진단 검사](https://github.com/stack1245/ClassicChat/actions/runs/51284480077)에서 붙여넣기 실패 직후 17자 접근성 텍스트가 입력란 이름 또는 도움말과 일치했고 실제 값은 비어 있었다. 기존 초안 손실로 판정할 근거는 없다. 포커스와 편집 가능 상태를 확인하고 빈 안내 문구일 때만 Ctrl+A 없이 붙여넣는다. 기존 초안 교체와 취소 후 원문·선택·복사 검사는 유지한다.

[고정 후보 e1271d8 로그인 전 검사](https://github.com/stack1245/ClassicChat/actions/runs/51285829994)는 통과했다. [별도 통합 실행](https://github.com/stack1245/ClassicChat/actions/runs/51285829987)은 ARM64 125%·150% 미니 창 재호출 후 포커스와 Google·Apple 메인 창 제공자 입력 확인에서 실패했다. 이 실행에서 관측된 최초 입력란 8개는 빈 안내 문구였고 4개는 22자 실제 값이었다. 테스트만 수정했으며 실패 원인은 확정되지 않았다.

## Windows 실물 듀얼 모니터 배치 검사

테스트 전용 변경 5d08619의 [Windows 네이티브 4/4](https://github.com/stack1245/ClassicChat/actions/runs/51281547561), [통합 19/21](https://github.com/stack1245/ClassicChat/actions/runs/51281547651). ARM64 Google 미니 창에서 제공자 문서를 확인하지 못했다. Apple 미니 창 검사에 선행하는 메인 창에서 최초 붙여넣기 후 17자가 그대로 남았고 클립보드 기대값 22자는 유지됐다. 고정 후보 e1271d8은 변경하지 않았다.

Windows 빌드 26300에서 ./tests/dual-screen.ps1 통과. 각 1920×1080, 작업 영역 1920×1032, 배율 100%인 화면 두 대에 별도 WebView2 프로필의 숨겨진 테스트 창을 배치했다. 실제 제품의 apply_layout으로 1→2→1 이동 시 크기는 440×572이고 좌표는 (740,448)→(2660,448)→(740,448)이었다. 각 화면에서 작업 영역 기준 (40,30)으로 옮긴 뒤 현재 화면 재호출과 복구 로직을 거쳐도 위치가 유지됐다. 로컬 Rust 23건 통과, 기본 제외 2건 중 듀얼 모니터 검사를 별도로 실행했다. fmt와 Clippy 통과.

대상 화면을 직접 지정한 검사다. 실제 단축키와 커서 기반 화면 선택, 혼합 배율, 모니터 물리 분리, 원본 앱 동시 비교는 미검증이다. 로컬 Hyper-V 목록은 권한 부족으로 확인하지 못했다.

## 72918ef Windows 맞춤법 제안 재검증

[네이티브 검사 4/4](https://github.com/stack1245/ClassicChat/actions/runs/51280040683). Windows x64·ARM64 모두 WebView2가 필터 적용 전 제안 3개를 제공했고 앱 메뉴 첫 세 항목에 모두 유지됐다. 첫 제안으로 helllo를 hello로 바꾸고 끝 공백을 유지했다. 두 아키텍처에서 선택 영역 검사와 일반 네이티브 검사가 통과했다.

기존 ARM64 실패 때는 첫 항목이 emoji였다. 테스트에서 사전 초기화 대기를 2초에서 5초로 늘리고 커서 위치와 첫 명령을 확인한 뒤에만 선택한다. 제품 실행 코드는 e1271d8과 같다. 이전 실패 당시 필터 적용 전 자료가 없어 원인은 확정하지 못했다. 로컬 Rust 23건 통과, 1건 제외, Clippy 경고 없음.

## e1271d8 창 설정 복구 및 설치본 재검증

[통합 21/21](https://github.com/stack1245/ClassicChat/actions/runs/51276017200). 창 상태 파일 전체가 플러그인에서 읽히고 해당 창의 너비와 높이가 양수일 때만 저장값을 인정한다. macOS 15 Intel과 Apple Silicon에서 불완전한 메인 창 정보와 정상 미니 창 정보를 함께 넣은 뒤 최초 하단 중앙 배치와 이동·크기 변경 후 재시작 복원을 확인했다. 테스트의 창 상태 저장은 UI 스레드에서 수행한다. 로컬 Rust 23건 통과, 1건 제외, fmt·Clippy·actionlint 통과.

ba2969c에서 원본 커밋과 압축 파일 해시를 고정했다. [Windows 메뉴 4/4](https://github.com/stack1245/ClassicChat/actions/runs/51278536907), [로그인 취소·초안 및 제공자 입력 화면 8/8](https://github.com/stack1245/ClassicChat/actions/runs/51278536886), [업그레이드·재설치 4/4](https://github.com/stack1245/ClassicChat/actions/runs/51278536800). 아티팩트 17639430541의 ZIP SHA256과 EXE 2종·Universal DMG의 SHA256SUMS.txt 일치를 로컬에서 확인했다. EXE 두 개 모두 미서명이다.

[별도 Windows 네이티브 검사 3/4](https://github.com/stack1245/ClassicChat/actions/runs/51273126835)에서 ARM64 맞춤법 제안 명령 검사가 실패했다. 실제 계정 대화와 세션, 최소 OS·다중 모니터 실기 검증 및 원본 대조가 남았다. 정식 릴리스는 게시하지 않았다.

## 4bad124 Windows 로그인 취소와 초안 검사

[통합 20/21](https://github.com/stack1245/ClassicChat/actions/runs/51270065752). Windows x64·ARM64 설치 검사와 macOS 15 두 아키텍처, 패키지 생성이 통과했다. ARM64 Google 메인 검사에서 최초 붙여넣기 후 5초 동안 편집기 내용이 기존 17자 그대로였다. 클립보드는 기대한 22자와 일치하고 브라우저와 필드에 포커스가 있었다. 로그인 취소 전 실패로 초안 유실 여부를 판단할 수 없다.

[고정 a459948 로그인 검사 7/8](https://github.com/stack1245/ClassicChat/actions/runs/51270066022). x64 Google 미니 검사에 선행하는 메인 창에서 Escape 전송 후 이메일과 제공자 버튼이 남았다. [별도 메뉴 4/4](https://github.com/stack1245/ClassicChat/actions/runs/51267507909).

[직전 실행](https://github.com/stack1245/ClassicChat/actions/runs/51267507910)에서 확인한 WindowsTerminal 개입에 대응해 ARM64 로그인 테스트 초기 관찰 시간을 최소 30초로 설정했다. 복사 직전 키 해제와 클립보드 상태를 검사하고, 입력이 전혀 전송되지 않았을 때만 터미널 개입과 원문·선택 상태를 확인한 후 포커스를 복구해 복사한다. 입력 재전송이나 원문 복원은 하지 않는다. 제품 코드 변경은 없으며 실제 계정 검증은 남아 있다.

## 59f6adb macOS 첫 표시 위치 보정

[이전 실행](https://github.com/stack1245/ClassicChat/actions/runs/51260549398)에서 1024×684 작업 영역의 미니 창 y가 예상 125 대신 122였다. 첫 표시 600ms 후 화면과 창 위치·크기가 그대로일 때만 작업 영역을 다시 읽고 하단 중앙을 맞춘다. Dock 변화가 원인이었는지는 확정하지 못했다.

[새 빌드 16/21](https://github.com/stack1245/ClassicChat/actions/runs/51262233201). macOS 15 Intel·Apple Silicon 각각 3개 프로필의 첫 실행과 재시작 6/6 통과. Windows ARM64 100%·150%에서 Reload 전 메인 문서 3개 중 ChatGPT 이름이 0개였다. ARM64 Apple 검사 중 로그인 취소 후 양식 잔류와 초안 복사 불일치가 각각 발생했고 macOS Intel에서 Google 입력 화면 진입을 확인하지 못했다. [별도 Windows 네이티브 검사](https://github.com/stack1245/ClassicChat/actions/runs/51262233878)에서도 ARM64 선택 영역 및 x64 입력창 검사가 실패했다. 로컬 cargo test --locked 22개 통과, 1개 제외, Clippy 경고 없음.

기존 a459948 설치본의 [메뉴 재검사 4/4](https://github.com/stack1245/ClassicChat/actions/runs/51261896757)가 통과했다. 이 결과는 59f6adb의 검증을 대체하지 않는다.

## a459948 후보와 재검사

[통합 21/21](https://github.com/stack1245/ClassicChat/actions/runs/51257174519). Windows x64·ARM64 및 macOS 15 Intel·Apple Silicon에서 검사했다. tests/candidate.json에 커밋과 ZIP SHA256을 고정했다. 로컬에서 EXE 2종과 Universal DMG의 SHA256SUMS.txt 일치를 확인했다. Windows 미서명, macOS 임시 서명이며 배포 공증은 미확인이다.

[Windows 네이티브 4/4](https://github.com/stack1245/ClassicChat/actions/runs/51254885690)에서 두 아키텍처의 인증 팝업 소유 창과 표시 순서, 로그아웃 시 시험 쿠키·localStorage·IndexedDB 삭제를 확인했다. 실제 계정 인증과 대화, 최소 OS 및 다중 모니터 실기 대조는 남아 있다.

동일 후보의 [업그레이드·재설치 4/4](https://github.com/stack1245/ClassicChat/actions/runs/51260549516), [로그인 전 입력 화면 8/8](https://github.com/stack1245/ClassicChat/actions/runs/51260549422). Windows 메뉴는 [첫 검사 4/4](https://github.com/stack1245/ClassicChat/actions/runs/51259351288) 후 [재검사 2/4](https://github.com/stack1245/ClassicChat/actions/runs/51260549385)에서 ARM64 두 건이 Reload 전 문서 준비를 기다리다 시간 초과됐다. 준비 대기만 45초로 늘리고 문서 수 진단을 추가했다. Reload 전후 문서 식별자 검사는 유지한다.

## d532ffa Windows 인증 팝업 소유 관계와 표시 순서

허용된 새 창을 만들 때 Windows에서 요청한 웹뷰의 창을 소유 창으로 지정한다. 메인과 항상 위에 있는 미니 창에서 각각 auth.openai.com 팝업을 열어 GW_OWNER가 요청 창과 같은지, 해당 창 위에 팝업이 표시되는지 확인했다. [Windows 네이티브 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51252040677)에서 세 작업 모두 통과했다. 소유 관계, 인증 원본 이동, 모의 복귀와 로그아웃 정리는 x64에서 검사했다. ARM64는 선택·복사 검사만 실행했다. 로컬 Clippy와 Rust 검사 22건 통과, 네이티브 전용 1건 로컬 제외.

[통합 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51252040914)에서 21개 중 17개가 통과했다. Windows x64, ARM64 100%, macOS 15 Intel·Apple Silicon 창과 WebKit, 세 설치 파일과 체크섬 검증, Windows 로그인 진입 8건 중 7건이 통과했다. ARM64 125·175%에서 트레이 새로고침 전 두 채팅 문서 확인, 150%에서 외부 편집기 초기 포커스가 시간 초과됐다. ARM64 Google 미니 경로는 첫 메인 창에서 접근 확인 페이지가 관측돼 입력란을 찾지 못했다. 해당 검사는 제공자 선택까지 진행되지 않았다. 실제 계정 인증과 세션 복원, ARM64 팝업 소유 관계는 확인되지 않았다. 정식 릴리스와 후보 지정은 변경하지 않았다.

## 000683b Windows 키 입력과 전경 전환 추적

[동일 패키지 통합 검사 51249481366](https://github.com/Stack1245/ClassicChat/actions/runs/51249481366)에서 21개 작업 중 18개가 통과했다. Windows x64 및 ARM64 100·125·150·175% 설치·창 검사, Windows x64 로그인 진입 네 건, ARM64 미니 창 로그인 진입 두 건, macOS 15 Apple Silicon 창 검사 및 두 아키텍처 WebKit 검사, 세 설치 파일 빌드와 체크섬 검증이 통과했다.

- Windows ARM64 Google 메인 검사에서 Escape 전송은 시작 후 14.626초, WindowsTerminal 전경 전환은 16.823초였다. 이후 복사 전 전체 선택 단축키 호출에서 예외가 발생했다.
- Windows ARM64 Apple 메인 검사에서는 로그인 취소 후 초안을 복사하고 15.193초에 제공자 버튼을 호출했다. 15.818초에 WindowsTerminal이 전경이 됐다. Apple 문서와 계정 입력란은 확인되지 않았다. 전경 전환이 제공자 페이지 로드 실패의 원인인지는 미확정이다.
- macOS 15 Intel에서 메인 창의 Google 로그인 제공자 원본 주소에 도달하지 못했다. 실제 인증과 재시작 후 세션 유지는 별도 미검증이다.

검사 전용 변경으로 Windows 입력 이벤트에 키보드 배열의 스캔 코드를 포함했다. 입력란과 브라우저의 포커스를 함께 확인한 뒤 Escape를 한 번만 전송한다. 앱 전경 이력은 격리된 Windows 실행기에서만 최대 24개 전환과 검사 시점을 보관한다. 초안 내용이나 계정 정보는 기록하지 않는다. [이전 실행](https://github.com/Stack1245/ClassicChat/actions/runs/51246930616)에서는 x64에서 외부 창 전환 없이 Escape 후에도 로그인 창이 남았으므로 간헐적 취소 문제는 해결로 판정하지 않았다. 지정 후보는 유지했다.

## e9229bb 동일 후보 패키지의 로그인 진입 및 창 복원

통합 검사에 Windows 로그인 진입 8건을 추가했다. 패키지 작업이 업로드한 보관 파일 ID로 내려받고 SHA256SUMS.txt 자체의 SHA-256 및 해당 아키텍처 설치 파일 해시를 대조한 후 실행한다. 별도의 지정 후보 검사와 수동 실행은 기존 성공 실행의 보관 파일을 사용한다. WindowsTerminal이 전경을 가져간 ARM64 로그인 검사에서만 원문을 먼저 검증한 후 입력란 포커스를 다시 요청할 수 있다. 이 경우 경고를 남기며 자동 복원의 증거로 쓰지 않는다. 외부 편집기 복귀 검사에는 이 처리가 없다.

[통합 실행 51238644760](https://github.com/Stack1245/ClassicChat/actions/runs/51238644760)은 21개 작업 중 18개 통과했다. Windows x64, ARM64 100·125·175%, macOS 15 Intel·Apple Silicon의 창과 WebKit, 세 설치 파일 빌드, 체크섬 생성 및 재다운로드 대조가 통과했다. 보관 파일 SHA-256은 `2fb60b6b15b324f096e690cfdcfa5a45e1e158c5d10ea9465cdec19fa2771ff4`이다.

- ARM64 150% 외부 편집기 복귀 시 미니 창 숨김, 원문, 커서 위치 4 및 선택 길이 0은 일치했다. WindowsTerminal이 전경이어서 편집기 포커스 검사는 실패했다.
- x64 네 건과 ARM64 Apple 두 건에서 로그인 진입 검사가 통과했다. ARM64 Google 메인 경로는 앱 웹뷰가 활성 상태였으나 Escape 입력 후에도 로그인 제공자 두 개와 이메일 입력란이 남았다. Google 미니 경로는 초안 붙여넣기 단축키 호출에서 예외가 발생했다. 실제 인증이나 재시작 후 세션 유지는 확인하지 않았다.
- [이전 실행 51232942028](https://github.com/Stack1245/ClassicChat/actions/runs/51232942028)에서 로그인 외 13개가 모두 통과했으나 해당 실행의 ARM64 로그인 네 건은 실패했다. 실행 간 결과를 합산하지 않았다. 지정 후보 및 릴리스는 변경하지 않았다.

## 591930c 창 복귀 및 로그인 취소 검증

Windows 검사 실행기가 전경 창에서 앱을 직접 실행한다. 외부 편집기로 복귀하는 동안 메시지를 처리하며 미니 창 숨김, 편집기 포커스, 원문과 커서 또는 세 글자 선택 범위가 250ms 연속 유지되는지 확인한다. [9564a10 통합 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51222974100)에서 x64와 ARM64 100·125·150·175%가 모두 통과했다. macOS 두 환경의 첫 실행·재시작 단계가 시간 초과됐다.

macOS 검사 시작 시점을 Tauri Ready 이벤트로 옮기고 초기화, 창 배치, 저장, 종료 중 멈춘 단계를 기록하도록 했다. [e526869 통합 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51224833156)에서 macOS 15 Intel·Apple Silicon 창 및 WebKit, Windows x64와 ARM64 125·150%, 빌드와 패키지 검증이 통과했다. ARM64 100%에서 메인 중복 호출 후 원래 브라우저 포커스 확인이 실패했다. 175%에서는 Windows Terminal이 전경인 상태로 미니 창의 포커스 유지 검사가 실패했다. 13개 중 11개 통과로 이전 실행과 합산하지 않았다.

[기존 후보 로그인 진입 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51228548254)는 8개 중 5개 통과했다. x64 네 건과 ARM64 Apple 미니 진입이 통과했다. ARM64 Google 미니 및 Apple 메인 검사에서는 메인 로그인 취소 후 Windows Terminal이 전경이었으나 접근성 API로 확인한 초안은 원문과 일치했다. 포커스와 복사까지 확인하지 못해 실패로 유지했다. ARM64 Google 메인은 앱과 웹뷰가 입력 포커스를 보유한 상태에서 Escape 입력 후에도 로그인 제공자 두 개와 이메일 필드가 남았다. 이 검사는 실제 계정 인증이나 재시작 후 로그인 유지까지 확인하지 않는다.

## 7bd648d Windows 호출 전 창 복원과 macOS 붙여넣기

Windows에서 단축키로 미니 창을 열기 전에 전경 창 핸들, 프로세스와 스레드 ID를 기억한다. 활성 미니 창을 숨길 때 이전 대상의 식별자와 표시 상태, 최소화 여부를 확인하고 포커스 복원을 요청한다. 미니 창이 포커스를 잃거나 닫히면 기록을 지운다. 외부 편집기의 텍스트와 선택 내용은 앱에서 읽지 않는다.

[통합 검사 51218824875](https://github.com/Stack1245/ClassicChat/actions/runs/51218824875)에서 13개 작업 중 11개가 통과했다. Windows x64 설치, ARM64 100·150%, macOS 15 Intel·Apple Silicon 창과 WebKit, 세 패키지 빌드 및 체크섬과 보관 파일 검증이 통과했다. ARM64 125%는 최초 메인 웹뷰 포커스 안정화, 175%는 외부 편집기에서 네 번째 위치부터 세 글자를 선택한 상태로 복귀하는 복합 조건에서 실패했다. 이 조건은 창 숨김, 포커스, 초안 및 선택 범위를 모두 검사하므로 어느 하나가 원인인지 단정할 수 없다. 로컬 Rust 22건과 Clippy 통과, 네이티브 전용 1건 로컬 제외.

macOS 합성 PNG 검사는 고정 대기 대신 매번 요청한 WKNavigation 완료와 입력란 포커스를 확인한다. Windows 트레이 검사는 소유 프로세스가 일치하는 표시 중인 메뉴를 찾는다. 탐색기에서 아이콘을 식별할 수 있으면 실제 우클릭을 사용하고 그 외에는 앱의 알림 콜백을 호출한다. 개별 실행에서 물리 클릭이 사용됐는지는 별도 로그 확인이 필요하다.

기존 지정 패키지의 [메뉴 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51216419838)와 [로그인 진입 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51216420071)는 별도 실행이다. 메뉴 검사는 통과했으나 로그인 진입은 전경 창 전달 등에서 실패했다. 실제 계정 인증 및 세션 유지와 신규 후보의 검증은 남아 있다. 후보 지정과 정식 배포는 변경하지 않았다.

## 37474d2 Windows 창 복원과 배율별 설치 검사

활성 미니 창을 숨긴 뒤와 숨겨진 채팅 창을 다시 표시한 뒤 250ms 후에 포커스를 확인한다. Windows가 해당 창을 전경으로 선택했고 창이 보이며 최소화되지 않았고 창 프레임 자체에만 포커스가 있을 때 WebView2에 포커스를 넘긴다. 외부 창을 비활성화하거나 숨은 메인 창을 열지 않는다. 로컬 Clippy 및 Rust 검사 22건 통과, 네이티브 전용 1건은 로컬 제외.

ARM64 검사 실행기는 모니터별 DPI를 사용한다. [175% 실행](https://github.com/Stack1245/ClassicChat/actions/runs/51198757396)에서 168 DPI를 관측했다. 단축키 재호출 후 다음 키 입력 전에 같은 웹뷰의 포커스를 100ms 간격으로 5회 확인한다. [최신 통합 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51202756110)에서 ARM64 125·150·175%는 통과했다. 100%는 최초 포커스 확인 후 Invoke-ClassicMenu 단계에서 실패했다. macOS 15 Apple Silicon WebKit 검사는 종료 코드 134로 끝났다. 이전 배율별 실행과 합산해 통과 처리하지 않았다.

별도 [Windows 메뉴 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51202755850)는 통과했고 [로그인 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51202755758)는 실패했다. 두 검사는 tests/candidate.json에 지정된 기존 패키지 51098623871을 대상으로 했다. 신규 후보 교체와 정식 릴리스는 진행하지 않았다.

## 1d67513 Windows 맞춤법 제안과 교정

[Windows 네이티브 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51191092186)에서 x64와 ARM64 모두 영어 입력란에 키보드로 `helllo `를 입력하고 단어 안으로 커서를 이동했다. 앱의 메뉴 필터를 거친 후 맞춤법 명령 세 개가 편집 명령 앞에 남았다. WebView2가 표시한 메뉴에서 Home과 Enter로 첫 제안을 선택한 결과 입력값은 끝 공백을 포함한 `hello `와 일치했다. 두 환경 모두 `Spelling unchanged=false corrected=true`를 기록했다.

표시 전 제안 문구가 비어 있어 명령 번호만 지정한 이전 실험에서는 교정되지 않았다. 이번 검증은 격리된 Windows 환경의 영문 예제에 한정하며 한국어 사전, 로그인 후 실제 대화 입력란, 원본 앱과 메뉴 외관 비교는 포함하지 않는다. 제품 메뉴 코드는 그대로 유지했다. 로컬 Clippy 경고 0건, Rust 검사 22건 통과, 네이티브 전용 1건은 로컬에서 제외했다.

## 9bbf37a Windows 원본 이미지 저장

[Windows 네이티브 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51187978084)에서 x64와 ARM64의 선택·복사·저장 검사 및 일반 네이티브 검사가 모두 통과했다. 로컬 HTTP 서버에서 제공한 4×3 PNG를 90×90으로 표시한 뒤 WebView2 메뉴의 이미지 복사와 다른 이름으로 저장 명령을 실행했다. 클립보드와 디스크에 저장된 PNG 모두 원본 크기와 12개 픽셀의 RGB 값이 일치했다.

격리된 GitHub 호스팅 환경에서 앱 또는 WebView2 소유의 저장 창을 찾고 파일명 입력란의 포커스를 확인했다. 키보드로 임시 경로를 입력한 뒤 값을 다시 읽고 Enter로 확정했다. 접근성 API 대체 경로도 있으므로 두 환경에서 동일한 입력 경로를 사용했는지는 별도로 판정하지 않았다. 실제 계정의 대화 이미지, 메뉴의 시각적 일치, 맞춤법 제안은 이 검사 범위에 포함되지 않는다. 로컬 Clippy 경고 0건, Rust 검사 22건 통과, 네이티브 전용 1건은 로컬에서 제외했다.

## c60c7a6 Windows 실행 취소와 원본 이미지 복사

WebView2가 실행 취소 명령을 제공하지 않는 새 입력란에는 비활성 Undo와 구분선을 추가했다. 편집 기록이 있으면 기존 브라우저 명령을 사용한다. [Windows x64·ARM64 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51171322041)에서 편집 전의 비활성 상태와 편집 후 명령이 한 개만 나타나는 것을 검증하고, 선택한 문자열을 실제 키 입력으로 교체한 뒤 메뉴 명령으로 원문을 복원했다.

[5588f50 네이티브 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51177759087)에서 두 아키텍처 모두 로컬 테스트 페이지의 4×3 PNG를 90×90으로 표시하고 이미지 복사 명령을 실행했다. Windows 클립보드의 CF_DIB 크기와 12개 픽셀의 RGB 값이 원본과 일치했다. 오프라인 페이지 보안 정책은 변경하지 않았다. x64 캡처 검사에서는 편집 가능 상태와 포커스를 확인한 뒤 선택한 문자열이 PNG 첨부 이후에도 유지됐다. 이미지 저장 대화상자와 맞춤법 제안은 미검증이다.

로컬 Rust 22건과 Clippy가 통과했다. [설치 및 패키지 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51171321956)는 macOS 15 양쪽 아키텍처, Windows x64와 ARM64 150·175%, 패키지 검증이 통과했다. ARM64 100%에서 최소화 및 중복 실행 전 메인 웹뷰 포커스, 125%에서 테스트 실행기 활성화가 실패했다.

## c546a5f Windows 채팅 우클릭 메뉴

Windows Classic 1.2026.190의 대상별 메뉴 구성을 대조했다. 메인·미니 창의 https://chatgpt.com 프레임에서 WebView2 기본 명령을 재사용한다. 인증 제공자 화면은 변경하지 않는다. [기본 명령 조사](https://github.com/Stack1245/ClassicChat/actions/runs/51164588318) 후 [Windows x64·ARM64 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51168562520)에서 격리된 페이지에 Windows 메뉴 키를 보내 동일한 필터를 실행했다.

- 빈 영역과 내부 링크에는 명령이 없었다. 선택한 글과 외부 링크는 각각 복사 명령 하나만 남았고 실제 클립보드의 문자열과 URL을 확인했다.
- 이미지는 복사, 다른 이름으로 저장 순서였다. 선택된 입력란은 이모지, 구분선, 잘라내기, 복사, 붙여넣기, 전체 선택 순서였다. WebView2가 실행 취소 명령을 제공하지 않은 입력란에는 별도의 비활성 실행 취소 항목을 추가하지 않았다. 이미지 파일 저장, 맞춤법 제안 및 실제 사이트의 메뉴 외관은 미검증이다.
- 로컬 Rust 22건과 Clippy 통과. [통합 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51168562467)는 macOS 15 Intel·Apple Silicon 창과 WebKit, Windows x64 및 ARM64 150% 설치, 패키지 검증이 통과했다. ARM64 100% 중복 실행 후 포커스와 125·175% 테스트 실행기 활성화는 실패했다.

## 5780450 Windows 메인 창과 미니 창의 배율 동기화

Windows Classic 1.2026.190의 배율 변경 간격과 상·하한, 새 미니 창의 배율 상속을 확인했다. Windows 채팅 창에서 Ctrl과 더하기·빼기·0을 조합하면 50~500% 범위에서 10%포인트 단위로 두 창이 함께 확대·축소되거나 100%로 초기화된다. 로컬 Rust 21건과 Clippy가 통과했다.

[Windows 네이티브 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51162977223)에서 x64·ARM64 모두 키 입력으로 메인 창을 110%로 확대한 후 생성한 미니 창의 배율과 두 창의 100%, 90%, 초기화 결과를 웹뷰의 devicePixelRatio로 검증했다. [이전 실행](https://github.com/Stack1245/ClassicChat/actions/runs/51157020805)의 Alt+Space 기록 단계에서 시간 초과가 발생해 다음 기록을 시작하기 전 미니 창이 실제로 포커스를 얻고 다시 반납하는지 검사했다.

[통합 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51160487268)는 macOS 15 양쪽 아키텍처의 창·WebKit, Windows x64와 ARM64 100·150% 설치 및 패키지 검증을 통과했다. ARM64의 Windows 디스플레이 배율 125·175%에서 테스트 실행기가 hosted-compute-agent에 가려졌다. 앱 내부의 웹 콘텐츠 배율 검증과 구분한다.

## 740036e Windows 미니 창 닫기와 초안 보존

Windows Classic 1.2026.190은 메인 창과 미니 창에 공통 닫기 처리를 적용한다. Windows 미니 창을 닫아도 웹뷰가 유지되도록 변경했다. 명시적 로그아웃은 미니 창을 제거하며, 메인 창의 기존 종료 설정은 유지한다.

[네이티브 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51155190348)에서 Windows x64와 ARM64의 격리된 메인·미니 창에 WM_CLOSE를 보내고 다시 열었다. textarea와 contenteditable 모두 닫기 전후 동일한 창 핸들, 한글·이모지 초안, 선택 범위와 복사 결과를 확인했다. x64 실제 ChatGPT 입력란에서도 미니 창을 닫고 다시 열자 같은 입력 요소와 미전송 초안, 마지막 글자 선택이 유지됐다. 로그아웃 후 미니 창 제거도 통과했다. 실제 계정 인증이나 메시지 전송은 포함하지 않는다.

로컬 Rust 20건과 Clippy가 통과했다. [설치 패키지 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51151084902)는 Windows x64와 ARM64 100·150%, macOS 15 Intel·Apple Silicon, 설치 파일 및 체크섬 검증이 통과했다. ARM64 125·175%는 실패해 전체 후보 검증은 미완료다.

## e94be9b 화면 사이 좌표와 f4bab3c 새로고침 검사

Windows Classic은 커서에 가장 가까운 디스플레이를 선택한다. 화면 재배치 중 커서 좌표를 포함하는 모니터가 없을 때 물리 화면 경계까지의 거리로 대상을 정하도록 변경했다. 음수 원점, 서로 다른 해상도, 모서리와 빈 공간의 계산을 포함해 로컬 Rust 20건 및 Clippy가 통과했다. 물리 모니터 분리 실험은 포함하지 않는다.

[통합 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51146616347)에서 macOS 15 Intel·Apple Silicon 창과 WebKit, Windows x64와 ARM64 100·150% 설치, 세 설치 파일의 빌드 및 패키지 검증이 통과했다. ARM64 125·175%에서는 hosted-compute-agent가 테스트 실행기를 가려 클릭이 전달되지 않았다.

[ARM64 CSS 갱신 시간 초과](https://github.com/Stack1245/ClassicChat/actions/runs/51146616394) 후 테스트 서버에서 사전 연결과 실제 요청을 독립 처리하고 응답 쓰기 오류를 검사했다. [Windows 네이티브 재검사](https://github.com/Stack1245/ClassicChat/actions/runs/51149234020)에서 x64와 ARM64 모두 일반 탐색에서 CSS 버전 1을 재사용하고 Reload에서 버전 2를 받았으며 총 CSS 요청은 두 번이었다. 최초 시간 초과의 원인은 확정하지 않았다.

## 4a731a4 Windows 미니 창 호출 경로

Windows Classic 1.2026.190의 트레이 메뉴와 점프 목록은 기존 창을 복원하고 표시한다. 단축키와 트레이 왼쪽 클릭으로 표시할 때만 포인터 화면으로 이동하는 경로를 사용한다. ClassicChat도 메뉴의 명시적 열기와 표시 전환을 구분했다. 사라진 모니터의 창을 복구하는 동작은 유지했다.

로컬 Rust 테스트 19건과 Clippy 통과. [Windows 네이티브 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51143757348)의 x64 데스크톱에서 미니 창을 이동하고 숨긴 뒤 명시적 열기 함수를 두 번 호출해 동일한 창 핸들, 위치, 활성 상태를 확인했다. 서로 다른 물리 모니터에서 커서 위치에 따른 차이는 아직 검증하지 않았다.

[통합 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51143757270)에서 macOS 15 Intel·Apple Silicon의 창 동작과 WebKit, Windows x64 및 ARM64 100% 설치, 패키지 생성과 해시 대조가 통과했다. ARM64 125·175%에서 물리 좌표의 창 소유자가 hosted-compute-agent여서 실행기 클릭을 보내지 않았다. 150%에서는 최초 실행 시 메인 웹뷰의 안정적인 포커스를 확인하지 못했다. 전체 실행 실패로 설치 후보 ZIP은 갱신하지 않았다.

## 45e727c macOS 최초 위치와 Windows 포커스 보정 검증

[이전 Apple Silicon 실행](https://github.com/Stack1245/ClassicChat/actions/runs/51133046331)에서 작업 영역 (0, 25), 1024×684, 배율 1일 때 미니 창이 (292, 122)에 나타나 기준보다 3px 높았다. 저장된 위치가 없는 첫 표시 직후 실제 모니터와 외곽 크기로 하단 중앙을 다시 계산한다. [수정 후 실행](https://github.com/Stack1245/ClassicChat/actions/runs/51135325405)에서 같은 작업 영역의 최초 위치 (292, 125), 크기 440×572와 재시작 위치 (48, 59), 크기 390×418이 모두 일치했다. Intel 및 Apple Silicon의 macOS 15 창·WebKit 검사와 Universal 빌드가 통과했다. 로컬에서 두 배율의 계산을 포함해 Rust 19건과 Clippy가 통과했다.

[Windows 실동작 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51130321468)에서 x64·ARM64 메인·미니 창의 자동 포커스 전달을 테스트 중 한 번만 억제했다. 프레임에 포커스를 남긴 뒤 실제 보정 함수를 호출해 동일한 자식 창으로 돌아오는 것을 확인했다. 이미 자식 창에 입력 중이거나 다른 창이 활성인 경우 보정 함수가 개입하지 않았다. [45e727c 재검사](https://github.com/Stack1245/ClassicChat/actions/runs/51135325335)도 통과했다.

통합 실행 51135325405의 Windows x64 및 ARM64 100·175% 설치와 패키지 검사는 통과했지만 ARM64 125·150%에서 테스트 실행기 활성화와 단축키 검사가 실패했다. 전체 실행이 통과하지 않아 후속 설치 검사용 ZIP은 교체하지 않았다.

## 0b55088 Windows 최소화 복원과 입력 포커스

Windows 메인·미니 창을 최소화에서 복원하면 250ms 뒤 UI 스레드에서 활성 창과 입력 대상을 확인한다. 표시 중인 해당 창 자체에 포커스가 남은 경우에만 웹뷰에 다시 요청한다. 다른 창이나 자식 컨트롤이 포커스를 갖고 있으면 건드리지 않는다.

[30bdc06 네이티브 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51119336372)에서 x64와 ARM64 모두 메인·미니 창을 복원한 뒤 최소화 전과 동일한 자식 창이 포커스를 유지하는지 100ms 간격으로 5회 확인했다. 기록 중 다른 창으로 전환할 때 입력값 보존과 Alt+Space 해제도 확인했다. 포커스 이탈로 취소된 시간은 15초 만료로 인정하지 않는다. 로컬 Rust 테스트 18건과 Clippy 통과. 이 검사는 지연 보정 분기 자체가 실제로 실행됐는지까지 증명하지 않는다.

[7826245 통합 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51126481982)에서 Windows x64 설치, ARM64 100·175%, macOS Intel 상호작용, 설치 파일 세 종류와 체크섬 패키지 검증은 통과했다. ARM64 125·150%는 실패했고 Apple Silicon 상호작용과 WebKit 검사는 취소됐다. 실행기 활성화 실패 사례에서는 hosted-compute-agent가 활성 상태였고 실행기 클릭 검증·수신 횟수가 모두 0이었다. 기존 bf01d28 ZIP을 사용하는 별도 [메뉴](https://github.com/Stack1245/ClassicChat/actions/runs/51126481981)와 [로그인](https://github.com/Stack1245/ClassicChat/actions/runs/51126481830) 재검사도 실패했다. 새 설치본의 전체 검증은 아직 완료되지 않았다.

## 5a9f6cb 설치 후보 메뉴와 최초 실행 환경

bf01d28의 같은 ZIP으로 [Windows 메뉴 4건](https://github.com/Stack1245/ClassicChat/actions/runs/51114926212), [로그인 진입·취소 8건](https://github.com/Stack1245/ClassicChat/actions/runs/51112242157), [업그레이드·재설치 4건](https://github.com/Stack1245/ClassicChat/actions/runs/51101070511)이 통과했다. 실제 계정 인증과 세션 유지는 포함하지 않는다.

ARM64 테스트 실행기가 활성화되기 전에는 중복 실행을 시작하지 않으며, 실행기를 닫기 전후에 같은 웹뷰의 포커스를 확인한다. 초기화 중 Windows Terminal과 wsl이 활성 창이었던 사례를 확인해 첫 실행 전 대기를 추가했다. 어두운 점프 목록은 세 행에 동일한 가로 이동량이 유일하게 성립할 때만 클릭한다. 두 아키텍처의 실제 메뉴 8회 중 한 번은 -1px, 나머지는 0px였다. 로컬 합성 검사에서는 0, ±48, +22px 이동을 인식했고 +65px와 서로 다른 행 이동을 거부했다.

[별도 통합 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51112242201)에서 Windows x64 설치 검사와 ARM64 125·175%가 실패했다. 미니 창 복원 후 포커스 불안정과 hosted-compute-agent가 활성 창인 상태에서 테스트 실행기 활성화 실패를 구분해 추적한다. 설치 후보의 메뉴 통과만으로 반복 실행 안정성을 판정하지 않는다.

## bf01d28 시작 단축키 충돌과 중복 실행

Windows Classic 1.2026.190의 단축키 등록 경로와 대조해 시작 시 임의의 다른 조합을 등록하던 동작을 제거했다. [Windows 네이티브 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51088305075)에서 x64·ARM64 모두 별도 스레드가 Alt+Space를 점유하면 설정은 보존되고 활성 단축키는 비어 있으며 오류가 표시용 상태에 남았다. 점유 해제 후 같은 키를 다시 적용하고 실제 호출을 확인했다. 메인 창 재호출은 미니 창과 같이 중복 실행 메시지 처리와 분리했다. 로컬 Rust 테스트 18건 통과, 전용 데스크톱 검사 1건 제외, fmt와 Clippy 통과.

[통합 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51098623871)에서 설치 파일 세 개와 SHA256SUMS.txt를 검증했다. ZIP SHA-256은 `fd20c94e6616d8bef1a65975dd9efe7743489fad7e702bb0c0f25306cb7caaa0`이다. 같은 ZIP으로 [업그레이드·재설치](https://github.com/Stack1245/ClassicChat/actions/runs/51101070511)는 통과했다. [메뉴](https://github.com/Stack1245/ClassicChat/actions/runs/51101070592)와 [로그인 진입](https://github.com/Stack1245/ClassicChat/actions/runs/51101070822)에서 ARM64 활성 창 불일치가 발생했다.

0446670에서 테스트 실행기의 포커스 상실만 보던 검사를 실제 활성 창 핸들·프로세스 확인으로 바꿨다. [통합 재검사](https://github.com/Stack1245/ClassicChat/actions/runs/51104074710)는 ARM64 100·125·150·175%와 패키지 검증을 통과했으나 Apple Silicon의 인증 제공자 입력란 확인이 실패했다. 기존 ZIP [메뉴 재검사](https://github.com/Stack1245/ClassicChat/actions/runs/51104075245)에서 ARM64 중복 실행 후 기존 웹뷰 포커스 복원과 점프 목록 실패, [로그인 재검사](https://github.com/Stack1245/ClassicChat/actions/runs/51104074855)에서 테스트 실행기 활성화와 편집기 탐색 실패가 발생했다. 최초 실행과 재호출의 안정성은 아직 입증되지 않았다. 실제 계정 인증은 수행하지 않았다.

## 2ab1024 Windows Alt+Space 임시 예약

[네이티브 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51081362353)에서 x64와 ARM64 모두 기본 Alt+Space 기록 후 두 번째 입력이 미니 창을 다시 열었다. 호출 키를 Ctrl+Shift+F9로 변경하고 기록 중 별도 스레드에서 Alt+Space 등록이 거부되는지 확인했다. 입력 완료, Escape 취소, 15초 만료, 설정 창 종료 뒤에는 모두 등록할 수 있었고 기존 호출 키도 유지됐다. [이전 x64 시험](https://github.com/Stack1245/ClassicChat/actions/runs/51075149199)에서 일반 호출이 웹뷰 응답을 기다리다 누락돼, 활성 창에 귀속된 기록 상태를 한 번만 소비하도록 수정했다.

[통합 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51081362665)에서 업로드한 파일 ID로 통합 ZIP을 다운로드해 원본과 대조했다. ZIP SHA-256은 `d3670efe74dc54813eee5f21aaea0569ffa226310b30fd6aee0b91bdad24e99f`다. 같은 ZIP 및 설치 파일 3종의 체크섬을 확인한 [메뉴 4건](https://github.com/Stack1245/ClassicChat/actions/runs/51083675843), [업그레이드 및 재설치 4건](https://github.com/Stack1245/ClassicChat/actions/runs/51083676099), [로그인 진입 및 취소 8건](https://github.com/Stack1245/ClassicChat/actions/runs/51085417864)이 통과했다. [최초 로그인 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51083675863) 중 ARM64에서 이미 포커스를 받은 편집기의 클릭 지점 확인이 실패해 중복 클릭을 생략했다. 실제 계정 정보는 입력하지 않았다.

## 95ab876 Windows 단축키 기록과 실제 활성 창 판정

[첫 네이티브 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51049222422)는 설정 창 포커스 대기 중 실패했다. [진단 실행](https://github.com/Stack1245/ClassicChat/actions/runs/51051192513)에서 x64·ARM64 모두 설정 창이 Windows 활성 창이고 문서에 포커스가 있어도 창 라이브러리의 is_focused 값은 false였다. Windows 단축키 처리에서 활성 창 핸들을 확인하도록 변경했다.

[네이티브 재검사](https://github.com/Stack1245/ClassicChat/actions/runs/51053341814)에서 두 아키텍처 모두 설정 창의 기록 버튼을 누르고 SendInput으로 Alt+Space를 입력하면 미니 창이 열리지 않고 조합이 기록됐다. 두 번째 입력은 미니 창을 열었다. JavaScript 검사 11건에서 15초 만료와 명시적 적용 전 설정 보존도 확인했다. 다른 조합이 등록된 동안 원본처럼 Alt+Space를 별도 예약하는 동작은 아직 구현하지 않았다.

[통합 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51053239778)에서 Windows x64·ARM64, macOS Universal 설치 파일 및 SHA256SUMS.txt 대조가 통과했다. ZIP SHA-256은 `bbfb2c04e29d9e8cd1ecf7b00c4fa7a6b1333aff14ae951798d803186e243c41`이다. 최초 실행 확인은 재호출 없이 같은 브라우저가 500ms 간격의 두 관측에서 포커스를 갖는지 제한 시간 내 검사한다.

## 5c78890 Windows Reload 캐시 재요청 확인

[네이티브 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51047139127)에서 x64와 ARM64 각각 임시 루프백 서버의 두 페이지에 동일한 CSS 주소를 연결했다. 캐시 수명은 3600초다. 첫 페이지와 두 번째 페이지의 계산된 CSS 값은 모두 1이었고 제품의 Reload 함수 호출 뒤에만 2가 됐다. 서버에서 집계한 CSS 요청은 정확히 두 번이었다. WebView2의 하위 리소스 재요청을 확인한 범위이며 ChatGPT 서버의 캐시 정책까지 확인한 것은 아니다.

[첫 실행](https://github.com/Stack1245/ClassicChat/actions/runs/51046002362)에서 양쪽 캐시 검사가 완료된 뒤 ARM64 작업이 실패했다. 키보드 시험을 캐시 시험보다 먼저 실행하고 클립보드 초기화 대기와 실패 단계 기록을 추가했다. 재검사에서 두 아키텍처의 메인·미니 창과 textarea·contenteditable 각각 5회씩 총 40회 한글과 이모지를 포함한 전체 선택·복사가 통과했다. 첫 실패의 원인은 확정하지 않았다.

## b914de1 Windows Reload와 미니 창 초안

Windows 원본 1.2026.190은 설정에 따라 미니 창을 새로고침하거나 초기화한다. ClassicChat은 트레이와 작업 표시줄에서 같은 명령을 사용한다. 기본적으로 열려 있는 두 창에 캐시를 무시하는 새로고침을 요청하며 WebView2 호출 실패 시 일반 새로고침을 사용한다. 오프라인 화면은 기존 재시도 경로를 유지한다. [무조건 새로고침한 시험](https://github.com/Stack1245/ClassicChat/actions/runs/51028085012)에서 미니 창 초안을 다시 복사하지 못해 입력 내용, 선택 영역, 첨부 또는 응답 중 표시가 감지되면 미니 문서를 유지한다. 이 예외가 원본과 일치하는지, 네트워크 캐시가 실제로 사용되지 않았는지는 미확인이다.

[통합 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51040412208)에서 Windows 6개 작업이 빈 상태에서 기존 창의 두 문서 교체를 확인했다. ARM64는 임시 호스트의 활성 시험 창에서 실행했다. Intel Mac 미니 창은 오프라인 화면에서 Try again을 한 번 사용했다. 통합 ZIP SHA-256은 `29ba3d08bfc923edebe6ab4374132bb3f4629a021d5d2ce3bc558480360754d4`다. 아래 세 검사는 같은 ZIP과 설치 파일 3종의 해시를 확인했다.

- [메뉴 4건](https://github.com/Stack1245/ClassicChat/actions/runs/51042536782) 통과. x64와 ARM64 모두 트레이에서 빈 두 문서를 교체하고, 미니 초안이 있을 때는 메인 문서만 교체했다. 재호출과 두 번째 Reload 후 선택 문자열 456과 초안 전문을 확인했다. 작업 표시줄 검사는 메인 문서 교체, 미니 창 호출과 종료를 포함한다.
- [업그레이드 및 재설치 4건](https://github.com/Stack1245/ClassicChat/actions/runs/51042536642) 통과.
- [첫 로그인 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51042536699) 중 ARM64 세 건이 초안 단계에서 실패했다. 선택 쿠키 안내 처리를 추가한 [재검사 8건](https://github.com/Stack1245/ClassicChat/actions/runs/51044088170)이 통과했다. 재검사에서 안내 처리 기록은 없어 최초 원인을 확정하지 않았다. 실제 계정 로그인과 메시지 전송은 포함하지 않는다.

## 98a1cac Windows 로그아웃 후 프로세스 재시작

Windows에서 트레이 로그아웃으로 WebView2 데이터 정리가 성공하면 창 상태를 저장하고 앱을 재시작한다. 정리 API 실패 시 기존 서비스 로그아웃 주소로 이동한다. macOS 동작은 이전과 같다.

[네이티브 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51024228970)에서 오프라인 화면으로부터 정리 완료 신호와 시험용 저장소 두 곳의 값 제거를 확인했다. [첫 통합 실행](https://github.com/Stack1245/ClassicChat/actions/runs/51024228908)은 새 프로세스 종료 코드 검사에서 실패했다. 종료 전에 프로세스 핸들을 확보하도록 시험을 수정했다.

[통합 재검사](https://github.com/Stack1245/ClassicChat/actions/runs/51025817223)에서 x64 두 검사와 ARM64 배율 100·125·150·175% 모두 이전 프로세스 종료, 같은 실행 파일의 새 PID, 메인 창 및 트레이 복원, 미니 창 부재, 설정 파일 해시 유지, 새 트레이 Quit의 종료 코드 0을 확인했다. 기본 실행 조건에서 검증했으며 실제 계정의 인증 상태와 서버 세션 종료는 미검증이다. 설치 파일 3종과 SHA256SUMS.txt 대조를 통과했다. 통합 ZIP SHA-256은 `513fe62485dc5b1b45610acc207d70056be90cd632b495ce21d5f3231170f23f`다.

## 3f1568f 트레이 로그아웃과 앱 웹 데이터 정리

Windows 원본은 웹 세션 데이터를 지우고 프로세스를 다시 시작한다. ClassicChat은 트레이 로그아웃을 명시적으로 선택할 때 미니 창·인증 팝업·캡처 창을 닫고 WebView2 또는 WKWebView의 앱 전용 웹 데이터를 지운 후 기존 메인 창에서 서비스 로그아웃 주소를 연다. 프로세스 재시작은 구현하지 않았다. Windows에서 정리 API가 실패하면 오류를 기록하고 서비스 로그아웃을 시도한다.

[Windows 네이티브 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51019662965)와 [macOS 15 Intel·Apple Silicon 통합 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51021835562)에서 앱 재시작과 창 간 공유를 거친 localStorage·IndexedDB 시험값이 로그아웃 후 새 미니 창에서 사라짐을 확인했다. Windows는 메인 창이 오프라인 화면일 때 시작했다. 실제 인증 쿠키의 무효화와 서버 세션 종료는 검증하지 않았다.

[이전 실행](https://github.com/Stack1245/ClassicChat/actions/runs/51019662842)에서 Apple Silicon의 Google 계정 입력 화면 도달 검사가 실패했다. 제공자 버튼이 활성화되고 위치가 1초간 유지된 뒤 한 번 클릭하는 검사로 변경해 통과했다. 설치 파일 세 종과 SHA256SUMS.txt를 대조했다. 통합 ZIP SHA-256은 `2a2aa4298a4e287c215209cf61490520bc20de0e1a4a28e0581553ae0e59e1ac`다.

## a236669 Windows 최초 실행 포커스와 로그인 취소

[통합 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51012538446)에서 설치본을 일반 창으로 시작하고 포커스를 얻기 위한 중복 실행을 제거했다. Windows x64 두 검사와 ARM64 100·125·150·175% 모두 최초 메인 창의 WebView 포커스와 500ms 뒤 포커스를 확인했다. 시험 실행 조건을 변경한 결과이며 이전 포커스 실패의 원인을 확정하지 않았다.

통합 ZIP SHA-256은 `1ca0213c600fb3fab1317f31982bbd4c4be6ef580d45412a7f066b9881e36c73`이다. [업그레이드 및 재설치 4건](https://github.com/Stack1245/ClassicChat/actions/runs/51014420608)과 [Windows 로그인 8건](https://github.com/Stack1245/ClassicChat/actions/runs/51017330144)에서 같은 ZIP과 세 설치 파일의 해시를 대조했다.

ARM64 메인 창 Apple 경로에서 [초안 클릭 지점 확인](https://github.com/Stack1245/ClassicChat/actions/runs/51014420843)과 [취소 후 복귀](https://github.com/Stack1245/ClassicChat/actions/runs/51015758204)가 차례로 실패했다. 시험에 UI Automation으로 동일 입력란 소속을 확인하는 대체 클릭 지점을 추가하고 활성 창과 소유 프로세스를 확인한 뒤 SendInput으로 Escape를 한 번 전송했다. 최종 검사에서 메인·미니 창의 초안 보존 및 Google·Apple 진입을 확인했다. 계정 정보 입력과 인증 후 세션 검증은 포함하지 않았다.

## 39fb239 캡처 대기 중 대화 전환과 설치본 검사

[Windows 네이티브 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51006274515)에서 같은 입력란을 둔 채 주소를 변경하고 원래 주소로 되돌리면 이전 캡처가 붙지 않고 초안이 유지됐다. 주소를 바꾸지 않은 기록 갱신에서는 합성 PNG가 한 번만 전달됐다. 격리된 WebView2 시험이며 실제 대화 첨부를 확인한 것은 아니다. Navigation API가 없는 구형 런타임에서 replaceState 왕복은 미검증이다.

[첫 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51006274562)는 macOS 오프라인 화면과 ARM64 초기 포커스에서, [두 번째 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51008262508)는 Intel Mac 미니 창 로그인 진입에서 실패했다. 시험에 오프라인 화면의 Try again 1회와 비활성 메인 창 명시적 재호출을 추가했다. 로그인 버튼은 접근성 이름 또는 표시 문구와 실제 클릭 위치의 안정성을 확인한다.

[통합 검사](https://github.com/Stack1245/ClassicChat/actions/runs/51010220857)가 통과했다. ARM64 150%에서는 최초 포커스가 없어 메인 창을 재호출한 뒤 단축키를 검사했다. 최초 실행 시 항상 포커스를 받는지는 미확인이다. Windows x64·ARM64 EXE와 macOS Universal DMG의 SHA256SUMS.txt 대조를 통과했다. 통합 ZIP SHA-256은 `195eb5f25ee301df9836880701c58adab941e34dfe3d16995e4e8335660c3504`다.

## 72f19c0 배율별 미니 창 복원과 설치본 재검증

[첫 실행](https://github.com/Stack1245/ClassicChat/actions/runs/51001052701)에서 Windows x64의 단축키 호출과 macOS 15의 미니 창 Google 로그인 진입이 실패했다. 후자는 사이트 추가 확인 화면이 관찰됐다. Windows 중복 실행 복원 후 기존 웹뷰의 포커스를 100ms 간격으로 세 번 확인하도록 시험을 수정했다. [재검사](https://github.com/Stack1245/ClassicChat/actions/runs/51003006966)는 macOS 로그인 진입을 포함해 통과했다. 최초 실패의 재발 가능성은 남아 있다.

Windows 11 ARM64 설치본에서 좌표 (65, 73)과 창 크기가 숨김 후 재호출 및 앱 재시작 후에도 유지됐다. 125%에서 481×451, 150%에서 577×541, 175%에서 673×631픽셀이다. 같은 배율에서의 복원 시험이며 물리 모니터 간 이동은 포함하지 않는다.

통합 ZIP SHA-256은 `62b29fa11488ed12c456ebe3a5e86539f2bc9f30eb8f8a1cdc5f6c08f90d5eee`다. tests/candidate.json에 실행 번호와 해시를 지정했다. 아래 검사에서 ZIP과 SHA256SUMS.txt의 세 설치 파일 해시를 다시 확인했다.

- [로그인 검사 8건](https://github.com/Stack1245/ClassicChat/actions/runs/51004818978) 통과. Windows x64·ARM64의 메인·미니 창에서 Google·Apple 로그인 진입, 취소, 초안 보존과 재진입을 확인했다. 실제 계정 인증과 세션 유지는 미검증이다.
- [설치 검사 4건](https://github.com/Stack1245/ClassicChat/actions/runs/51004819118) 통과. Windows x64와 macOS 15 Intel·Apple Silicon은 v0.1.0에서 업그레이드했고 Windows ARM64는 동일 후보를 재설치했다.

## 25afe69 Windows 이동 완료 시 미니 창 크기 제한

[통합 검사](https://github.com/Stack1245/ClassicChat/actions/runs/50999134713)와 [네이티브 검사](https://github.com/Stack1245/ClassicChat/actions/runs/50999134878)가 통과했다. Windows 11 ARM64 설치본에서 이동 완료 메시지 WM_EXITSIZEMOVE를 보내고 좌표 (60, 60)과 크기 800×500이 유지됨을 확인했다. 이어 해상도를 낮추자 같은 창의 너비가 500픽셀로 줄었다. 단일 가상 화면 시험이므로 동일 배율의 물리 모니터 간 이동은 별도로 검증해야 한다.

설치 파일 3종의 SHA256SUMS.txt 대조가 통과했다. 통합 ZIP SHA-256은 `49211d140b6af7b1c32aaf8dc56db45229ca33a7eac815f4216fbba6141080d8`다.

## b806a87 Windows 해상도 변경과 미니 창

[통합 검사](https://github.com/Stack1245/ClassicChat/actions/runs/50997446936)와 [네이티브 검사](https://github.com/Stack1245/ClassicChat/actions/runs/50997446796)가 통과했다. Windows 11 ARM64 설치본에서 1920×1080 화면에 너비 800픽셀로 미니 창을 열고 1024×768로 전환했다. 재호출 없이 동일한 창 핸들이 표시된 상태로 너비가 500픽셀로 줄었다. 원본 Windows 앱의 작업 영역 너비 절반에서 12를 빼는 계산과 일치한다. 물리 모니터 분리와 서로 다른 배율의 모니터 간 이동은 별도 확인 대상이다.

Windows x64·ARM64 EXE와 macOS Universal DMG의 SHA256SUMS.txt 대조가 통과했다. 통합 ZIP SHA-256은 `fdb3ca30364b78da62ce3d03c2fb45f4fa1b84c8385cb088380bf59b8b8f234e`다.

## 4217283 업그레이드와 Windows 프로필 식별자 유지

[실행 50996196734](https://github.com/Stack1245/ClassicChat/actions/runs/50996196734)에서 통합 ZIP과 설치 파일별 해시를 검증한 뒤 네 환경 모두 통과했다. Windows x64와 macOS 15 Intel·Apple Silicon에서 v0.1.0을 후보로 업그레이드해 사용자 지정 설정과 창 상태 유지를 확인했다. Windows ARM64는 v0.1.0 설치본이 없어 후보를 재설치했다.

두 Windows 환경에서 설치 직후 식별자 파일이 없음을 확인하고 앱을 실행해 트레이의 Copy app info를 두 번 호출했다. 앱 종료 후 같은 후보를 덮어 설치하고 다시 두 번 복사했다. 매회 클립보드의 device_id가 로컬 파일과 일치했고 재설치 전후 파일 해시도 같았다. 시험용 프로필에서 확인한 앱 식별자이며 실제 계정 로그인 세션을 검증하지 않았다.

## 4217283 통합 후보

[통합 실행 50994538345](https://github.com/Stack1245/ClassicChat/actions/runs/50994538345)가 통과했다. Windows x64·ARM64 설치본 트레이 검사, macOS 15 Intel·Apple Silicon의 네이티브 창과 WebKit 검사, 세 설치 파일의 SHA256SUMS.txt 생성과 다운로드 후 대조를 포함한다. ZIP SHA-256은 `24764e31cfc7579ac0e92cbadf7befd13dfd0bb6ed0104501bfe9f0c2b341bc2`다.

[이전 실행](https://github.com/Stack1245/ClassicChat/actions/runs/50990480548)에서 두 Mac의 로그인 입력란 검사는 통과했지만 Apple Silicon 저장소·팝업 단계가 실패했다. [후속 실행](https://github.com/Stack1245/ClassicChat/actions/runs/50992034529)에서는 Intel 메인 창의 ChatGPT 페이지 대기와 Windows 창 숨김이 시간 초과됐다. 이후 Windows 검사에서 처음 확보한 메인 창 핸들과 소유 PID로 닫기 대상을 지정하고 Mac의 저장소 검사에서 페이지 준비 대기를 45초로 분리했다. 앱 제품 코드는 d97ea2b와 같다. 이전 실패의 직접 원인은 확정하지 못했다.

Mac의 로그인 버튼과 양식은 별도 시간 한도로 검사했다. 저장소 검사는 시험용 localStorage·IndexedDB 값과 모의 팝업 복귀를 사용했다. 실제 계정 인증·세션 유지, 대화 전송과 첨부, 최소 지원 OS 실기 검증을 입증하지 않는다.

## d97ea2b Windows 트레이 앱 정보 복사

Windows 원본 1.2026.190.0의 배포 리소스에서 확인한 일곱 필드의 순서와 마지막 줄바꿈을 반영했다. 로캘에는 Windows 사용자 로캘을 사용하고 device_id에는 첫 복사 때 생성한 ClassicChat 전용 UUID를 사용한다. 원본 Electron 앱의 언어 선택과 Windows 지역 설정이 다르면 로캘 값이 달라질 수 있다. 다른 앱의 식별자나 하드웨어 번호를 읽지 않는다. macOS의 복사 형식은 변경하지 않았다.

[통합 검사](https://github.com/Stack1245/ClassicChat/actions/runs/50988797728) 10개 중 9개 통과. Windows x64와 ARM64 설치본에서 트레이 복사 결과의 형식·로캘·아키텍처·로컬 UUID와 두 번째 복사의 동일성을 대조했다. EXE 두 개, Universal DMG, SHA256SUMS.txt 및 업로드 후 재검사가 통과했다. Apple Silicon의 로그인 제공자 입력란 검사 실패로 전체 실행은 미통과다. [첫 빌드](https://github.com/Stack1245/ClassicChat/actions/runs/50985801795)에서는 Apple Silicon 로그인 컨트롤, [두 번째](https://github.com/Stack1245/ClassicChat/actions/runs/50987235380)에서는 Apple Silicon 웹뷰 저장소·팝업·로그아웃 단계와 양쪽 Windows 트레이 단계가 실패했다. 로컬 Rust 18개, JavaScript 10개와 Clippy는 통과했다. 이전 594d271 검증은 새 설치본에 이월하지 않는다.

## 594d271 Windows 설치본 실제 입력란과 기본 키 입력

[실행 50984170079](https://github.com/Stack1245/ClassicChat/actions/runs/50984170079)에서 설치본의 입력란 포커스, 전면 창과 PID를 확인한 뒤 SendInput으로 Ctrl+A·V·C를 전달했다. x64 네 조합, ARM64 메인 창 Google·Apple과 미니 창 Apple에서 초안 작성·선택·복사, 로그인 취소 후 원문 대조와 계정 입력란 재진입이 통과했다. ARM64 미니 창 Google 작업은 메인 창에서 접근 확인 화면이 감지돼 첫 입력 전에 실패했다. 전체 결과는 7/8이다. 이전 선택 실패가 입력 방식 때문인지는 확정되지 않았다. 이번 변경은 검사 도구에 한정된다.

## 1d2693c Windows 전체 선택 및 복사 대조 검사

[Windows 네이티브 실행](https://github.com/Stack1245/ClassicChat/actions/runs/50983189427)에서 x64와 ARM64의 메인·미니 창에 로컬 WebView2 시험 문서를 열고 textarea와 contenteditable을 각각 5회 검사했다. 매회 한글과 이모지가 포함된 다른 문구를 설정하고 클립보드를 초기화했다. Windows 키 입력으로 Ctrl+A를 보낸 후 문서의 선택 문자열을, Ctrl+C를 보낸 후 클립보드 문자열을 원문과 대조했다. 두 아키텍처 합계 40회와 기존 네이티브 검사 모두 통과했다.

이 검사는 시험용 앱에서 웹 편집기의 선택과 복사 동작을 분리해 확인한다. 실제 서비스의 편집기, 한글 IME 조합 입력, 설치본의 UI Automation과 SendKeys 경로는 다르므로 아래 ARM64 실패의 원인이 해소됐다고 판단하지 않는다.

## 594d271 Windows 로그인 취소 재검사

Escape 입력 후 같은 프로세스와 창에서 로그인 양식이 사라지고 로그인 버튼이 복귀하는지 확인하도록 검사를 변경했다. [첫 실행](https://github.com/Stack1245/ClassicChat/actions/runs/50979767822)은 6/8, [진단 실행](https://github.com/Stack1245/ClassicChat/actions/runs/50980919253)은 5/8이었다. 진단 실행의 x64 네 조합은 모두 통과했다. ARM64에서는 초안 값이 맞아도 복사되지 않은 사례와 첫 창에 ChatGPT 문서가 나타나지 않은 사례가 있었다.

[ARM64 추가 검사](https://github.com/Stack1245/ClassicChat/actions/runs/50982185378)에서 복사 직전 선택 문자열까지 대조했다. 미니 창 두 조합은 통과했다. 메인 창 Google 작업에서는 ChatGPT 문서 대신 접근 확인 화면이 감지됐다. Apple 작업에서는 입력란 원문 대조 후 Ctrl+A 선택을 3초 내 확인하지 못했다. 두 실패 모두 제공자 버튼을 누르기 전이므로 제공자 인증 실패로 해석할 수 없다. 이전 실패가 모두 같은 원인인지는 미확인이다.

## 594d271 macOS 설치본 로그인 취소와 재진입

[실행 50978901493](https://github.com/Stack1245/ClassicChat/actions/runs/50978901493)에서 통합 후보의 ZIP·DMG 해시를 검증하고 macOS 15 Intel·Apple Silicon에 설치했다. 메인 창과 미니 창에서 각각 Google·Apple 경로를 시험해 한 실행에서 8개 조합이 모두 통과했다. 각 시험에서 초안을 입력하고 로그인 양식을 Escape로 닫았다. 접근성 API로 원래 창에 입력란과 로그인 버튼이 다시 나타난 것을 확인하고 전체 초안의 복사값을 대조했다. 다시 로그인해 Google 또는 Apple의 HTTPS 호스트에서 활성화된 계정 입력란을 확인했다. 계정 정보 입력, 인증 완료, 세션 공유·복원 및 메시지 전송은 검사하지 않았다.

## 594d271 Windows 로그인 취소와 재진입

Windows x64·ARM64 설치본에서 메인·미니 창에 서로 다른 시험 문구를 입력하고 로그인 양식을 Escape로 닫았다. 입력란의 접근성 텍스트와 복사값을 원문에 대조하고 다시 로그인 양식을 열어 Google 또는 Apple의 계정 입력란이 표시되는지 확인했다. [전체 실행](https://github.com/Stack1245/ClassicChat/actions/runs/50977256969)은 8개 중 7개 통과했다. ARM64 미니 창 Apple 경로는 [단독 재검사](https://github.com/Stack1245/ClassicChat/actions/runs/50978378769)에서 통과했다. 로그인 정보를 입력하거나 메시지를 보내지 않았다. 실제 인증과 세션 유지 여부는 미확인이다.

[초기 복사값 불일치](https://github.com/Stack1245/ClassicChat/actions/runs/50976274773)와 [입력란 탐색 실패](https://github.com/Stack1245/ClassicChat/actions/runs/50976706190) 이후 두 창의 시험 문구를 구분하고 입력란 로딩 대기를 늘렸다. 단독 재검사에서는 사라진 이메일 필드의 포커스 요청을 다시 검사했다. 이전 실패 원인은 확정되지 않았고 8개 조합의 단일 실행 전체 통과 기록은 없다.

## 594d271 Windows 트레이 Reload 후 미니 창 초안과 선택 영역

[실행 50975581766](https://github.com/Stack1245/ClassicChat/actions/runs/50975581766)에서 x64·ARM64 설치본의 미니 창에 `companion draft 456`을 입력하고 끝 세 글자를 선택했다. 트레이 Reload로 메인 문서가 바뀌고 미니 창과 문서가 유지된 뒤, 입력란을 다시 클릭하기 전에 UI Automation으로 선택 문자열이 `456`인지 확인했다. 이어 전체 초안을 복사해 원문과 대조했다. 두 환경 모두 통과했고 고정 작업 표시줄 검사도 통과했다. 로그인하지 않은 임시 환경에서 메시지는 전송하지 않았다.

## 594d271 Windows 설치본의 트레이와 고정 작업 표시줄

[실행 50974919843](https://github.com/Stack1245/ClassicChat/actions/runs/50974919843)에서 통합 ZIP과 설치 파일의 해시를 검사하고 x64와 ARM64 각각 트레이와 점프 목록을 시험했다. 네 작업 모두 통과했다. 트레이 여섯 항목의 순서와 명령 실행, 고대비 전환을 확인했다. 두 창을 연 상태에서 트레이 Reload 실행 후 메인 창의 ChatGPT 접근성 문서 ID가 바뀌고 미니 창의 핸들과 문서 ID가 유지됐다. 미니 창의 대화 내용까지 비교한 검사는 아니다.

고정한 작업 표시줄에서 Open companion window, Reload, Quit ClassicChat 순서와 각 셸 링크의 실행 인수 및 아이콘 경로를 확인했다. 실제 메뉴로 새로 고침, 미니 창 호출, 정상 종료를 검사했다. Windows 시스템 항목의 언어와 원본 앱의 이름·아이콘까지 동일함을 입증하지 않는다.

## 594d271 Universal DMG 설치본과 최소 버전

[통합 ZIP에서 꺼낸 DMG 검사](https://github.com/Stack1245/ClassicChat/actions/runs/50973753526)가 macOS 15 Intel과 Apple Silicon에서 통과했다. 설치한 앱의 LSMinimumSystemVersion과 arm64·x86_64 각각의 Mach-O minos는 모두 14.0이었다. macOS 14 실기 검증은 남아 있다. 설치본에서 단일 인스턴스, Option+Space, 트레이 설정, Command-W, Dock 복귀, 재설치 후 창 위치·설정 유지와 숨김 시작을 검사했다. 두 환경 모두 앱의 화면 기록 권한이 없어 캡처 권한 안내만 확인했다.

Intel [첫 실행](https://github.com/Stack1245/ClassicChat/actions/runs/50971966485)과 [진단 실행](https://github.com/Stack1245/ClassicChat/actions/runs/50972841012)이 실패했다. 진단 실행에서 앱 시작 전 Carbon 단축키 대조 검사 실패를 확인했다. 입력을 재전송하지 않고 0.4초 내에 이벤트가 완성되지 않을 때만 최대 2초까지 관측하도록 변경했다. 마지막 실행은 두 환경 각각 30회 모두 눌림·해제 한 쌍을 확인했고 지연 기록은 없었다. 이전 실패의 정확한 원인은 미확인이다.

## 594d271 Windows·macOS 캡처 수정 통합 후보

[통합 빌드 및 검사](https://github.com/Stack1245/ClassicChat/actions/runs/50970064202)가 통과했다. Windows x64·ARM64 EXE와 macOS Universal DMG 및 SHA256SUMS.txt를 같은 커밋으로 생성해 업로드 후 다시 대조했다. 후보 ZIP의 SHA-256은 `c63bf4e6a166afa90534a486cc5d2618f65b49c66ec8d81f48237328f7694ac5`이다. [업그레이드 및 재설치](https://github.com/Stack1245/ClassicChat/actions/runs/50971418521)도 네 환경에서 통과했다. Windows ARM64는 같은 후보를 재설치했고 Windows x64와 macOS 15 Intel·Apple Silicon은 v0.1.0에서 업그레이드했다.

macOS WKWebView에서 입력란 상위 요소의 숨김·비활성·읽기 전용 상태를 검사한다. 두 아키텍처에서 합성 PNG의 붙여넣기 거절, 상태 해제 후 재시도 거절, 새 선택 시 초안과 선택 문자열 유지를 확인했다. 이 검사는 대화 입력란에 붙여넣는 동작만 다룬다. macOS에서는 선택 이미지가 클립보드에 남을 수 있으며 실제 계정으로 업로드하지 않았다.

[첫 통합 실행](https://github.com/Stack1245/ClassicChat/actions/runs/50968768764)에서 Apple Silicon의 세 프로필 첫 실행·재시작 및 화면 이탈 복구 단계가 합산 3분을 초과했다. 프로필별 실행 쌍과 화면 이탈 복구에 각각 2분을 배정해 별도 단계로 재검사했다. 네 단계 모두 통과했으나 최초 지연 원인은 미확인이다.

## df10ab4 Windows 화면 캡처 첨부

미리보기 중 대상 입력란이 숨겨지거나 비활성·읽기 전용으로 바뀌면 붙여넣기를 중단한다. 한 번 거절한 미리보기는 입력란이 다시 활성화돼도 재사용할 수 없다. [Windows 네이티브 검사](https://github.com/Stack1245/ClassicChat/actions/runs/50967772088)에서 로컬 WebView2 편집기에 hidden, inert, aria-hidden, aria-disabled, aria-readonly를 차례로 적용해 거절과 재시도 방지를 확인했다. 새 미리보기에서 합성 PNG를 전달한 후 초안과 선택 문자열이 유지됐다. 로컬 Rust 18개, JavaScript 10개, Clippy와 attach.js 구문 검사도 통과했다. 실제 계정의 이미지 업로드는 확인하지 않았다. 아래 4f53da2 설치 파일은 이 수정 이전 버전이다.

## 4f53da2 통합 후보 업그레이드

[실행 50967210390](https://github.com/Stack1245/ClassicChat/actions/runs/50967210390)의 네 환경에서 빌드 50965789281의 출처, ZIP 해시와 SHA256SUMS.txt의 세 항목을 확인하고 설치 검사를 통과했다.

- Windows x64는 게시된 v0.1.0에서 업그레이드했다. Windows ARM64는 v0.1.0 설치 파일이 없어 1.0.0 후보를 재설치했다. 두 환경 모두 시험용 설정과 창 상태를 사용해 설치 등록 및 바로가기, 실행 시 메인 창 위치 (76, 58)와 클라이언트 크기 718×451, 항상 위 설정, 제거 후 설정과 창 상태 보존을 확인했다.
- macOS 15 Intel과 Apple Silicon에서는 게시된 v0.1.0 앱에 사용자 지정 설정을 적용한 뒤 같은 경로에 후보 앱을 설치했다. 이전 설정 파일과 메인 창의 실측 좌표·크기가 유지됐다. 임시 시험 프로필을 사용했고 실제 로그인 세션의 이전은 확인하지 않았다.

## 4f53da2 세 플랫폼 통합 후보

[통합 실행 50965789281](https://github.com/Stack1245/ClassicChat/actions/runs/50965789281)의 7개 작업이 통과했다. 화면 이탈 복구를 포함한 같은 소스로 Windows x64와 ARM64 EXE, macOS Universal DMG를 만들었다. Windows에서 설치·제거를 검사했고 x64는 설치 후 트레이 동작도 검사했다. macOS에서 두 아키텍처, 임시 서명 무결성, DMG 무결성을 확인했다. macOS 15 Intel과 Apple Silicon에서 별도 테스트 앱으로 첫 실행·재시작, 설정·단축키, 손상 파일 복구, 웹뷰 저장소·팝업·로그아웃 및 Google·Apple 입력 화면까지 확인했다. 실제 계정 인증, macOS 14 실기, Developer ID 서명·공증을 입증하지 않는다.

[후보 압축 파일](https://github.com/Stack1245/ClassicChat/actions/runs/50965789281/artifacts/17509506041)에 세 설치 파일과 SHA256SUMS.txt를 넣었다. 생성 시 설치 파일별 해시를 다시 계산하고 업로드 후 별도 폴더에 다운로드해 네 파일 모두 원본과 대조했다. GitHub가 보고한 ZIP 자체의 SHA-256은 `714e1ef01a695bbb236d6752009482d8460b9ecc0fe9ae5a60a2682cf091c069`이다. 이 파일은 보관 기간이 있는 Actions 산출물이다. 아래 이전 후보의 검사는 해당 버전에 한정한다.

## 226dcea 숨긴 창 재호출 시 화면 이탈 복구

창을 생성할 때만 실행하던 제목 표시줄 접근성 검사를 메인 창과 미니 창을 다시 열 때도 수행한다. 어느 모니터에서도 제목 표시줄을 잡을 수 없는 경우 작업 영역 중앙으로 이동한다. 최대화·전체 화면은 유지한다.

[Windows 네이티브 검사](https://github.com/Stack1245/ClassicChat/actions/runs/50964935685)가 통과했다. 시작 시 저장 좌표가 (-20000, -15000)이거나 화면 오른쪽에 1픽셀만 걸치는 경우를 각각 검사했다. 실행 중에도 두 창을 숨긴 후 오른쪽 끝에 1픽셀만 남기고 재호출해 창이 보이고 가로 중심과 제목 표시줄이 작업 영역에 복귀함을 확인했다. 물리 모니터 분리나 macOS에서 같은 변경을 검증한 결과는 아니다. 로컬에서 Rust 18개 통과(네이티브 1개 별도 실행), JavaScript 10개 통과, rustfmt 및 Clippy 경고 금지 검사 통과. 기존 6922929 설치 파일에는 이 변경이 없다.

## Windows ARM64 종료 후 사용자 지정 미니 창 복원

[세 배율 재시작 검사](https://github.com/Stack1245/ClassicChat/actions/runs/50964379921)에서 6922929 설치 파일로 미니 창을 물리 좌표 (64, 72)로 이동하고 크기를 384×360 논리 픽셀로 변경했다. 트레이에서 종료하고 프로세스 종료 코드를 확인한 뒤 같은 실행 파일을 다시 시작했다. 트레이로 연 미니 창은 첫 관측과 1.5초 후 모두 해당 위치에 있었고 125%에서 480×450, 150%에서 576×540, 175%에서 672×630이었다. 동일 모니터와 동일 배율에서 수행했다. 배율 변경과 모니터 분리는 이 검사의 범위에 포함되지 않는다.

## Windows ARM64 미니 창 첫 표시와 복원

6922929 설치 파일과 06357fa 검사로 Alt+Space 호출 후 처음 보이는 미니 창을 10ms 간격으로 탐색했다. 각 배율에서 첫 관측, 중복 실행으로 최소화 복원, 단축키 재호출 세 번 모두 아래 외곽 좌표와 크기가 같았다. 원본 앱과의 직접 비교나 첫 관측 이전의 프레임까지 확인한 것은 아니다.

| 배율 | 작업 영역 | 메인 창 x,y 및 크기 | 미니 창 x,y 및 크기 | 하단 여백 |
| --- | --- | --- | --- | --- |
| [125%](https://github.com/Stack1245/ClassicChat/actions/runs/50963646328) | 1024×708 | 0,0 1024×708 | 263,15 498×678 | 15px |
| [150%](https://github.com/Stack1245/ClassicChat/actions/runs/50963650056) | 1920×1008 | 276,57 1368×894 | 630,132 660×858 | 18px |
| [175%](https://github.com/Stack1245/ClassicChat/actions/runs/50963653507) | 1920×996 | 162,0 1596×996 | 575,21 770×954 | 21px |

세 실행 모두 메인 웹뷰 포커스와 트레이 종료 검사를 통과했다. 175% 트레이 화면(462×309)에서 여섯 항목의 글자가 잘리지 않음을 확인했다.

## Windows ARM64 미니 창 복원

6922929 설치 파일과 a6b4996 검사로 중복 실행을 통한 최소화 복원과 Alt+Space 재호출 직후의 외곽 좌표·크기를 각각 측정했다. [125%](https://github.com/Stack1245/ClassicChat/actions/runs/50963240831)에서는 두 번 모두 (263, 15)에 498×678, [150%](https://github.com/Stack1245/ClassicChat/actions/runs/50963243503)에서는 (630, 132)에 660×858이었다. 두 환경 모두 가로 중앙과 하단 12 논리 픽셀 여백을 유지했다. 이전 150% 실패 당시 메인 창은 표시되고 응답했지만 비활성 상태였다. 이번 두 검사에서는 메인 창과 하위 웹뷰가 포커스를 받았다. 최초 표시 순간의 좌표와 원본 일치 여부는 별도 확인이 필요하다.

## Windows 6922929 첫 창과 확대 배율

ARM64 [수정 전 125%](https://github.com/Stack1245/ClassicChat/actions/runs/50960632175)에서 첫 창이 1140×745로 화면을 넘었다. 저장한 위치와 크기가 없는 경우에만 작업 영역에 맞췄다. [125%](https://github.com/Stack1245/ClassicChat/actions/runs/50962428180)에서는 (0, 0)에 1024×708, [150%](https://github.com/Stack1245/ClassicChat/actions/runs/50962431464)에서는 1920×1008 영역의 (276, 57)에 1368×894로 표시됐다. 트레이 메뉴는 각각 331×222와 397×266이며 여섯 항목을 화면에서 확인했다. 150% 최초 검사에서 최소화 전 웹뷰 포커스 대기가 만료됐다. 같은 설치 파일로 재시도해 통과했으며 간헐적 실패 원인은 미확인이다. 작은 화면의 원본 창과 직접 대조는 남았다.

[x64 빌드](https://github.com/Stack1245/ClassicChat/actions/runs/50961382854), [ARM64 빌드](https://github.com/Stack1245/ClassicChat/actions/runs/50961386204), [x64 업그레이드](https://github.com/Stack1245/ClassicChat/actions/runs/50962434490), [ARM64 재설치](https://github.com/Stack1245/ClassicChat/actions/runs/50962437200)가 통과했다. Windows EXE 두 개와 기존 ee82452 Universal DMG로 SHA256SUMS.txt를 생성하고 대조했다.

## Windows 84ed238 고대비 트레이 수정

c7397be에서는 고대비 전환 시 접근성 이름과 명령이 유지돼도 화면의 여섯 항목이 모두 사라졌다. 기존 그리기 방식을 유지하고 고대비에서는 Windows의 메뉴·선택 배경 및 글자색을 사용하도록 수정했다. [x64](https://github.com/Stack1245/ClassicChat/actions/runs/50960080157)와 [ARM64](https://github.com/Stack1245/ClassicChat/actions/runs/50960083438)에서 실행 중 어두운 테마, 고대비, 해제 후 밝은 테마로 전환했다. 세 단계 모두 267×179픽셀과 각 행의 글자 픽셀을 검사하고 화면 6장을 직접 확인했다. 고대비에서 앱 정보 복사도 통과했다. 100% 배율에서 시험했으며 다른 배율은 미확인이다.

[x64 빌드](https://github.com/Stack1245/ClassicChat/actions/runs/50958887827), [ARM64 빌드](https://github.com/Stack1245/ClassicChat/actions/runs/50958890882), [x64 업그레이드](https://github.com/Stack1245/ClassicChat/actions/runs/50960086458), [ARM64 재설치](https://github.com/Stack1245/ClassicChat/actions/runs/50960089336) 통과. dist/candidate-84ed238/v1.0.0에서 새 Windows 설치본 두 개와 기존 ee82452 DMG의 SHA256SUMS.txt를 생성하고 세 복사본을 대조했다.

## Windows c7397be 트레이 메뉴

기존 설치본의 어두운 트레이 메뉴는 267×138픽셀, 왼쪽 텍스트 여백 약 38픽셀이었다. Windows 기본 메뉴의 명령 ID와 이름을 유지하면서 항목을 직접 그리도록 변경했다. [x64](https://github.com/Stack1245/ClassicChat/actions/runs/50957956600)와 [ARM64](https://github.com/Stack1245/ClassicChat/actions/runs/50957959912)에서 100% 배율 기준 267×179픽셀, 행 간격 28픽셀, 왼쪽 여백 약 13픽셀, 배경 #1F1F1F를 확인했다. 여섯 항목의 이름과 호출 시험이 통과했다. 화면은 dist/50957956600-tray.png와 dist/50957959912-tray.png에 보존했다. 제품명·버전 및 시스템 외곽선 1픽셀 차이가 남는다. 고대비 모드에서는 기본 그리기를 사용하도록 구현했으며 고대비·다른 배율은 미검증이다.

[x64 빌드](https://github.com/Stack1245/ClassicChat/actions/runs/50956461129)에서 최초 설치 시험의 창 숨김 대기 시간이 초과됐고 해당 작업 재실행은 통과했다. [ARM64 빌드](https://github.com/Stack1245/ClassicChat/actions/runs/50956464760), [x64 업그레이드](https://github.com/Stack1245/ClassicChat/actions/runs/50957962747), [ARM64 재설치](https://github.com/Stack1245/ClassicChat/actions/runs/50957965122) 통과. dist/candidate-c7397be/v1.0.0에 두 설치본과 기존 ee82452 DMG의 SHA256SUMS.txt를 생성하고 복사본을 재검증했다.

## Windows 1d191ea 고정된 작업 표시줄 메뉴

GitHub 임시 호스트에서 앱을 고정하고 어두운 모드로 비교했다. [x64 기본](https://github.com/Stack1245/ClassicChat/actions/runs/50951629587)과 [ARM64 기본](https://github.com/Stack1245/ClassicChat/actions/runs/50951633129)에서는 고정 해제 다음에 창 닫기가 표시됐다. Windows 작업 끝내기 설정을 활성화한 [x64](https://github.com/Stack1245/ClassicChat/actions/runs/50952067594)와 [ARM64](https://github.com/Stack1245/ClassicChat/actions/runs/50952070185)에서는 두 항목 사이에 End task가 추가됐다. 네 실행 모두 Reload, Open companion window, Quit ClassicChat을 실제 클릭해 동작을 확인했다.

활성화한 화면은 dist/50952067594-jump-0.png와 dist/50952070185-jump-0.png에 보존했다. 100% 배율에서 메뉴 본체 약 294×265픽셀, 작업 행 간격 32픽셀과 항목 순서가 사용자 제공 화면과 일치했다. Windows 표시 언어, 앱 이름과 제품 아이콘은 다르다. 작업 끝내기는 OS가 제공하며 앱이나 설치 프로그램에서 사용자 설정을 변경하지 않는다.

## Windows 1d191ea 작업 표시줄 및 트레이 회귀 시험

[x64 밝게](https://github.com/Stack1245/ClassicChat/actions/runs/50951020812), [어둡게](https://github.com/Stack1245/ClassicChat/actions/runs/50951024002), [실행 중 모드 전환](https://github.com/Stack1245/ClassicChat/actions/runs/50951026828), [ARM64 밝게](https://github.com/Stack1245/ClassicChat/actions/runs/50951029770), [어둡게](https://github.com/Stack1245/ClassicChat/actions/runs/50951032634) 모두 통과했다. 실제 작업 표시줄 메뉴에서 Reload로 같은 메인 창의 ChatGPT 문서 교체, Open companion window로 미니창 표시, Quit ClassicChat으로 종료를 확인했다. [ARM64 트레이](https://github.com/Stack1245/ClassicChat/actions/runs/50951035617)도 통과했다.

두 아키텍처의 밝은 화면과 어두운 화면을 dist 아래 실행 번호별 PNG로 보존했다. 사용자 제공 기준 화면과 비교해 작업 세 항목의 순서와 아이콘 배치를 확인했다. 앱 이름과 제품 아이콘은 ClassicChat 고유 표시다. 시험 호스트는 영어·작업 표시줄 미고정 상태여서 한국어·고정 상태인 기준 화면과 시스템 항목이 다르다. 픽셀 단위 일치와 최소 OS 검증은 이 결과로 입증되지 않는다.

## Windows 1d191ea 재시작 후 명령줄 호출

--open-companion을 받는 동기 WM_COPYDATA 처리 중 WebView2를 만들지 않도록 단축키와 같은 직렬 작업 큐에 표시 요청을 전달한다. 이미 열려 있으면 숨기지 않고 다시 표시한다. [x64 빌드](https://github.com/Stack1245/ClassicChat/actions/runs/50948907986), [ARM64 빌드](https://github.com/Stack1245/ClassicChat/actions/runs/50948911341), [x64 업그레이드](https://github.com/Stack1245/ClassicChat/actions/runs/50950065405), [ARM64 재설치](https://github.com/Stack1245/ClassicChat/actions/runs/50950068745) 통과. 로컬 fmt, Clippy, Rust 17건(1건 제외), JavaScript 10건 통과.

새 호스트에서 최초 호출, 재시작 후 호출, 표시 중 재호출을 각각 검사했다. 재시작 후 발신 프로세스 종료와 원래 PID 소유 미니창 표시를 호출 시작부터 50ms 간격으로 관찰했다. [x64 1차](https://github.com/Stack1245/ClassicChat/actions/runs/50950055011) 60/183ms, [2차](https://github.com/Stack1245/ClassicChat/actions/runs/50950503217) 65/129ms, [ARM64 1차](https://github.com/Stack1245/ClassicChat/actions/runs/50950058034) 58/196ms, [2차](https://github.com/Stack1245/ClassicChat/actions/runs/50950506504) 72/217ms였다. 네 실행 모두 두 창의 재시작 후 초안 및 재호출 후 미니창 초안을 복사해 확인했다. 이전 후보에서 발생한 시간 초과는 재현되지 않았다. 표시 시간은 웹 콘텐츠 로딩 완료 시간과 구분한다.

dist/candidate-1d191ea/v1.0.0에서 아래 두 설치본과 기존 ee82452 DMG의 SHA256SUMS.txt를 생성하고 복사본을 재검증했다.

- x64 7b79ccb0c2bf68dd2b11416876873114625c5ce94b08efa4dfd63ead1dae3c7d
- ARM64 10048b9fbb8633aa4b7a4dfbed13d7cbd66a890dfebea2c566cd3d7d8ed949a7

## Windows 설치본의 초안 유지와 재시작

2566bdd 후보 [x64](https://github.com/Stack1245/ClassicChat/actions/runs/50948328857)와 [ARM64](https://github.com/Stack1245/ClassicChat/actions/runs/50948332724)에서 비로그인 메인 창 및 --open-companion으로 연 미니창에 각각 다른 시험 문구를 붙여넣었다. Alt+Space로 미니창을 숨기고 다시 표시한 뒤 각 입력란을 클릭해 전체 선택과 복사를 실행했다. 두 창에서 각각 입력한 문구가 유지됐다.

--quit로 종료한 뒤 클립보드를 초기화하고 재실행했다. 메인 창과 Alt+Space로 연 미니창 모두 마지막 미니창 문구가 복원됐다. 메시지는 전송하지 않았다. [이전 x64 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50947012361)은 재시작 후 메인 창 확인 뒤 시간 초과됐고 [ARM64 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50946630653)에서 재시작 후 --open-companion 호출이 실패했다. 재시작 직후 명령줄 경로는 별도 확인이 필요하다.

## macOS 15 설치본 재시작 후 초안

[Intel·Apple Silicon 재시작 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50945142892)에서 ee82452 설치본을 아키텍처별 두 번씩 트레이로 종료했다. 실행 프로세스가 사라진 것을 확인하고 클립보드를 시험 문자열로 덮은 뒤 새 PID로 재실행했다. 로그인하지 않은 홈 화면에서 미니창을 마지막으로 편집한 경우와 메인 창을 마지막으로 편집한 경우 모두 두 창의 입력란에서 복사한 값이 마지막 편집 문구와 일치했다.

종료 전 각 창에 다른 문구가 있어도 재시작 후에는 두 창에 같은 문구가 표시됐다. 창별 초안 두 개가 각각 복원되지는 않았다. 원본 앱과의 대조, 저장된 대화별 초안 및 로그인 세션 유지 여부는 별도 검증 대상이다.

## macOS 15 설치본의 초안과 복사

[Intel·Apple Silicon 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50944709970)에서 ee82452 DMG를 각각 새 환경에 설치하고 로그인 없이 chatgpt.com의 입력란을 사용했다. 두 환경 모두 메인 창에 시험 문구를 붙여넣은 뒤 트레이로 미니창을 처음 열자 같은 문구가 표시됐다. [첫 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50944452961)은 빈 입력란을 가정해 미니창 복사 결과가 달랐다.

미니창의 기존 문구를 전체 선택해 다른 시험 문구로 교체했다. Option+Space로 미니창을 숨기고 트레이에서 메인 창을 호출한 뒤 미니창을 다시 열었다. 각 입력란을 Command+A와 Command+C로 복사한 값이 해당 창에 입력한 문구와 일치했다. Classic Mode를 켠 뒤와 끈 뒤에도 미니창의 문구를 다시 복사해 확인했다. 메시지는 전송하지 않았다. 로그인 상태의 대화와 재시작 후 초안 복원은 이번 시험 범위에 포함되지 않는다.

## macOS 배포 후보 설치본의 로그인 진입

[8개 독립 설치 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50943824177)에서 ee82452 Universal DMG의 해시와 서명을 검사하고 macOS 15 Intel·Apple Silicon에 설치했다. 두 환경에서 각각 메인 창과 트레이로 연 미니창의 포커스 및 너비(912·440)를 확인했다. 접근성 API로 chatgpt.com의 Log in과 Google 또는 Apple 버튼을 선택했다. 해당 제공자의 HTTPS 호스트에서 활성화된 비밀번호 이외의 텍스트 입력란이 양수 크기로 노출되는 것을 8건 모두 확인했다.

계정 정보 입력·제출은 없었다. 인증 성공, 앱 복귀, 창 간 로그인 공유와 재시작 후 유지는 별도 검증 대상이다. 이 시험은 개발자 서명 및 공증 승인을 입증하지 않는다.

## macOS 화면 기록 권한과 후보 ee82452

[이전 후보 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50939013045)에서 기본 도구의 영역 선택은 통과했으나 설치본 경로에서 검은 이미지가 반환됐다. 이제 앱이 캡처를 시작하기 전 화면 기록 권한을 확인한다. 권한이 없으면 취소 또는 시스템 설정 열기를 제공한다.

[Universal DMG 빌드](https://github.com/Stack1245/ClassicChat/actions/runs/50939663014), [설치본 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50942722415), [업그레이드](https://github.com/Stack1245/ClassicChat/actions/runs/50942725315), [WKWebView 및 합성 PNG](https://github.com/Stack1245/ClassicChat/actions/runs/50942727770)가 통과했다. macOS 15 Intel과 Apple Silicon에서 기본 도구로 160×120 영역의 두 색상을 확인했다. 두 호스트 모두 ClassicChat에는 권한이 없어 메인 창 표시 및 숨김 상태에서 안내창 취소와 클립보드 보존을 확인했다. 권한 허용 후 앱의 영역 선택, 실제 첨부와 설정 열기 경로는 미검증이다. stapler 종료 코드 65와 Gatekeeper 거부 3은 유지됐다.

dist/candidate-ee82452/v1.0.0에 Windows 2566bdd 설치본 두 개와 새 DMG를 모아 SHA256SUMS.txt를 생성하고 세 복사본을 재검증했다. DMG SHA-256은 2797e1fa654d844ed51f22bacbef3c1f058be3c410a7d88eb505f0519f448569이다. Windows에서 fmt와 Clippy, Rust 17건(별도 시험 1건 제외), JavaScript 10건이 통과했다.

## macOS 15 설치본 메뉴 막대 전체 명령

[Intel·Apple Silicon 설치본 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50934459898)에서 두 환경 모두 기존 6개 명령과 아래 4개 명령을 실행했다. 각 명령을 선택할 때마다 상태 아이콘의 위치와 메뉴 10개 항목의 순서를 확인했다.

- Reload 후 기존 ChatGPT 버튼의 접근성 요소가 무효화되고 chatgpt.com 웹 영역에 새 버튼이 나타났다.
- Settings… 실행 후 포커스된 창의 settings.html 웹 영역에 체크박스가 나타났다. Command+W로 닫은 뒤 기존 메인 창의 위치와 크기가 유지됐다.
- Log Out 실행 후 미니창이 닫히고 기존 메인 창이 전경에서 포커스를 받았다. 비로그인 프로필이므로 인증 세션 무효화는 확인하지 않았다.
- Take Screenshot… 실행 후 ClassicChat의 screencapture 자식 프로세스를 확인했다. Escape로 취소하자 해당 프로세스가 종료되고 클립보드의 시험 문자열이 유지됐다. 화면 선택과 실제 대화 첨부는 수행하지 않았다.

## macOS 15 설치본 메뉴 막대 6개 명령 선행 시험

[창 호출 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50932664677)과 [확장 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50933401455)에서 Intel과 Apple Silicon 양쪽 모두 통과했다. 설치본 PID의 상태 아이콘과 실제 좌표의 접근성 요소를 대조하고 우클릭했다. 표시된 10개 항목의 문구와 순서를 ClassicChat의 메뉴 정의와 비교했다. 메뉴에서 440×572 미니창을 열고 두 창을 닫은 뒤 메인 창을 호출해 포커스와 원래 창 좌표·크기를 확인했다.

확장 시험에서 앱 정보 복사 결과를 제품명, 버전, macOS 버전과 CPU 아키텍처로 만든 예상 문자열과 바이트 단위로 비교했다. 항상 위와 Classic Mode를 각각 켰다가 끄면서 settings.json의 값을 확인했다. Quit ClassicChat 선택 후 프로세스 종료를 확인했다. 총 6개 명령의 동작을 검사했다. 설정의 시각적 효과, 나머지 4개 명령 실행과 원본 macOS 앱 대조는 이 시험에 포함되지 않는다.

## macOS 15 Dock 재호출과 창 포커스

[최종 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50931417894)에서 Intel과 Apple Silicon의 새 설치 및 재설치 후 각각 두 경로로 Dock을 호출했다. 설치 번들 경로와 Dock 아이콘의 AXURL을 대조하고 좌표의 접근성 요소가 같은 아이콘인지 검사했다. 메인 창과 미니창을 닫은 뒤 아이콘의 AXPress를 호출했다. 이어서 메인 창을 다시 닫고 Finder로 전환한 뒤 Dock 프로세스에 아이콘 좌표의 마우스 누름·뗌을 전달했다.

8건 모두 3초 후 기존 PID가 전경에 있었고 AXFocusedWindow가 존재했다. 화면에 표시된 메인 창의 위치와 크기도 닫기 전과 일치했다. [초기 전역 마우스 이벤트 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50929776324)에서는 창이 복원되지 않았다. 이번 결과는 Dock에 직접 전달한 합성 입력과 접근성 동작의 결과이며 물리 마우스 클릭과 채팅 입력란의 커서 위치는 확인하지 않았다.

## macOS 15 설치본 창 닫기와 백그라운드 호출

[Intel·Apple Silicon 설치본 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50928635889)에서 각 호스트의 최초 설치와 재설치 후 총 네 번 확인했다. 기본 상주 설정에서 활성 메인 창에 Command+W를 보내면 메인 창이 사라졌다. 같은 프로세스에 Option+Space로 440×572 미니창만 표시했고 Command+W로 다시 닫았다. macOS open 명령으로 앱을 재호출했을 때 기존 PID가 유지됐고 메인 창 좌표와 크기는 닫기 전과 같았다. Dock 아이콘 직접 클릭은 시험하지 않았다.

이어서 두 호스트에서 종료 상태의 설정 파일에 closeToTray와 startHidden을 false로 지정했다. 다시 실행해 메인 창 표시를 확인하고 Command+W를 보내자 앱 프로세스가 종료됐다. 같은 실행에서 단축키 연속 전환, 창 위치 복원, 재설치와 제거 시험도 통과했다.

## macOS 15 설치본 Option+Space 연속 입력

[입력 시간 분리 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50925926276)에서 누름과 뗌 사이에 대기 없이 입력 프로세스를 종료하면 두 호스트 모두 2초와 4초 관찰 시점에 전환 누락이 있었다. [독립 Carbon 대조군](https://github.com/Stack1245/ClassicChat/actions/runs/50926825018)은 입력 프로세스를 유지했을 때 누름과 뗌을 60회 모두 순서대로 받았다.

동일한 DMG에서 키를 뗀 후 입력 프로세스를 400ms 유지했다. [첫 실행](https://github.com/Stack1245/ClassicChat/actions/runs/50927307900)과 [반복 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50927903779) 모두 Intel·Apple Silicon의 최초 설치와 재설치에서 각 0·25·100ms의 누름 간격으로 미니창을 열고 숨겼다. 입력 도구 종료 2초와 4초 후 모두 예상한 창 상태였다.

반복 시험에서는 추가로 각 환경에서 한 프로세스로 10회씩 총 40회 입력했다. 매 입력 350ms 후 기존 메인 창의 좌표와 크기를 확인하고 홀수 회에는 440×572 미니창이 표시되고 짝수 회에는 메인 창만 남는지 검사했다. 모두 통과했다. 시험 도구만 변경했으며 최초 실패의 원인과 물리 키보드 동작은 확정하지 않았다.

## macOS 15 설치본 Option+Space

[Intel과 Apple Silicon 실행 기록](https://github.com/Stack1245/ClassicChat/actions/runs/50925394447)에서 동일한 Universal DMG 설치 직후와 재설치 후 총 네 차례 열기·숨기기를 확인했다. GitHub 호스트의 CGEvent로 Option 플래그가 있는 Space 누름과 뗌을 100ms 간격으로 전달했다. 각 입력 4초 후 창 목록을 조회했다. 첫 입력 후 메인 창과 440×572 미니창이 나타났고 두 번째 입력 후 기존 좌표와 크기의 메인 창만 남았다. 미니창 좌표는 호스트별로 (292, 125)와 (740, 411)이며 재설치 후에도 각각 같았다.

[선행 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50924965588)에서는 누름과 뗌을 연속 전달한 뒤 두 번째 입력 2초 후 한 호스트에서 미니창이 남았다. 입력 간격과 관찰 시점을 함께 변경했으므로 원인은 미확정이다. 실제 키보드의 빠른 입력과 반복 동작은 추가 확인이 필요하다. 다른 프로세스의 Carbon 등록 성공 여부는 대조군에서도 사용 중인 키를 구분하지 못해 판정에 사용하지 않았다.

## macOS 15 Universal DMG 제거와 재설치

Intel과 Apple Silicon의 GitHub 호스트에서 [후보 DMG](https://github.com/Stack1245/ClassicChat/actions/runs/50896774867)의 해시를 확인하고 임시 폴더에 설치했다. [기본 창 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50923185309)에서 처음 실행한 메인 창은 912×596이었다. [사용자 지정 창 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50923628177)에서는 앱 종료 후 저장 파일에 좌표 (78, 94)와 크기 752×484를 지정했다. 앱 번들만 제거하고 같은 DMG를 다시 마운트해 설치했다. 두 환경 모두 제거 전과 재설치 후 숨김 시작, 재호출 시 단일 창의 지정 좌표와 크기, 종료 후 프로세스 소멸, 최종 번들 제거 및 settings.json 바이트 일치 검사를 통과했다.

두 환경에서 번들 서명 무결성 검사는 통과했으나 앱과 DMG의 stapler validate는 종료 코드 65, Gatekeeper의 spctl 평가는 종료 코드 3으로 실패했다. 이 진단은 기능 시험 성공과 별도로 집계한다. macOS 14 실기와 원본 앱의 배치 대조는 이 시험에서 확인하지 않았다.

## macOS 15 WKWebView의 Google·Apple 계정 입력 화면

[a58023a 실행 기록](https://github.com/Stack1245/ClassicChat/actions/runs/50922007302)에서 Intel과 Apple Silicon 각각 메인 창·미니창과 Google·Apple의 네 조합이 모두 통과했다. 각 조합은 별도 앱 식별자로 실행했다. ChatGPT에서 Log in과 제공자 버튼을 누른 뒤 표시된 앱 웹뷰의 HTTPS 출처와 문서 출처가 해당 제공자의 허용 목록에 있는지 확인했다. 계정 입력란이 편집 가능하고 화면에서 중앙을 클릭할 수 있는 상태인지 검사했다.

GitHub 호스트에서 격리된 테스트용 디버그 빌드를 사용했다. 배포 DMG와 macOS 14에서의 동작은 이 시험 범위에 포함되지 않는다. 계정 정보를 입력하거나 제출하지 않아 인증 완료, 앱 복귀, 로그인 세션 공유 및 재시작 후 유지 여부는 별도로 확인해야 한다.

## Windows 설치본의 Google·Apple 계정 입력 화면

2566bdd 후보로 [x64](https://github.com/Stack1245/ClassicChat/actions/runs/50921117159)와 [ARM64](https://github.com/Stack1245/ClassicChat/actions/runs/50921359649)에서 아키텍처별 4개 조합이 통과했다. 각각 새 가상 머신에서 설치 후 메인 창 또는 미니창의 Log in을 실행하고 Continue with Google 또는 Continue with Apple을 선택했다. Windows UI Automation으로 ClassicChat 프로세스 소유 창 안에서 제공자 이름이 있는 문서와 표시·활성 상태의 계정 입력란을 확인했다.

계정 정보를 입력하거나 제출하지 않았다. 이 시험은 인증 완료, 제공자에서 앱으로 돌아오는 과정, 로그인 후 세션 공유와 재시작 후 유지를 확인하지 않는다.

## macOS 15 로그인 진입 화면 (1056475)

[Apple Silicon 첫 실행](https://github.com/Stack1245/ClassicChat/actions/runs/50919185371/attempts/1)과 [Intel 재시험](https://github.com/Stack1245/ClassicChat/actions/runs/50919185371/attempts/2)에서 격리된 WKWebView 시험 빌드로 메인 창과 미니창을 확인했다. chatgpt.com의 Log in 버튼 중심이 가려지지 않고 동일 요소가 3초간 유지된 뒤 DOM 클릭을 한 번 실행했다. 두 창에서 이메일 입력란, Google 및 Apple 버튼의 크기가 양수이고 웹뷰 안에 들어오며 중심 지점이 해당 요소 또는 자식 요소에 적중했다.

초기 시험에서는 클릭 후 숨겨진 폼만 확인된 경우가 있어 클릭 전 안정화 조건을 추가했다. Intel 첫 실행은 클릭 전 웹뷰 콜백이 끊겼고 원인은 미확정이다. 동일 커밋으로 실패한 작업을 다시 실행해 통과했다. DMG 설치본의 실제 마우스 조작, 제공자 인증, 계정 세션 유지는 이 시험 범위에 포함되지 않는다.

## Windows 설치본의 로그인 진입 화면

2566bdd 후보 [x64](https://github.com/Stack1245/ClassicChat/actions/runs/50915897016)와 [ARM64](https://github.com/Stack1245/ClassicChat/actions/runs/50916078986)에서 격리 설치 후 Windows UI Automation으로 메인 창의 Log in을 실행했다. 같은 프로세스의 미니창을 --open-companion으로 호출하고 미니창 안에서도 Log in을 실행했다. 두 아키텍처의 두 창에서 모두 활성화된 이메일 입력란, Continue with Google 및 Continue with Apple 버튼의 접근성 경계가 해당 창 안에 있음을 확인했다.

인증 제공자 버튼을 누르거나 계정 정보를 입력하지 않았다. 로그인 완료, 로그인된 대화, 두 창의 계정 공유와 재시작 후 인증 유지는 아직 검증하지 않았다.

## Windows x64 WebView2 설치 전 검사 (cccf467)

[격리된 설치 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50915294877)에서 2566bdd x64 실행 파일과 설치 스크립트를 사용했다. 시험 사본의 WebView2 등록 조회 경로만 임의의 빈 키로 변경해 컴파일했다. 실제 Edge 및 WebView2 등록은 변경하지 않았다.

- 등록이 없을 때 한국어와 영어의 안내문과 공식 다운로드 URL을 확인했다. 해당 대화 상자를 닫으면 종료 코드 1로 설치가 중단되고 대상 폴더가 생성되지 않았다.
- 무인 설치에서 빈 버전 및 0.0.0.0을 거부했다. 같은 시험 키에 사용자별 버전 130.0.2849.80을 설정하면 설치가 완료됐고 설치된 앱의 SHA256이 후보와 일치했다. 제거도 통과했다.
- 등록 상태에 따른 분기 시험이다. WebView2 자체가 없는 Windows 10 빌드 17763 장치에서 배포용 EXE를 실행한 결과는 아니다. 설치 스크립트의 MinVersion은 10.0.17763이고 macOS 번들의 minimumSystemVersion은 14.0이다.

## Windows 11 ARM64 일반 설치본 점프 목록 (fe86db0)

2566bdd ARM64 설치 파일로 [밝은 테마](https://github.com/Stack1245/ClassicChat/actions/runs/50913769362)와 [어두운 테마](https://github.com/Stack1245/ClassicChat/actions/runs/50913797965) 모두 통과했다. 설치 해시와 등록, 시작 메뉴 ID, 개별 Shell Link와 테마별 아이콘 경로를 확인했다. 실제 작업 표시줄에서 우클릭한 뒤 세 행의 순서와 표시를 확인하고 각 항목을 클릭했다. Reload 후 같은 메인 창에서 ChatGPT 문서의 접근성 식별자가 변경됐고 미니창 생성, 정상 종료, 제거까지 통과했다. 화면은 dist/jump-50913769362.png와 dist/jump-50913797965.png에 보존했다.

메뉴를 연 뒤 작업 표시줄 버튼이 44픽셀 이동한 사례가 있어 화면 대조 기준을 우클릭 당시 좌표로 고정했다. 앱 바이너리는 그대로다. 영문 Windows 11 가상 머신 100% 배율에서 확인했으며 Windows 10 최소 빌드나 다른 배율은 포함하지 않는다.

## Windows 11 ARM64 설치본 포커스와 트레이 재검증 (5f9c0df)

2566bdd ARM64 설치본으로 [첫 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50911860070)과 [독립 재시험](https://github.com/Stack1245/ClassicChat/actions/runs/50912236547)이 모두 통과했다. 아래 과거 기록에서 미해결이던 Windows 11 ARM64 호스트의 포커스와 트레이 실패를 해소했다. 앱 및 설치 파일은 변경하지 않았다.

- [설치 전 화면](https://github.com/Stack1245/ClassicChat/actions/runs/50910162310)에서 WWAHost가 Windows 개인정보 설정 화면을 표시했다. [초기 설정 직후](https://github.com/Stack1245/ClassicChat/actions/runs/50911063711) 대조 아이콘 등록과 트레이 동작이 회복됐지만 검색 창이 전경을 차지했다. 일회용 GitHub ARM64 환경에서만 알려진 화면을 확인해 선택 항목을 끄고 설정을 마친 뒤 검색 창을 닫았다. 시험 기준은 유지했다.
- 메인·미니창 최소화와 중복 실행 후 원래 창 및 웹뷰 포커스 복원, Alt+Space 호출·숨김·재호출, 외부 편집기 포커스와 선택 범위 복원, 미니창 메뉴 바 부재를 확인했다.
- 알림 영역 등록과 좌클릭 동작, 트레이 6개 항목 실행, 앱 정보 복사, 로그아웃 시 창 정리, 정상 종료, 설치 해시·등록·제거를 확인했다. 실제 로그인 계정의 서버 로그아웃, Windows 10 최소 빌드 및 물리 장치 검증은 포함하지 않는다.

## 실행 중 Windows 모드 변경 (2566bdd)

[수정 전 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50907584415)에서 앱 모드를 유지한 채 Windows 모드만 밝게 변경하면 기존 흰색 작업 아이콘이 남았다. 메인 창에서 Windows 설정과 테마 변경 메시지를 받아 시스템 모드가 바뀔 때 작업 링크를 갱신하도록 수정했다.

x64 일반 설치본에서 앱을 재시작하지 않고 [어두운 시스템에서 밝게](https://github.com/Stack1245/ClassicChat/actions/runs/50909285013), [밝은 시스템에서 어둡게](https://github.com/Stack1245/ClassicChat/actions/runs/50909314085) 전환했다. 앱 모드 설정은 그대로였다. 두 방향에서 Shell Link 세 개의 아이콘 경로 변경, 화면 대비, 메뉴 순서, Reload 후 문서 교체, 미니창 생성, 정상 종료가 통과했다. 화면은 dist/jump-50909285013.png 및 dist/jump-50909314085.png에 보존했다.

로컬 Clippy와 단위 시험 17개 통과. [Windows x64 설치·트레이](https://github.com/Stack1245/ClassicChat/actions/runs/50907957080), [업그레이드](https://github.com/Stack1245/ClassicChat/actions/runs/50909388201), [ARM64 빌드·설치](https://github.com/Stack1245/ClassicChat/actions/runs/50907960575), [재설치](https://github.com/Stack1245/ClassicChat/actions/runs/50909392349) 통과. dist/candidate-2566bdd/v1.0.0에 SHA256SUMS.txt 생성 및 재검증. macOS는 1a4ce48 DMG를 재사용했다. ARM64 상호작용, 최소 OS 실기, 로그인 계정 검증과 배포 서명 제약은 남아 있다.

| 파일 | SHA256 |
| --- | --- |
| ClassicChat-1.0.0-x64.exe | ee5bd2b299f46237106ca31ebbcfd78486e191e8200c850cc9c12645dc2c6ac0 |
| ClassicChat-1.0.0-arm64.exe | 82479cdd07202feac42d75568fa80d9b20e6d69e1f460d607c76ad11b3f04560 |
| ClassicChat_1.0.0_universal.dmg | d5ca8218a6e61f697105c58755ad3a2f3eb3523e79cdd523a9d1ffeaa183d056 |

## Windows x64 점프 목록 Reload 문서 교체 (1e0d5bd)

eb85952 일반 설치본으로 [어두운 테마](https://github.com/Stack1245/ClassicChat/actions/runs/50907118393)와 [밝은 테마](https://github.com/Stack1245/ClassicChat/actions/runs/50907143084)에서 통과했다. Windows 접근성 트리의 ChatGPT 문서에 버튼이 있고 문서 RuntimeId가 1초 간격으로 동일한지 확인했다. 점프 목록에서 Reload를 클릭한 후 같은 메인 창 핸들 아래 다른 RuntimeId의 ChatGPT 문서와 버튼을 확인했다. 이후 미니창 열기와 정상 종료도 통과했다.

초기 시험에서 WebView2 관찰용 연결을 열 수 없어 해당 설정을 제거했다. 최종 시험은 일반 실행 상태에서 문서 교체를 관찰했다. HTTP 응답이나 로그인된 대화의 복원 여부는 측정하지 않았다.

## Windows x64 점프 목록 밝은 테마와 어두운 테마

동일한 eb85952 설치 파일로 [어두운 테마](https://github.com/Stack1245/ClassicChat/actions/runs/50905661046) 및 [밝은 테마](https://github.com/Stack1245/ClassicChat/actions/runs/50905339710)에서 작업 표시줄 우클릭, 세 작업의 표시 순서와 클릭, 미니창 생성, 정상 종료와 제거가 통과했다. 어두운 테마 시험은 별도 GitHub 호스트에서 시작 전에 설정했다. 링크의 아이콘 경로와 메뉴 배경을 검사하고 실제 화면에서 밝은 선 아이콘 세 개를 확인했다. 실행 중 테마 전환과 Reload 후 웹 콘텐츠 갱신은 별도다.

어두운 테마의 100% 배율 영문 화면에서 직접 확인한 글자의 열별 픽셀 수를 기준으로 삼았다. 선택 강조된 첫 행은 별도 기준으로 비교했다. 원본 첨부와 달리 영문 Windows 시스템 항목, 첫 행 포커스 테두리, ClassicChat 이름·로고가 보였다. 로컬 증거는 dist/jump-50905661046.png에 있다.

## Windows 점프 목록 화면과 클릭 검증 (eb85952)

[이전 설치본 화면 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50902524958)에서 UI Automation으로 읽지 못했던 메뉴가 실제로 표시되는 것을 확인했다. 밝은 배경에서 기존 아이콘이 잘 보이지 않아 Windows 시스템 테마에 따라 아이콘을 선택하도록 변경했다. 어두운 배경용 기존 아이콘은 유지했다.

[새 x64 일반 설치 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50904493919)에서 시작 메뉴 ID와 대상, 각 Shell Link 제목·인수·아이콘 경로를 확인했다. 작업 표시줄 우클릭 후 밝은 테마 100% 배율에서 세 행의 글자 모양과 순서를 확인한 뒤 각각 클릭했다. Reload 뒤 프로세스 응답, Open companion window 뒤 미니창 생성, Quit ClassicChat 뒤 정상 종료와 제거를 확인했다. 새로고침에 따른 웹 콘텐츠 갱신, 어두운 테마 실화면과 실행 중 테마 변경은 이 시험에서 확인하지 않았다. 로컬 Rust 17개 시험과 Clippy가 통과했고 두 테마의 Shell Link 생성은 단위 시험으로 확인했다.

dist/candidate-eb85952/v1.0.0에서 SHA256SUMS.txt 생성 및 재대조 완료. [x64 설치·트레이](https://github.com/Stack1245/ClassicChat/actions/runs/50902951069), [업그레이드](https://github.com/Stack1245/ClassicChat/actions/runs/50904482465), [ARM64 빌드·설치](https://github.com/Stack1245/ClassicChat/actions/runs/50902954959), [재설치](https://github.com/Stack1245/ClassicChat/actions/runs/50904486930) 통과. ARM64 포커스·트레이는 별도 미해결이다. macOS는 1a4ce48 DMG를 재사용했다. 기존 서명 및 공증 제약은 유지된다.

| 파일 | SHA256 |
| --- | --- |
| ClassicChat-1.0.0-x64.exe | 31ab7e677c82c5f2ec29fb4343daa83297d434942f6534fcb777fef0a7248efd |
| ClassicChat-1.0.0-arm64.exe | 138b11b9083a2bbe6f12592100b9414a03f4d368e9107aa86d684e28da075da1 |
| ClassicChat_1.0.0_universal.dmg | d5ca8218a6e61f697105c58755ad3a2f3eb3523e79cdd523a9d1ffeaa183d056 |

## Windows x64 일반 설치와 점프 목록 개별 연결

[일반 설치 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50901120246)에서 52117d4 x64 설치본을 기본 경로에 설치했다. 시작 메뉴 바로가기의 System.AppUserModel.ID는 io.github.stack1245.classicchat이고 대상은 설치된 classicchat.exe였다. Windows가 기록한 CustomDestinations에서 Shell Link 3개를 분리하고 Windows 셸로 읽었다. 각 링크의 System.Title, 대상 실행 파일, 인수, 아이콘 경로와 인덱스 0이 아래 표와 순서대로 일치했다.

일반 설치에서도 작업 표시줄 우클릭과 메뉴 키 입력 후 UI Automation으로 첫 작업을 찾지 못했다. [Windows Server 2022 대조](https://github.com/Stack1245/ClassicChat/actions/runs/50900831510)에서는 작업 목록 컨테이너만 보였고 ClassicChat 버튼을 찾지 못했다. 두 시험 모두 전체 결과는 실패다. 실제 메뉴의 시각적 표시와 세 작업의 클릭 동작은 미확인이다.

## Windows x64 격리 설치본의 작업 표시줄 점프 목록

[설치본 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50899929377)은 아래 52117d4 x64 설치 파일의 해시를 확인한 뒤 격리 설치했다. 아이콘 파일 설치와 Windows CustomDestinations 파일 한 개에서 다음 세 종류의 문자열이 각각 같은 순서로 저장된 것을 확인했다.

| 작업 | 실행 인수 | 아이콘 |
| --- | --- | --- |
| Open companion window | --open-companion | companion.ico |
| Reload | --reload | reload.ico |
| Quit ClassicChat | --quit | quit.ico |

전체 시험은 실패했다. 작업 표시줄에서 ClassicChat 버튼 하나를 찾아 우클릭하고 포커스를 확인한 뒤 메뉴 키로도 시도했으나 UI Automation에서 첫 작업을 찾지 못했다. 저장된 문자열만으로 화면 표시, 각 항목과 명령의 연결, 클릭 실행을 판정할 수 없다. 격리 설치는 일반 설치의 시작 메뉴 바로가기를 생략하므로 일반 설치 환경에서도 확인이 필요하다. 이 시험은 트레이 우클릭 메뉴 시험과 별개다.

## 재시도 수정 포함 후보 1a4ce48

dist/candidate-1a4ce48/v1.0.0에 세 파일과 SHA256SUMS.txt를 생성하고 복사본을 재검증했다. Windows는 52117d4에서 빌드했다. 1a4ce48까지의 차이는 macOS 빌드 및 검증 워크플로 두 파일뿐이다.

| 파일 | SHA256 |
| --- | --- |
| ClassicChat-1.0.0-x64.exe | 9502fb41a63ccfdaafdf09b6de9f275f4eba53fb517b0775c33a8f4ea69f4521 |
| ClassicChat-1.0.0-arm64.exe | 8c445c150b6824df257d58fc4993b15655118833d2130be9f0484985e328e042 |
| ClassicChat_1.0.0_universal.dmg | d5ca8218a6e61f697105c58755ad3a2f3eb3523e79cdd523a9d1ffeaa183d056 |

- Windows x64 [패키지 및 트레이](https://github.com/Stack1245/ClassicChat/actions/runs/50894888979), [업그레이드](https://github.com/Stack1245/ClassicChat/actions/runs/50896328102) 통과. ARM64 [빌드](https://github.com/Stack1245/ClassicChat/actions/runs/50894893459), [재설치](https://github.com/Stack1245/ClassicChat/actions/runs/50896331719) 통과. 두 설치 파일 모두 Authenticode 미서명. [ARM64 상호작용](https://github.com/Stack1245/ClassicChat/actions/runs/50896324379)은 전경 WWAHost, 포커스 시간 초과 및 독립 아이콘 등록 실패로 미통과.
- [첫 DMG](https://github.com/Stack1245/ClassicChat/actions/runs/50896316916)의 번들 서명 검증이 실패해 [다시 빌드](https://github.com/Stack1245/ClassicChat/actions/runs/50896774867)했다. [macOS 15 Intel 및 Apple Silicon 새 설치](https://github.com/Stack1245/ClassicChat/actions/runs/50897941849)에서 빌드 출처, 해시, 두 아키텍처의 codesign --verify --deep --strict --all-architectures, 실행 및 [업그레이드](https://github.com/Stack1245/ClassicChat/actions/runs/50897945862)가 통과했다.
- 임시 서명(adhoc)이다. 두 환경 모두 앱과 DMG의 stapler validate 종료 코드 65, Gatekeeper 평가 거부(spctl 종료 코드 3)다. 이 두 진단은 기능 시험 성공과 별도로 기록한다. Developer ID 서명과 공증은 완료되지 않았다. 최소 OS 실기 및 실제 로그인 시험도 남아 있다.

## 연결 실패 후 대화와 로그아웃 경로 재시도 (0846de8)

오류 페이지의 Try again과 앱 새로고침이 일반 대화, GPT 대화 및 로그아웃 경로를 재사용한다. 원래 쿼리와 프래그먼트는 제거한다. 다른 경로는 홈으로 복귀한다. 로컬 Rust 시험 17개, Node 시험 10개와 Clippy가 통과했다. 로그아웃 경로 복원은 Rust 단위 시험으로 확인했다.

- [Windows x64 WebView2](https://github.com/Stack1245/ClassicChat/actions/runs/50893946406)에서 로컬 연결 실패 후 홈 복귀를 확인했다. 별도로 생성한 오류 화면에서 버튼과 새로고침 모두 /c/qa-123으로 요청하는 것을 전송 전에 확인했다.
- [macOS 15 Intel 및 Apple Silicon WKWebView](https://github.com/Stack1245/ClassicChat/actions/runs/50893941740)에서 로컬 연결을 응답 전에 끊고 오류 페이지의 버튼을 클릭했다. 원래 탐색 정책에서 /g/g-test/c/qa-123 경로를 확인하고 취소했다.

실제 로그인 계정의 대화 로딩 및 로그아웃 완료는 확인하지 않았다. 8cd2c21 설치 파일에는 이 변경이 없다.

## Windows x64 오류 화면에서 로그아웃 명령 (258e21d)

[네이티브 시험 7회](https://github.com/Stack1245/ClassicChat/actions/runs/50892409843)가 통과했다. 격리 프로필에서 미니창, 인증 팝업과 시험용 캡처 선택 창을 연 뒤 메인 창에 로컬 연결 오류 화면을 표시하고 숨겼다. 앱의 로그아웃 함수를 실행해 WebView2의 첫 이동 주소가 `https://chatgpt.com/auth/logout`임을 확인했다. 메인 창은 표시 상태로 복원됐고 세 보조 창은 모두 닫혔다. 기존 대화 경로 복귀 시험도 통과했다.

로컬 Clippy와 단위 시험 16개가 통과했다. 네이티브 시험은 별도 실행했다. 트레이 메뉴 직접 클릭, 실제 통신 장애, 로그인 계정의 서버 세션 종료는 이 시험에서 검증하지 않았다.

## Windows x64 오류 화면에서 대화 경로 복귀 (7d06876)

[네이티브 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50891242879)에서 기존 6회 실행과 별도 프로필의 초안·전환 시험이 통과했다. 메인 창에 앱의 연결 오류 페이지를 표시하고 미니창에 history.replaceState로 가상 경로 `/g/g-test/c/qa-123/?temporary=1#selection`을 설정했다. Ctrl+Shift+M을 누르자 메인 WebView2의 NavigationStarting에서 `https://chatgpt.com/g/g-test/c/qa-123`을 확인했다. 미니창은 숨고 메인 창이 포커스를 받았다.

시험에서 해당 요청은 전송 전에 취소했다. 실제 네트워크 단절과 재연결, 로그인 계정의 대화 로딩은 확인 범위에 포함되지 않는다. 제품 실행 코드는 8cd2c21과 동일하다.

## 8cd2c21 Windows 호스트 교차 시험

세 실행 모두 WTS 세션 2가 활성 상태였고 입력 데스크톱 읽기 가능, 전경 창 존재, 1024×768 모니터 1대, 작업 표시줄 존재, IsHungAppWindow=false였다. 시험은 세션 설정이나 전경 프로세스를 변경하지 않았다.

| GitHub Actions 호스트 | 시험 대상 | 메인 창 활성화와 자식 포커스 | 독립 아이콘 등록 | 결과 |
| --- | --- | --- | --- | --- |
| windows-latest | [x64 실행 파일](https://github.com/Stack1245/ClassicChat/actions/runs/50890270106) | 성공 | 성공 | 통과 |
| windows-11-arm | [ARM64 설치본](https://github.com/Stack1245/ClassicChat/actions/runs/50890274638) | 실패 | 실패 | 실패 |
| windows-11-arm | [같은 x64 실행 파일](https://github.com/Stack1245/ClassicChat/actions/runs/50890641485) | 실패 | 실패 | 실패 |

x64 실행 파일은 두 호스트에서 동일한 50887253225 아티팩트를 사용했다. 독립 아이콘은 호스트 기본 아키텍처의 PowerShell에서 생성했다. ARM64 호스트의 x64 시험 시작 시 전경 프로세스는 WWAHost였다. 프로세스 이름만으로 원인을 확정할 수 없다. ARM64 빌드에 국한되지 않는 증상이며, 독립 아이콘 등록이 정상인 ARM64 데스크톱에서 설치본 검증이 필요하다.

## 8cd2c21 설치 후보

메인 창 오류 복구 수정이 포함된 동일 커밋으로 빌드했다. 아래 이전 후보와 구분한다. 로컬 Node 시험 10개 통과. GitHub Actions ZIP 3개의 SHA256을 아티팩트 digest와 대조하고 tests/checksums.ps1로 dist/candidate-8cd2c21/v1.0.0/SHA256SUMS.txt를 생성해 복사본을 재검증했다. Windows EXE 두 개는 Authenticode 미서명이다.

| 파일 | SHA256 |
| --- | --- |
| ClassicChat-1.0.0-x64.exe | 235b8c4e9097f239a8f2959fd0b2ae352343463b80f7d01288780dded3014049 |
| ClassicChat-1.0.0-arm64.exe | 02d357f48314ccae004ac14c978c441bdac38d0d16c42f7e1104ffa01e3930c3 |
| ClassicChat_1.0.0_universal.dmg | 0b26842ace080742e5b01b326aef9a44a3ac9f19328538244cd4c08919276090 |

- Windows x64 [빌드와 설치본 창·트레이](https://github.com/Stack1245/ClassicChat/actions/runs/50887253225), [업그레이드](https://github.com/Stack1245/ClassicChat/actions/runs/50888604779) 통과.
- Windows ARM64 [단위 시험과 빌드](https://github.com/Stack1245/ClassicChat/actions/runs/50887257423), [재설치](https://github.com/Stack1245/ClassicChat/actions/runs/50888653990) 통과. [설치본 상호작용](https://github.com/Stack1245/ClassicChat/actions/runs/50888649694)은 실패했다. 최소화 전 메인 창은 보였지만 active와 child가 모두 false였다. 대조 아이콘과 앱 아이콘 모두 GetRect에서 0x80004005가 발생했다. 정상 작동하는 셸에서 포커스와 트레이를 다시 확인해야 한다.
- macOS [Universal 빌드와 이미지 검사](https://github.com/Stack1245/ClassicChat/actions/runs/50887261130), [새 설치](https://github.com/Stack1245/ClassicChat/actions/runs/50888472913), [업그레이드](https://github.com/Stack1245/ClassicChat/actions/runs/50888480157) 통과. 최소 지원 OS 실기와 실제 계정 검증은 포함하지 않는다.

## 메인 창 연결 오류 후 미니창에서 복귀

메인 창이 앱의 연결 오류 페이지에 있을 때 미니창에서 메인 창 열기를 실행하면 저장된 대화 경로로 다시 연결하고, 저장된 대화가 없으면 홈으로 연결한다. 정상 메인 창에서는 같은 대화를 다시 불러오지 않으며 미니창이 홈이면 기존 대화를 유지한다. 인증 화면은 이동 대상에서 제외한다.

Windows에서 recover_main_after_disconnect를 포함해 단위 시험 16개 통과, 1개 제외. cargo fmt 검사와 Clippy 통과. 실제 네트워크 복구 후 로그인 대화 전환은 별도 확인 대상이다. 기존 94fdf5b 설치 파일에는 이 변경이 없다.

## Windows 미니창에서 작성 중인 초안 유지 (d490514 시험)

[Windows x64 네이티브 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50885714585)에서 새 WebView2 시험 프로필로 chatgpt.com의 비어 있는 미니창 입력란을 확인했다. Windows 키 입력으로 qat를 한 글자씩 넣고 Shift+왼쪽 화살표로 마지막 t만 선택했다. Ctrl+Shift+M을 누르면 메인창으로 포커스가 옮겨가고 미니창이 숨었다. 트레이 호출 함수를 통해 다시 열었을 때 원래 입력 요소, 초안 전체, 마지막 글자 선택과 입력 포커스가 모두 유지됐다.

첫 시험은 전환 전 선택 확인 단계에서 실패했다. 이미 포커스를 가진 창을 매번 다시 활성화하지 않고 글자별 입력 완료를 확인하도록 시험을 수정했다. 실제 계정 로그인, 메시지 전송, 저장된 대화 이동 및 메인창으로의 초안 복사는 시험하지 않았다.

## macOS 설정 변경과 손상 복구 (72b0b59 시험, 94fdf5b 후보)

[macOS 15 Intel 및 Apple Silicon 네이티브 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50883284900)은 격리된 시험 빌드의 실제 설정 창과 Tauri 명령을 사용했다.

- 밝은 테마와 어두운 테마 각각 너비 520 및 380에서 배경색 전환과 가로 스크롤 부재를 확인했다. 표시 중인 입력란, 선택 상자, 버튼이 화면 좌우 경계 안에 있었다.
- 먼저 등록한 Control+Option+Shift+F10을 다시 저장하려 하자 오류가 표시됐고 기존 Option+Space 등록과 설정 파일 내용이 유지됐다.
- 설정 창에서 합성 키 이벤트로 Option+Command+J를 기록하고 메인창 호출, Classic Mode, 항상 위, 숨김 시작을 저장했다. 재시작 후 새 단축키 등록, 이전 단축키 해제, 트레이 체크 상태와 메인창 속성이 일치했다. 저장한 대상으로 호출 함수를 실행하면 메인창만 표시됐다. 물리 키 입력과 실제 트레이 클릭은 별도다.
- 손상된 settings.json은 settings.json.1.bak에 보존됐고 기존 settings.json.bak도 유지됐다. 기본 설정 파일이 재생성됐으며 창에서 Option+Space와 미니창 대상을 확인했다.

## macOS 저장소와 인증 팝업 (fd07316 시험, 94fdf5b 후보)

[macOS 15 격리 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50881224451)에서 Intel 및 Apple Silicon의 메인창이 chatgpt.com에 쓴 localStorage 및 IndexedDB 시험 값을 미니창과 다음 프로세스의 두 창에서 읽었다. auth.openai.com 팝업을 chatgpt.com으로 직접 이동한 뒤 같은 값을 읽었다. 로그아웃 명령은 메인창을 복원하고 미니창과 팝업을 닫았다.

두 일반 창의 get_settings 호출은 명시적으로 거부됐다. 인증 팝업에서는 두 출처에서 모두 해당 요청의 오류 콜백 ID가 부모 창의 미등록 콜백 진단과 일치했다. 성공 콜백 ID는 일치하지 않았다. 팝업의 Promise는 대기 상태로 남았다. 오류 경로는 확인했으나 팝업으로 거부 메시지가 직접 전달되지는 않았다. 이 시험은 Tauri 2.13.1의 scripts/core.js 콜백 등록 순서와 Wry의 공유 컨트롤러 동작에 의존한다. 라이브러리 변경 시 재확인한다.

시험 전용 코드와 워크플로만 변경했다. 실제 인증 제공자 로그인과 계정 세션 유지, 서버 로그아웃은 별도 검증 대상이다.

## macOS 미니창 배치와 설치 후보 (94fdf5b)

[Apple Silicon 최초 위치 오차](https://github.com/Stack1245/ClassicChat/actions/runs/50873986168)에서 미니창이 (292, 125) 대신 (292, 122)에 열렸다. macOS 최초 생성과 모니터 변경 시 크기 제한을 적용한 뒤 좌표를 다시 비교하고 필요한 경우 보정한다. 사용자가 같은 모니터에서 옮긴 위치는 유지한다.

- [macOS 15 네이티브 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50874722446)에서 Intel과 Apple Silicon 각각 세 프로필의 첫 실행과 재시작을 확인했다. 미니창 440×572, 하단 중앙 간격 12, 항상 위, 이동 및 390×418 변경, 숨김과 재호출, 재시작 복원 및 가상 모니터 분리 후 두 창의 작업 영역 복귀가 통과했다. 별도 시험 빌드에서 Option+Space 등록을 확인하고 트레이 처리 함수를 호출했다. 실제 키 입력과 물리 모니터 탈착은 포함하지 않았다.
- [Universal DMG 설치](https://github.com/Stack1245/ClassicChat/actions/runs/50876295145)와 [업그레이드](https://github.com/Stack1245/ClassicChat/actions/runs/50876518108)가 두 아키텍처에서 통과했다.
- [Windows x64](https://github.com/Stack1245/ClassicChat/actions/runs/50875435932)와 [업그레이드](https://github.com/Stack1245/ClassicChat/actions/runs/50877019887)가 통과했다. ARM64 [재설치](https://github.com/Stack1245/ClassicChat/actions/runs/50877024228)는 통과했지만 [입력 포커스와 트레이](https://github.com/Stack1245/ClassicChat/actions/runs/50876678756)는 실패했다.

두 EXE는 미서명이다. dist/candidate-94fdf5b/SHA256SUMS.txt를 각 설치 검사에서 사용한 해시와 대조했다.

    55694320c8371e77cf0cdf0985602a66c3c410fc79aa50e2ad9c437319b8a89e  ClassicChat_1.0.0_universal.dmg
    59980b04bb7251e6a4b86dd561124d37cd225215b84cdcfaa4151013b70ab463  ClassicChat-1.0.0-arm64.exe
    dbf44dbccdcc7192dffa14025a1f096f92b0ce35fe5570472917251bc4515f2b  ClassicChat-1.0.0-x64.exe

## macOS Universal 업그레이드 (a912780 후보)

공개 v0.1.0 DMG와 후보 DMG의 SHA-256을 확인하고 macOS 15의 Intel 및 Apple Silicon 호스트에서 같은 경로의 앱 번들을 교체했다. Core Graphics로 각 프로세스의 화면에 표시된 메인창 위치와 크기를 포인트 단위로 측정했다.

- [기본 설정 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50872339258)은 교체 전후 Apple Silicon (112, 46), Intel (560, 118)에서 모두 800×600이었다.
- [사용자 지정 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50872711648)은 시험 프로필의 저장된 좌표와 크기를 변경하고 v0.1.0을 다시 실행했다. 두 환경 모두 v0.1.0과 후보에서 (52, 82), 704×426으로 측정됐다. 단축키 Ctrl+Alt+F10, 단축키 비활성화, 항상 위 설정을 넣은 구버전 설정 파일이 바이트 단위로 유지됐고 기존 호출 대상 main이 보존됐다.

실기 macOS 14, 실제 계정 세션과 미니창 복원은 이 시험에 포함되지 않는다.

## Windows 업그레이드와 재설치 (a912780 후보, 278a3ca 시험)

- [Windows x64](https://github.com/Stack1245/ClassicChat/actions/runs/50871860631)는 공개된 v0.1.0 설치 파일의 고정 SHA-256을 확인하고 설치한 뒤 같은 경로에 v1.0.0 후보를 덮어 설치했다. 설치된 실행 파일은 같은 빌드의 원본과 일치했다.
- [Windows ARM64](https://github.com/Stack1245/ClassicChat/actions/runs/50871865466)는 v0.1.0 Windows용 ARM64 배포본이 없어 v1.0.0 후보를 같은 경로에 두 번 설치했다. 재설치 전후 실행 파일 해시가 일치했다.
- 두 환경 모두 첫 설치 후 시험용 설정과 창 상태를 기록했다. 두 번째 설치에서 파일 해시가 유지됐고 실행된 메인창의 좌표 (76, 58), 내부 크기 718×451, 항상 위 속성을 Win32로 확인했다. 등록 정보와 시작 메뉴 식별자를 확인하고 정상 종료와 제거 후 설정 파일과 창 위치 보존을 검증했다. 실제 로그인 프로필, 키보드 포커스와 트레이 동작은 이 시험에 포함되지 않는다.

## macOS 키 이름과 Windows 미니창 호출 (a912780)

- [macOS 15 WKWebView 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50866051395)에서 실제 설정 HTML과 모의 IPC로 기본 Option+Space, 대체 Control+Option+Space와 Option+Command+J 기록 및 Alt+Super+J 저장 요청을 두 아키텍처에서 확인했다. 실제 전역 키 등록은 별도다. 로컬 JavaScript 10개와 Rust 15개 시험, Clippy 통과.
- [이전 x64 패키지 검사](https://github.com/Stack1245/ClassicChat/actions/runs/50866115220)에서 이전 실행 이력이 있을 때 최초 호출이 두 번 실패했다. [깨끗한 환경](https://github.com/Stack1245/ClassicChat/actions/runs/50867754586)에서는 통과했다. Windows 단축키 콜백에서 창을 만드는 대신 별도 스레드에서 요청을 순서대로 처리하도록 바꿨다. [x64 재검사](https://github.com/Stack1245/ClassicChat/actions/runs/50869492418)는 기존 실행 순서와 별도 설치 환경 모두 통과했다. 최초 실패의 정확한 원인은 확정하지 못했다.
- [Universal DMG](https://github.com/Stack1245/ClassicChat/actions/runs/50870699858)는 macOS 15 Intel 및 Apple Silicon에서 설치, 실행, 중복 실행과 숨김 시작 후 재호출을 통과했다. [ARM64](https://github.com/Stack1245/ClassicChat/actions/runs/50870781070)는 설치 후 프로세스가 응답했지만 키보드 포커스와 알림 영역 검사가 실패했다. 독립 아이콘 등록도 실패했다.

Windows 설치본은 미서명이다. dist/candidate-a912780/SHA256SUMS.txt의 파일 해시를 각 설치 시험 로그와 대조했다.

    e0a8af206dfc1668813a9506e51390364c524d88d341b62bce2ef4620d340f04  ClassicChat_1.0.0_universal.dmg
    fdd6d7ee589e6dfa02c5f429454190ce38b3b49be5918e567cce2516a4264c8b  ClassicChat-1.0.0-arm64.exe
    a23ddd431287a184249011890c3d5efb30a473dc27f882ab4d15b8d25beb479c  ClassicChat-1.0.0-x64.exe

## Windows 첫 호출과 키보드 포커스 (54ab7da)

a8a0f86 후보로 키보드와 트레이 검사를 분리했다. 키보드가 실패해도 트레이 검사를 실행하며 두 결과 모두 통과해야 한다.

- [x64 실행 파일](https://github.com/Stack1245/ClassicChat/actions/runs/50865163880)에서는 메인창의 자식 창에 포커스가 있었다. Alt+Space 최초 입력으로 미니창이 생성됐다. 숨김, 재호출, 외부 편집기 복귀 및 트레이 검사가 통과했다.
- [ARM64 설치본](https://github.com/Stack1245/ClassicChat/actions/runs/50865158858)에서는 시작 직후와 12초 뒤 모두 메인창이 표시됐고 최소화되지 않았으나 활성 창이 아니었다. 입력 대상 확인이 실패해 단축키를 보내지 않았다. 작업 표시줄은 있었지만 대조 아이콘도 등록되지 않았다. ARM64의 단축키 동작과 트레이는 대화형 환경에서 재확인해야 한다.

## Windows 연속 호출 수정 및 설치 후보 (a8a0f86)

[이전 x64 빌드 재현](https://github.com/Stack1245/ClassicChat/actions/runs/50862258712)에서 외부 편집기의 선택 영역은 유지됐으나 빠른 Alt+Space 재입력 뒤 미니창이 숨지 않았다. Windows에서는 MOD_NOREPEAT 등록을 사용하므로 뒤늦은 키 해제 통지에 의존하는 중복 차단을 제거했다. macOS 동작은 유지했다.

- [Windows x64](https://github.com/Stack1245/ClassicChat/actions/runs/50862766953) 실행 파일과 별도 설치본 모두 외부 WinForms 편집기에서 미니창 호출 및 숨김 후 포커스, 초안과 선택 범위(시작 4, 길이 0 및 3)를 복원했다. 대화 입력란 내부의 커서 유지 여부는 별도다. 로컬 Clippy와 단위 시험 15개가 통과했다.
- [ARM64 빌드](https://github.com/Stack1245/ClassicChat/actions/runs/50862763664)는 통과했다. [설치 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50864103044)에서 대조 아이콘 등록이 실패했고 알림 영역 조회 시간 초과로 단축키 시험까지 도달하지 못했다.
- [Universal 빌드](https://github.com/Stack1245/ClassicChat/actions/runs/50862759405) 및 [macOS 15 Intel과 Apple Silicon](https://github.com/Stack1245/ClassicChat/actions/runs/50863872749) 설치, 단일 인스턴스와 숨김 시작 후 재호출이 통과했다.

두 EXE는 미서명이다. dist/candidate-a8a0f86/SHA256SUMS.txt를 각 설치 시험의 해시와 대조했다.

    cb486c15420c130ca9775be09d8b382df3a30b88d57f26541464c38e862142e6  ClassicChat_1.0.0_universal.dmg
    c4454abab819b4ab5aceac61b9da364a78bba68f213b2b9a5da32610ca864623  ClassicChat-1.0.0-arm64.exe
    cbedef1d87349d3478290d8412c44c62a98b922a6aadec88cd207c43aac3f911  ClassicChat-1.0.0-x64.exe

## Windows x64 중복 실행과 Alt+Space (2225fe2)

[중복 실행 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50861167771)과 [단축키 포함 재시험](https://github.com/Stack1245/ClassicChat/actions/runs/50861502949)은 4959baa 빌드의 실행 파일을 사용했다. 메인창과 미니창을 각각 최소화한 뒤 일반 실행과 --open-companion 실행으로 두 번째 프로세스가 정상 종료되고 기존 창과 동일한 WebView2 자식 창 핸들이 키보드 포커스를 되찾는 것을 확인했다.

GitHub 전용 Windows 환경에서 SendInput으로 Alt+Space를 눌렀다 떼면 미니창이 숨고 메인창의 브라우저가 포커스를 받았다. 다시 입력하면 같은 미니창의 브라우저로 포커스가 돌아왔다. 각각 400ms 후에도 표시 상태가 유지됐다. 다른 앱에서 호출하거나 대화 입력란의 커서 위치가 유지되는지는 이 시험에서 확인하지 않았다.

## Windows WebView2 저장소와 로그아웃 창 처리 (72d83d9)

[Windows 통합 시험 6회 실행](https://github.com/Stack1245/ClassicChat/actions/runs/50860066264)이 통과했다. 격리된 프로필에서 메인창이 chatgpt.com의 localStorage와 IndexedDB에 시험용 값을 기록했다. 미니창에서 같은 값을 확인했고 프로세스를 다시 시작한 뒤 두 창에서 재확인했다. auth.openai.com 팝업을 chatgpt.com으로 직접 이동한 후 같은 출처에서 두 값을 읽었다. 로그아웃 명령은 숨긴 메인창을 복원하고 미니창과 팝업을 닫았다.

쿠키나 토큰을 읽지 않았다. 실제 계정 로그인, 인증 공급자의 리디렉션, 로그인 상태 유지와 서버 세션 종료는 별도 확인 대상이다.

## Windows 단축키 입력 (890107b)

[Windows 네이티브 통합 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50857604535)에서 전용 GitHub 호스트의 시험 창과 WebView 포커스를 확인한 뒤 Windows SendInput으로 다섯 번 입력했다. 메인창의 Ctrl+Shift+S로 캡처 선택창이 열렸다. 메인창과 미니창의 Ctrl+,로 기존 설정 창이 포커스를 받고 캡처 대상이 유지됐다. 미니창의 Ctrl+Shift+O로 홈 화면을 열었고 Ctrl+Shift+M으로 최소화된 메인창을 복원하고 미니창을 숨겼다. 로컬에서는 직접 함수 호출을 유지한다. 물리 키보드, 실제 계정의 대화 전환과 원본 앱의 키 배치 비교는 이 시험에 포함되지 않는다.

## 세 플랫폼 설치 후보 (a328093)

Windows x64는 빌드 커밋 4959baa와 a328093 사이에 이 문서만 바뀌어 앞서 시험한 설치 파일을 사용했다. 세 파일은 dist/candidate-a328093에서 SHA256SUMS.txt로 다시 대조했다.

- [Universal 빌드](https://github.com/Stack1245/ClassicChat/actions/runs/50854611950)와 [macOS 15 Intel 및 Apple Silicon 설치 검사](https://github.com/Stack1245/ClassicChat/actions/runs/50855875133)가 통과했다. 같은 DMG에서 두 아키텍처, 최소 OS 설정, 실행과 창 표시 상태를 확인했다. macOS 14 실기 확인은 남아 있다.
- [ARM64 빌드](https://github.com/Stack1245/ClassicChat/actions/runs/50854617007)는 통과했다. [별도 설치 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50856040311)에서 해시, 작업 목록 아이콘 설치와 앱 초기화가 통과했다. 독립 Win32 아이콘 등록이 실패했고 대조 아이콘과 앱의 좌표 조회가 모두 0x80004005를 반환했다. 트레이 시험은 시간 초과로 실패했다. 정상적인 알림 영역이 있는 Windows ARM64 환경에서 검증해야 한다.

    9cde8737725b2ebc6fe3cbdd072f3a2a77717a811f896f6ab97373ea33fe4a7f  ClassicChat_1.0.0_universal.dmg
    d94e9cde02f85ccf25bbb6b62b5a2401cae6f6da868a08e56d7f2ae9aef954e5  ClassicChat-1.0.0-arm64.exe
    ad2e3b4ee80408823257fd780d3357ba45929d2eb70f1a12366688955fc2ec71  ClassicChat-1.0.0-x64.exe

## Windows 작업 표시줄과 트레이 (4959baa)

- [Windows x64 설치 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50852607887)에서 설치 전후 트레이 여섯 항목의 순서와 실행, 미니창 메뉴 표시줄 부재, 로그아웃 후 창 전환, 종료를 확인했다. 이전 트레이 추가 항목 기록은 과거 빌드에 해당한다.
- 작업 목록의 미니창, 새로고침, 종료용 링크와 설치된 아이콘 세 개를 검사했다. 하단 시스템 항목과 색상은 Windows가 관리한다. 제품명과 버전은 ClassicChat 1.0.0을 사용한다. 원본과 화면 단위 비교, Ctrl+, 설정과 Ctrl+Shift+S 캡처의 실물 키 입력, 실제 계정 세션 검증은 남아 있다.
- 로컬 Clippy 통과, 단위 시험 15개 통과. 로컬 캡처 창 포커스 대기 시간 초과 이후 [별도 Windows 통합 시험](https://github.com/Stack1245/ClassicChat/actions/runs/50852655369)에서 설정, 캡처, 창 위치 복원과 모니터 제거 대응이 통과했다.
- 서명 없는 x64 후보 ClassicChat-1.0.0-x64.exe의 SHA-256은 ad2e3b4ee80408823257fd780d3357ba45929d2eb70f1a12366688955fc2ec71이다. 다운로드 후 재확인했다.

## Windows 캡처 통합 시험

로컬 Windows에서 native.ps1 5회와 Clippy가 통과했습니다. 두 WebView 간에 합성 영상에서 선택한 80×40 영역을 Attach 명령으로 전달했습니다. 한 번만 도착한 PNG를 디코딩해 캡처 프레임의 RGBA 12,800개 값과 대조하고 초안 유지를 확인했습니다. 수신 창은 시험용 로컬 페이지로 고정했으며 포커스는 별도로 검사했습니다. 실제 계정의 첨부 여부는 확인하지 않았습니다.

[첫 독립 환경 시험](https://github.com/stack1245/ClassicChat/actions/runs/50849075568)은 설정 시험에서 격리 프로필의 DevToolsActivePort 파일을 찾지 못했습니다. 해당 파일을 최대 10초간 기다리도록 변경했습니다.

## Windows x64 설치본 0638358

[Windows x64 검사](https://github.com/stack1245/ClassicChat/actions/runs/50845130349)에서 빌드한 실행 파일과 별도 환경에 설치한 실행 파일 모두 Win32 GetMenu로 미니 창의 메뉴 막대가 없음을 확인했습니다. 알림 영역 콜백으로 연 트레이 메뉴의 Take Screenshot… 항목을 호출한 뒤 미리보기 창을 닫아 메인 창과 기존 미니 창이 그대로 표시됨을 확인했습니다. 로그아웃 명령에 따른 창 전환과 종료, 설치·등록·제거도 통과했습니다. 실제 화면 선택, 이미지 업로드와 로그인 계정의 세션 해제는 이 검사 범위에 포함되지 않습니다.

dist/verified-0638358/ClassicChat-1.0.0-x64.exe의 SHA-256은 `65c5526edd48bff3193cca077952273d4dbef636e401465c031f3589f7a326ff`입니다. GitHub 압축 파일의 해시를 대조하고 압축 해제 후 설치 시험에 사용한 해시와도 대조했습니다. 서명되지 않은 Windows x64 후보입니다.

## Windows 트레이 캡처 대상 유지

트레이로 포커스가 이동할 때 Windows 전면 창 핸들로 확인한 최근 대화 창을 최대 15초간 캡처 시작 대상으로 유지합니다. 미리보기 중에는 이 시간 제한을 적용하지 않습니다. 첨부 시 창과 대화 주소, 입력란을 다시 확인하며 숨김·최소화된 창은 제외합니다.

Clippy와 Windows native.ps1 5회 통과. 설정 창으로 포커스를 옮겨 메인·미니 각각의 선택 유지와 숨긴 미니 창에서 메인 창으로 자동 전환되지 않는 동작을 확인했습니다. 실제 트레이를 통한 화면 선택과 원격 첨부 수락은 별도 검증이 필요합니다. 아래 설치 파일은 이 수정 이전 빌드입니다.

## Windows 미니 창 WebView2 단축키

Windows에서는 메뉴를 연결하지 않고 미니 창의 AcceleratorKeyPressed 처리기로 Ctrl+Shift+O와 Ctrl+Shift+M을 구분합니다. 키를 누르고 있을 때 반복 호출은 무시합니다. Clippy, Rust 15건(키 조합 2,048개 포함), native.ps1 5회가 통과했습니다. 창 재생성 후 처리기 등록, 두 창의 메뉴 부재, 새 대화 및 메인 창 복원 명령을 검사했습니다. 첫 시험에서 로그인 리디렉션이 발생해 지정된 메인 창 시험 주소를 그대로 보존한 경우만 주소 비교에 반영했습니다. 실제 물리 키 입력은 미확인입니다.

x64 릴리스 빌드와 설치·등록·제거, WebView 초안 및 재시작 검사를 통과했습니다. dist/windows-webview-shortcuts/ClassicChat-1.0.0-x64.exe SHA-256은 `a215399e955fb1f4863c5ddfddc7a7e236be1868aa9899b3776cb1d3f74da2f9`입니다.

## Windows 미니 창 메뉴 막대 제거 및 캡처 미리보기

미니 창의 New Chat / More 줄을 제거했습니다. Windows native.ps1 5회 통과. 최초 표시와 다시 열기에서 메뉴 막대가 숨겨졌고 두 단축키 명령의 등록 및 창 크기 복원을 확인했습니다. 실제 키 입력은 별도 검증 대상입니다. Clippy와 x64 릴리스 빌드, 설치, 해시 대조, 등록, 제거가 통과했습니다.

dist/windows-no-menu/ClassicChat-1.0.0-x64.exe SHA-256은 `1ddeb92ca03bf946b27d6d35a0c1a40003b0640eb4b7af8026da4cb03915f363`입니다. 이전 세 플랫폼 후보와 별도입니다.

캡처 시험에서는 WebView2의 합성 영상 한 프레임을 얻은 뒤 트랙이 종료되고 역방향 영역 선택이 적용됐습니다. 로컬 입력란에 합성 PNG를 한 번 전달하고 초안을 유지했으며 재전달과 입력란 교체 시 전달을 거부했습니다. 실제 화면 선택과 ChatGPT의 첨부 수락은 미검증입니다. Windows에는 별도 미리보기와 Attach 단계가 있습니다.

## 미니 창 배율과 중앙 정렬

작업 영역과 창의 물리 픽셀 크기로 중심과 하단 여백을 계산합니다. 화면 이동 후 테두리와 메뉴 크기를 다시 측정하고 최소·최대 크기를 갱신합니다. 125%, 150%, 175%에서 작업 영역 너비 1200~4999픽셀과 음수 원점을 조합한 11,400건의 계산을 검사했습니다. 서로 다른 배율의 물리 모니터 간 이동은 추가 확인이 필요합니다.

Windows Clippy, Rust 14건과 native.ps1 5회가 통과했습니다. 작업 영역 1920×1032에서 메인 창 (504,218), 미니 창 (740,448)을 다시 확인했습니다. 아래 설치본은 배율 수정 이전 빌드입니다.

## 이전 설치 후보 a31d9c7

Windows fmt, Clippy, check, Rust 12건, JavaScript 9건, native.ps1 5회 통과. 작업 영역 1920×1032에서 메인 창 912×596 (504,218), 미니 창 440×572 (740,448)을 확인했습니다. 로컬 x64 설치·제거, v0.1.0 업그레이드와 프로필 보존, WebView 초안과 재시작 검사도 통과했습니다. [x64 CI](https://github.com/stack1245/ClassicChat/actions/runs/50835723514)에서 트레이 로그아웃 후 창 전환과 종료를 확인했습니다.

[ARM64 빌드 및 설치·제거](https://github.com/stack1245/ClassicChat/actions/runs/50835718869)는 통과했습니다. [동일 해시 설치본 실행](https://github.com/stack1245/ClassicChat/actions/runs/50836796283)에서 기본 미니 창 설정과 숨김까지 확인했습니다. [하위 창 추가 검사](https://github.com/stack1245/ClassicChat/actions/runs/50837486070)에서 TrayNotifyWnd의 접근성 하위 요소가 0개였고 알림 아이콘 좌표 조회가 시간 초과됐습니다. ARM64 트레이 검사는 실패이며 원인은 미확정입니다. Windows 설치 파일은 둘 다 미서명입니다.

[Universal 빌드](https://github.com/stack1245/ClassicChat/actions/runs/50835714321)와 [Intel 및 Apple Silicon macOS 15 검사](https://github.com/stack1245/ClassicChat/actions/runs/50836740882)가 통과했습니다. 두 환경의 DMG 해시와 배포 대상 14.0, 단일 실행, 숨김 시작, 재호출을 확인했습니다. 최소 OS 실기, 실제 로그인·대화, Windows 자동 첨부, macOS 앱 연동과 원본 대조는 남아 있습니다.

tests/checksums.ps1로 작성하고 재대조한 dist/v1.0.0/SHA256SUMS.txt

```text
9bb4b57942d274fe5103173fb5ab94da692daeaa74cf5b9859339b1f3ea7dcf5  ClassicChat-1.0.0-x64.exe
13c53d69c5523635361a6d709f59dc447044738bf40ab002138d8952ffbb1221  ClassicChat-1.0.0-arm64.exe
373a32167493566b1d324870849ad040c93661d78b1091818d90b9f6e92b925b  ClassicChat_1.0.0_universal.dmg
```

### Windows 알림 영역 대조 시험 e20bdb5

동일한 시험 코드로 ClassicChat과 독립된 Win32 아이콘을 등록하고 Shell_NotifyIconGetRect 결과를 비교했습니다. [x64](https://github.com/stack1245/ClassicChat/actions/runs/50838064188)는 대조 아이콘 등록과 두 아이콘의 좌표 조회가 모두 성공했고 메뉴와 종료 검사까지 통과했습니다. [ARM64](https://github.com/stack1245/ClassicChat/actions/runs/50838005530)는 같은 설치본 해시를 확인했지만 대조 아이콘 등록이 실패했습니다. 두 아이콘의 좌표 조회는 모두 0x80004005를 반환했습니다. 이 환경에서는 앱과 독립적인 알림 영역 문제도 재현됩니다. 앱 자체의 ARM64 동작은 대조 아이콘이 정상 등록되는 Windows ARM64 데스크톱에서 다시 검증해야 합니다.

## macOS 캡처 대상 확인 cc16f08 / 597ef86

[macOS 15 Intel 및 Apple Silicon 회귀 시험](https://github.com/stack1245/ClassicChat/actions/runs/50835357362)에서 주소와 입력창 ID가 같더라도 입력창이 교체되거나 문서가 다시 로드되면 자동 첨부하지 않는 것을 확인했습니다. 원래 입력창에는 합성 PNG 한 장만 붙여넣고 초안을 유지했습니다. 로컬 WKWebView에서 검사했으며 아래 DMG는 이 수정 이전 빌드입니다.

## macOS 선택 영역 첨부 0e00d23

[macOS 15 Intel 및 Apple Silicon 시험](https://github.com/stack1245/ClassicChat/actions/runs/50833367337)에서 로컬 WKWebView에 합성 PNG를 한 번 붙여넣고 초안이 유지되는 것을 확인했습니다. 선택 결과가 없거나 클립보드가 변경되면 쓰지 않고, 대상 URL이 일치하지 않으면 자동 붙여넣기를 건너뜁니다. 시험에서는 실제 화면을 캡처하거나 전송하지 않았습니다. Windows Clippy와 Rust 단위 시험 12건도 통과했습니다.

[Universal DMG 빌드](https://github.com/stack1245/ClassicChat/actions/runs/50833587656) 및 [동일 DMG의 두 아키텍처 실행](https://github.com/stack1245/ClassicChat/actions/runs/50834474927)이 통과했습니다. SHA-256은 `29ecc1823dbea22fbdceb51c0e3cc5567d9320413693517983d5cb621406b9d8`입니다. 배포 대상 14.0, 단일 실행, 숨김 시작, 재호출을 확인했습니다.

실제 선택 도구 권한과 취소, 로그인된 대화에서의 첨부 미리보기, Windows 자동 첨부, 최소 OS 실기는 남아 있습니다. macOS에서도 입력창에 포커스가 없으면 수동 붙여넣기가 필요합니다.

## 트레이 로그아웃 4eb2383

[Windows x64 패키지 검사](https://github.com/stack1245/ClassicChat/actions/runs/50831555730)에서 설치, 시작 옵션, 창 복원, 트레이 메뉴를 확인했습니다. Log Out 실행 후 미니 창이 보이지 않고 메인 창이 표시됐으며 Quit도 통과했습니다. Clippy와 Rust 단위 시험 12건이 통과했습니다.

메인 창에서 https://chatgpt.com/auth/logout 을 열고 미니 창 및 인증 팝업에 닫기를 요청합니다. 별도 비로그인 WebView에서 해당 경로가 홈으로 돌아오는 것을 확인했습니다. 로그인 상태에서 세션 종료, 재시작 후 로그인 해제 유지, 인증 팝업 종료와 원본 확인 화면 일치는 아직 검증하지 않았습니다. 기존 프로필을 삭제하지 않습니다. 아래 설치본과 해시는 이 기능 추가 전의 결과입니다.

## 이전 후보 8e7da7a

[Windows x64](https://github.com/stack1245/ClassicChat/actions/runs/50829187448) 창 복원·트레이 검사와 [ARM64](https://github.com/stack1245/ClassicChat/actions/runs/50829184085) 빌드·설치 검사가 통과했습니다. 로컬 x64 설치·제거와 v0.1.0 업그레이드에서 프로필 보존을 확인했습니다.

[Universal DMG](https://github.com/stack1245/ClassicChat/actions/runs/50829179650)를 [macOS 15 Intel 및 Apple Silicon](https://github.com/stack1245/ClassicChat/actions/runs/50830519832)에서 같은 해시로 확인했습니다. 배포 대상 14.0, 단일 실행, 숨김 시작과 재호출이 통과했습니다.

로컬 WebView 초안 입력이 처음 한 번 실패하고 재시험에서 통과했습니다. 원인은 미확정입니다. 시험 코드에서 페이지 로드 후 같은 빈 입력창의 포커스를 500ms 간격으로 확인한 뒤 한 번만 입력하도록 변경했습니다. 별도 프로필 3개에서 초안과 포커스 유지, 인증 창 분리, 재시작 후 로컬 저장소 확인이 연속 통과했습니다. 실제 계정 로그인 유지 및 최소 OS 검증은 남아 있습니다.

tests/checksums.ps1로 검증한 SHA256SUMS.txt

```text
e6bda63c1be774822d329ab736562daf697dfd417867c395a0496c46885b1d76  ClassicChat-1.0.0-x64.exe
9e4a736f3447c179764d3fbf692ec5da1681a8859ab102db7b8356a2c94f6f91  ClassicChat-1.0.0-arm64.exe
51fe11074f367ac9dce3f15c3c3c332c11a3e97dea226c36de8fa05c1a325d63  ClassicChat_1.0.0_universal.dmg
```

### 창 복원 수정 후 소스 검증

창이 작업 영역에 1픽셀만 걸쳐 있거나 제목 표시줄이 작업 표시줄 뒤에 가려지면 중앙으로 복원합니다. 가로 96, 상단에서 아래로 32 논리 픽셀을 기준으로 삼고 위쪽 프레임 10 논리 픽셀까지 허용합니다. 이 수치는 접근성을 위한 자체 기준이며 원본 실측값은 아닙니다.

Windows에서 fmt, Clippy, check, Rust 12건 및 JavaScript 9건이 통과했습니다. tests/native.ps1에서 최초 실행, 재시작, 화면 밖 좌표, 오른쪽 1픽셀만 보이는 좌표, 이전 설정 호환을 각각 실행해 5회 통과했습니다. 150% 배율과 음수 좌표는 단위 시험으로 확인했습니다.

## 이전 후보 f929611 / 68fbbf0

macOS 메인·미니 창에서 연결 실패 시 재시도 화면을 표시합니다. 재시도하면 ChatGPT 홈으로 이동하며 작성 중인 내용의 복구는 보장하지 않습니다. 두 커밋의 차이는 tests/offline.m뿐입니다.

[macOS 15 양쪽 아키텍처의 WKWebView 검사](https://github.com/stack1245/ClassicChat/actions/runs/50826566539)에서 로컬 연결을 끊어 -1005 오류를 재현했습니다. 실제 복구 처리기와 번들 HTML·CSS를 시험용 웹뷰에서 실행하고 재시도 시 기존 탐색 정책에 홈 주소가 전달되는 것까지 확인했습니다. 설치본에서 DNS 장애를 재현한 시험은 아닙니다.

[Universal DMG 빌드](https://github.com/stack1245/ClassicChat/actions/runs/50825920381)와 [동일 DMG의 Intel 및 Apple Silicon 실행 검사](https://github.com/stack1245/ClassicChat/actions/runs/50827087532)가 통과했습니다. 두 바이너리의 배포 대상 14.0과 macOS 15에서 단일 실행·숨김 시작·재호출을 확인했습니다.

Windows에서 fmt, Clippy, check, Rust 11건, JavaScript 9건, x64 설치·제거, v0.1.0 업그레이드 및 WebView 재시작을 검증했습니다. [x64 창·트레이 검사](https://github.com/stack1245/ClassicChat/actions/runs/50826795719)와 [ARM64 빌드](https://github.com/stack1245/ClassicChat/actions/runs/50826795783)도 통과했습니다. 최소 OS 실기, 원본과 다중 화면 대조, 실제 계정 로그인·대화, 캡처 자동 첨부, 트레이 로그아웃 및 macOS 앱 연동은 남아 있습니다.

tests/checksums.ps1로 세 파일의 복사본을 대조했습니다.

```text
f72dd6ba7b9f2d0565b1a5c7ff161216a038687c05bec96ef14a3514542c9e95  ClassicChat-1.0.0-x64.exe
0914c1c1e555deac43a66d0cacc2fc304e8a1be5e35798f0d3ee1f8a2181f231  ClassicChat-1.0.0-arm64.exe
a7647575a72a279200868c2cee166fcdb743753cf17e73268e20bcb58e16ca35  ClassicChat_1.0.0_universal.dmg
```

## 이전 후보 531f649

Windows 메인·미니 창에 연결 오류 안내와 Try again을 추가했습니다. WebView2가 같은 이동 번호에 대해 오류 페이지를 표시하고 실패를 보고한 경우에만 처리합니다. 인증서 오류 및 취소 상태는 복구 대상에서 제외합니다. 테스트용 로컬 포트의 연결 거부를 재현하고, 번들 화면에서 재시도한 뒤 chatgpt.com으로 이동하는 것을 확인했습니다. 실제 설치본의 DNS 장애 시작 시험과 macOS의 동일한 복구 화면은 아직 확인하지 않았습니다. 재시도는 홈으로 이동합니다.

Windows x64에서 fmt, Clippy, check, Rust 11건, JavaScript 9건과 native.ps1 4회를 통과했습니다. 로컬 설치·제거, v0.1.0 업그레이드, WebView 재시작 검사와 [Windows x64의 시작 작업·창 복원·트레이 검사](https://github.com/stack1245/ClassicChat/actions/runs/50823822343)도 통과했습니다. 트레이 좌클릭은 콜백 이벤트로 확인했고 캡처는 명칭만 확인했습니다.

[Windows ARM64](https://github.com/stack1245/ClassicChat/actions/runs/50823822497) 설치와 제거, [Universal DMG](https://github.com/stack1245/ClassicChat/actions/runs/50823822248) 빌드 및 [macOS 15 Intel과 Apple Silicon](https://github.com/stack1245/ClassicChat/actions/runs/50825043612) 실행을 검증했습니다. 두 Mac에서 동일 DMG와 배포 대상 14.0, 단일 실행, 숨김 시작과 재호출을 확인했습니다. 최소 OS 실기, 실제 계정 로그인·대화, 자동 캡처 첨부와 원본 동작 비교가 남아 있습니다.

tests/checksums.ps1로 dist/v1.0.0/SHA256SUMS.txt를 생성하고 복사본을 다시 읽어 대조했습니다.

```text
1dc3b89dd87be73fe8abe936777ee81b593543bc889bb68d9a8f04ccff8e5ab7  ClassicChat-1.0.0-x64.exe
d0f3bb1cc7204f9fb9083414560579d22cc532973f8b98a131c67c740df16159  ClassicChat-1.0.0-arm64.exe
09df91ebf52b8789b58f2ea8a2ab2da9fe8a2ae8fc4339a699c3bc201d71f7e5  ClassicChat_1.0.0_universal.dmg
```

## 이전 후보 c7fe4fb

원본 Windows 앱에서 트레이 좌클릭과 전역 단축키가 보조창 표시 상태를 전환하는 것을 확인했습니다. 트레이는 미니 창에 연결하고, 포커스가 없는 미니 창도 한 번에 숨기도록 수정했습니다. 앱 정보 복사에는 앱 이름·버전, OS 이름·버전, 아키텍처만 포함합니다. 원본의 기기 식별자와 로캘은 제외했습니다.

Windows x64에서 fmt, Clippy, check, Rust 10건, JavaScript 9건, native.ps1 4회, 설치·제거, v0.1.0 업그레이드와 프로필 유지, 격리 WebView 재시작 검사를 통과했습니다. [x64 환경의 빌드와 실행](https://github.com/stack1245/ClassicChat/actions/runs/50819279162)에서 설치와 창 전환은 통과했으나 최초 트레이 검사에 실패했습니다. 앱 코드가 같은 이 실행의 바이너리로 [트레이 재검사](https://github.com/stack1245/ClassicChat/actions/runs/50820854559)를 통과했습니다. 테스트는 실제 알림 영역 아이콘의 위치를 확인하고 앱의 트레이 콜백으로 버튼 해제 이벤트를 전달했습니다. 물리적 마우스 클릭은 미실행입니다. 네이티브 메뉴 9개 명칭을 확인하고 화면 캡처 외 8개를 실행했습니다. 메인 창 복원, 동일한 보조창 숨김과 복귀, 앱 정보 복사 결과, 항상 위와 Classic Mode 저장, 설정 창 및 정상 종료를 확인했습니다. Reload는 명령 실행만 확인했습니다. [빌드 출처 검사 추가 후 반복 실행](https://github.com/stack1245/ClassicChat/actions/runs/50821201879)도 통과했습니다.

[Windows ARM64 설치·제거](https://github.com/stack1245/ClassicChat/actions/runs/50817931306), [Universal DMG 빌드](https://github.com/stack1245/ClassicChat/actions/runs/50817931095), [macOS 15 Intel과 Apple Silicon에서 동일 DMG 실행](https://github.com/stack1245/ClassicChat/actions/runs/50819078037)을 통과했습니다. 최소 OS 실기, 실제 계정 로그인과 대화, 캡처 첨부, 원본과의 차이 확인은 남아 있습니다. tests/checksums.ps1로 세 패키지 복사본과 SHA256SUMS.txt를 대조했습니다.

```text
5f68d582f048a5757409f875185ec3260ae7c40aab0754b51c5f1b56503bbdfe  ClassicChat-1.0.0-x64.exe
16700bcf5d0c2cc864b894cbdfb375d256514d64ecd4679b2ff709fb326c95a5  ClassicChat-1.0.0-arm64.exe
1b24642b6eb0de1abb7d587efc23a4a3fc5cd7d3d78c86a293f9fade49276383  ClassicChat_1.0.0_universal.dmg
```

## 이전 후보 b2f39d4

Windows 자동 실행은 설치 시 선택 사항입니다. [Windows x64 별도 환경](https://github.com/stack1245/ClassicChat/actions/runs/50815394597)에서 선택 시 시작 바로가기의 대상과 --startup 인수를 대조하고 제거 후 바로가기 정리를 확인했습니다. 로그인 명령을 반복해도 창을 표시하지 않았고 일반 실행이 기존 프로세스의 메인 창을 복원했습니다. Windows 계정 로그아웃과 재로그인은 시험하지 않았습니다.

로컬 x64에서 기본 해제 상태로 설치와 업그레이드, 기존 프로필 보존, 원격 웹뷰의 Windows 설정 호출 거부, 재시작 시 시험용 저장값 유지를 확인했습니다. fmt, Clippy, check, Rust 9건, JavaScript 9건, native.ps1 4회가 통과했습니다.

[ARM64 빌드와 설치·제거](https://github.com/stack1245/ClassicChat/actions/runs/50815394903), [Universal DMG 빌드](https://github.com/stack1245/ClassicChat/actions/runs/50815394495), [macOS 15의 두 아키텍처에서 설치와 실행](https://github.com/stack1245/ClassicChat/actions/runs/50816613606)이 통과했습니다. 양쪽의 DMG 해시, 배포 대상 14.0, 단일 인스턴스와 숨김 시작 및 재호출을 확인했습니다. 실제 ChatGPT 로그인, 최소 OS 실기, 트레이와 원본 동작 대조는 미완료입니다.

tests/checksums.ps1로 dist/v1.0.0/SHA256SUMS.txt를 생성하고 세 파일을 다시 검증했습니다.

```text
5ce394785412675fbd90bf8c9f828875f5b2deee68b97e7e20b4c8ae3fe05818  ClassicChat-1.0.0-x64.exe
e7a9b8b5aa596e6ee8b2e18d085452a9c76791c5dade7d7608e778115e8bdcc6  ClassicChat-1.0.0-arm64.exe
5d60c65ab64e28818e019315594d480c5b9db1be9393a6d9ff6af4984ce5bfcb  ClassicChat_1.0.0_universal.dmg
```

## 이전 후보 708ab67

Windows x64 로컬 릴리스와 ISCC 빌드, 설치·제거, v0.1.0 업그레이드, 시작 메뉴 식별자와 프로필 보존, 격리 WebView2 검사를 통과했습니다. [Windows ARM64 빌드와 설치·제거](https://github.com/stack1245/ClassicChat/actions/runs/50812616653), [Universal DMG 빌드](https://github.com/stack1245/ClassicChat/actions/runs/50812616520), [macOS 15에서 Intel과 Apple Silicon 설치 및 실행](https://github.com/stack1245/ClassicChat/actions/runs/50813597395)이 통과했습니다. 두 Mac에서 동일한 DMG 해시, 배포 대상 14.0, 단일 인스턴스, 숨김 시작과 재호출을 확인했습니다.

tests/checksums.ps1로 dist/v1.0.0/SHA256SUMS.txt를 생성하고 복사본 세 개를 다시 검증했습니다. 실제 계정, 운영체제 최소 버전, 트레이 및 원본과의 차이 검증은 계속 필요합니다.

```text
7cec47e4cd0f20a32a56e25f38772ae1a4d12a717f4d6176537860369394a187  ClassicChat-1.0.0-x64.exe
b74be930866c21006412ff81b4cc41710b896bf4ebce7c241343462c9a3a78da  ClassicChat-1.0.0-arm64.exe
c5b6f9179974a76ac7a1c855f50293c91aedc738bac68531b28f647a7ed1c8be  ClassicChat_1.0.0_universal.dmg
```

## 화면 캡처 명령 추가

Windows에서 ms-screenclip 등록을 확인했습니다. 네이티브 미니 창 메뉴에 캡처 명령이 있고 너비 360으로 줄여도 대화 영역 높이가 유지됩니다. 440×572 복원, 재실행과 화면 밖 복구 등 native.ps1 4회, Rust 9건, JavaScript 8건과 정적 검사가 통과했습니다. 실제 영역 선택과 취소, 붙여넣기, 전송은 미확인입니다. 자동 첨부는 구현하지 않았습니다.

## 이전 후보 2cea0f7

Windows x64에서 fmt, Clippy, check, Rust 9건, JavaScript 8건과 native.ps1 네 번을 통과했습니다. Windows Shell 링크 3개의 제목과 인수를 다시 읽어 대조했습니다. 로컬 설치·제거, v0.1.0에서 업그레이드한 시작 메뉴 바로가기의 AppUserModelID, 프로필 유지, WebView2 재시작 저장값 검사도 통과했습니다.

[Windows x64 별도 환경](https://github.com/stack1245/ClassicChat/actions/runs/50810288615)에서 실행 시 포커스, 재실행 복원, 보조창 핸들 재사용, 새로고침 명령 전달 후 메인 창 유지, 종료, 보조창 단독 시작을 확인했습니다. 이 검사는 명령줄을 사용했습니다. 실제 점프 목록의 표시와 클릭, 새로고침 후 페이지 내용 변경은 확인하지 않았습니다.

[Windows ARM64](https://github.com/stack1245/ClassicChat/actions/runs/50810327754) 빌드와 설치·제거, [macOS Universal](https://github.com/stack1245/ClassicChat/actions/runs/50810327080) 빌드와 이미지 검사, [macOS 15의 두 아키텍처](https://github.com/stack1245/ClassicChat/actions/runs/50811353513)에서 동일 DMG 해시, 배포 대상 14.0, 단일 인스턴스, 숨김 시작과 재호출 검사를 통과했습니다. 최소 지원 OS 실기, 실제 로그인, 트레이, 원본 앱과의 동작 대조는 아직 완료하지 않았습니다.

tests/checksums.ps1로 dist/v1.0.0의 세 패키지를 다시 읽어 SHA256SUMS.txt와 대조했습니다.

```text
75afb538241729106d7314edfba1eda74a6dcdbe76b42b97f4cbd230573b45c7  ClassicChat-1.0.0-x64.exe
fe1ae784379d5597963b8f8fd3e4d79a33657c5f4d7dcf81d3944941cc83ad8b  ClassicChat-1.0.0-arm64.exe
04a05525e1c2144b1592b13db3346e781c6b96cccc3b6896ba7e18a0eb6cf340  ClassicChat_1.0.0_universal.dmg
```

## Windows 원본 대조

로컬 OpenAI.ChatGPT-Desktop 1.2026.190.0 x64의 표시 이름은 ChatGPT Classic입니다. 패키지 매니페스트와 배포 리소스의 창 구성 상수를 읽어 확인했습니다. 메인창 외곽 기본 크기는 912×596, 최소 360×340입니다. 보조창은 기능 설정에 따라 440×540 또는 440×572이며 최소 360×280입니다. 두 구성 모두 하단 중앙 여백 12, 항상 위, 최대화 비활성입니다. ClassicChat은 제목 표시줄이 있는 572 구성을 선택했습니다. 원본 실행 환경의 기능 설정값과 실제 화면 일치 여부는 확인하지 못했습니다.

원본에서 확인한 작업 표시줄 점프 목록, 시작 작업, Copilot 키 등록, 캡처 및 앱 연동, 트레이의 로그아웃과 앱 정보 복사, 로딩 실패 화면은 별도 동작 비교가 필요합니다. 기존 사용자 설정과 저장한 창 크기는 유지합니다.

창 조정 후 Windows x64에서 fmt, Clippy, check, Rust 8건, JavaScript 8건, native.ps1의 4회 실행을 통과했습니다. 두 창의 초기 외곽 크기, 미니창 최대화 제한과 항상 위, 재시작 복원, 화면 밖 위치 회복과 구버전 설정 호환을 검사했습니다. 새 트레이 메뉴의 실제 클릭과 최신 설치본은 아직 검사하지 않았습니다.

## 위치와 크기 추가 검증

원본 Windows 배포 리소스에서 보조창 호출 시 포인터가 있는 모니터를 선택하고 다른 모니터에서 재호출하면 하단 중앙으로 옮기는 동작을 확인했습니다. 최대 폭은 작업 영역 폭의 절반에서 12를 빼고 최대 높이는 작업 영역 높이에서 24를 뺀 뒤 반올림합니다. 최소 크기를 우선합니다.

Windows x64 native.ps1 4회 통과. 작업 영역 1920×1032에서 메인 외곽 912×596, 최초 좌표 (504, 218), 최소화 복원 좌표 일치를 확인했습니다. 미니 외곽 440×572, 최초 좌표 (740, 448), 하단 여백 12입니다. 같은 화면에서 위치 변경 후 숨김과 재호출, 재생성, 재시작, 화면 밖 좌표 복구를 확인했습니다. 다른 작업 영역의 크기 제한과 홀수 폭 계산은 단위 검사로 확인했습니다. 배율이 다른 물리 모니터 간 이동과 원본 앱의 실제 시작 좌표 대조는 미확인입니다.

## d174c22 패키지

위 위치 추가 조정 전 빌드입니다. Windows x64 설치와 제거, v0.1.0 업그레이드 및 WebView2 검사, [ARM64 빌드와 설치 검사](https://github.com/stack1245/ClassicChat/actions/runs/50807755950), [Universal 빌드](https://github.com/stack1245/ClassicChat/actions/runs/50807756147), [macOS 15 Intel 및 Apple Silicon에서 단일 실행, 숨김 시작과 재호출](https://github.com/stack1245/ClassicChat/actions/runs/50809037260)을 통과했습니다. 양쪽 Mac에서 DMG 해시를 대조했습니다. 아래는 tests/checksums.ps1로 재검증한 SHA256SUMS.txt입니다.

```text
9f21a5a3289268f374e022e3eaaa202edce4642f3876470059736f5760810ada  ClassicChat-1.0.0-x64.exe
8b1424d8737d4344f3a0a12f128e1236691cc4bb23970d111e24f218d882e1f7  ClassicChat-1.0.0-arm64.exe
fc7be4c4ce933c9344a0d59e939634ab6dbfd7ade0b3b768e8357e8ee1169040  ClassicChat_1.0.0_universal.dmg
```

## 2e5bc56 빌드 증거

아래 설치본은 위 창 구성 조정 전 빌드입니다. Windows x64에서 설치·제거, v0.1.0 업그레이드와 프로필 보존, WebView2 임시 저장값 재시작 검사를 통과했습니다. [Windows ARM64 빌드](https://github.com/stack1245/ClassicChat/actions/runs/50805468200)와 설치·제거도 통과했습니다. [ARM64 추가 검사](https://github.com/stack1245/ClassicChat/actions/runs/50806380216)는 설치본 해시, 앱 실행, 기본 대상과 창 숨김을 확인했으나 작업 표시줄 요소가 0개였고 아이콘 위치를 얻지 못해 실패했습니다.

[Universal DMG 빌드](https://github.com/stack1245/ClassicChat/actions/runs/50805468362)와 [macOS 15 Intel 및 Apple Silicon 실행](https://github.com/stack1245/ClassicChat/actions/runs/50806568891)이 통과했습니다. 두 실행기의 DMG 해시가 같고 두 슬라이스의 배포 대상은 14.0입니다. 단일 인스턴스와 숨김 시작, 재호출을 확인했습니다. tests/checksums.ps1로 세 파일을 복사하고 SHA256SUMS.txt를 생성한 뒤 다시 대조했습니다.

```text
94d4376a620d874a94fdde9198bca26fa65f43962e5ea8069c20ce9c2473ce79  ClassicChat-1.0.0-x64.exe
b0b8ab4faad5374f5ea855534c02568d30064d913ecd07385637d9dea8d3d9df  ClassicChat-1.0.0-arm64.exe
d09a5e9b3ae2ff1d1dc53aeff8d979779880c5af27aa3315d7b0bbd71d393244  ClassicChat_1.0.0_universal.dmg
```

## 이전 빌드 이력

| 검증 범위 | 결과와 증거 |
| --- | --- |
| 코드 기준 | 1af873e. 7312a47과 579eac3은 워크플로, 출시 기준, 테스트 변경입니다. |
| 정적 검사 | npm install, cargo fmt --check, cargo clippy --all-targets -- -D warnings, cargo check 통과. Clippy의 불필요한 참조를 수정하고 재검사했습니다. |
| 자동 테스트 | cargo test 7건, node --test tests/*.cjs 8건 통과. 단축키 롤백·충돌, 설정 복구, 미니 위치 계산, 도메인, 권한, CSS 모의 테스트 및 설정 화면 이벤트를 포함합니다. |
| Windows x64 | Tauri 빌드 및 ISCC 통과. tests/installer.ps1의 버전 문자열 공백과 레지스트리 키 길이 문제를 수정해 격리 설치, 등록, 원본 EXE 해시, 제거, 잔여물 검사를 통과했습니다. |
| Windows ARM64 | 로컬은 MSVC ARM64 링커 누락으로 실패했습니다. [네이티브 ARM64 실행기](https://github.com/stack1245/ClassicChat/actions/runs/50659658700)에서 Rust 테스트, 릴리스 빌드, PE 0xaa64 검사, 설치·등록·해시·제거 검사가 통과했습니다. |
| macOS | [Universal 빌드](https://github.com/stack1245/ClassicChat/actions/runs/50658755490)와 lipo의 x86_64·arm64 검사, hdiutil verify 통과. ZIP 해시 확인 후 추출한 DMG SHA256은 9c5547084a445acbd69101931344b78efb3d7750a836cb963feffa678011f371입니다. |
| Mac 실기 | [macOS 15.8.3 arm64 및 x86_64](https://github.com/stack1245/ClassicChat/actions/runs/50660070486)에서 같은 SHA256의 DMG 마운트, 앱 복사, 최소 버전 14.0 및 버전 정보 확인, 실행, 두 번째 실행 후 기존 PID 단독 유지와 설정 파일의 기본 대상 mini 검사를 통과했습니다. |
| Windows 창과 단축키 | 숨김·단일 인스턴스·동일 창 복원 통과. [일반 실행](https://github.com/stack1245/ClassicChat/actions/runs/50660271090)에서는 최초 실행과 복원 후 전경 HWND가 모두 일치했습니다. 로컬에서 WindowStyle Hidden으로 시작한 백그라운드 재실행은 전경 비교에 실패했습니다. Alt+Space가 이미 점유된 환경에서 Ctrl+Alt+Space 등록을 검사해 실행 전 0, 동작 중 1409(이미 등록됨), 종료 후 0을 확인했습니다. 키 입력은 미실행입니다. |
| Windows 실제 웹뷰 | 격리된 WebView2 프로필에서 ChatGPT 문서와 쿠키 안내, 비필수 쿠키 거부 후 로그인과 입력란(mobile-composer-prompt), 로그인 선택 후 인증 옵션 표시를 확인했습니다. 자격 증명 입력과 전송은 미실행입니다. |
| WebView2 실기 | Windows x64 릴리스 실행 파일로 tests/webview.ps1 통과. 원격 main에서 설정 조회와 변경 명령이 모두 거부됐습니다. about:blank 차단과 auth.openai.com 분리 창 생성, 메인 탐색 유지도 확인했습니다. |
| 비로그인 입력창 | Windows x64 실제 WebView2의 임시 프로필에서 비필수 쿠키를 거부하고 빈 입력창에 한글과 영문이 섞인 시험 초안을 입력했습니다. Classic Mode를 두 차례 켜고 끌 때마다 초안, 포커스, 표시 및 페이지 유지가 확인됐습니다. 전송은 하지 않았습니다. |
| CSS 및 프로필 | 실제 비로그인 페이지에 동일한 Classic Mode 소스를 평가했습니다. 인라인 규칙 3개를 중복 없이 적용하고 완전히 제거하는 과정을 두 차례 확인했습니다. 격리 프로필에서 시험용 localStorage 값이 프로세스 재시작 후 유지됐습니다. 사용자 쿠키와 인증 정보는 읽지 않았습니다. |
| Windows 네이티브 통합 | tests/native.ps1로 네 차례의 프로세스 실행에서 동일한 임시 프로필을 사용해 통과했습니다. 테스트 전용 Tauri 빌드에서 실제 창 생성 함수와 설정 명령을 호출했습니다. 정상 릴리스의 메뉴 클릭이나 실제 키 입력을 대신하지 않습니다. |
| 창과 IPC | 미니 지연 생성 및 420×640 크기, 설정 단일 HWND와 로컬 IPC, 미니·인증 창 설정 조회 거부, 독립 닫기, 미니 재개방 및 재시작 후 두 창 크기·위치 복원을 확인했습니다. |
| 설정과 세션 | 설정 스위치로 두 창의 항상 위 속성과 트레이 체크를 바꾸고 Classic Mode 설정을 두 창에 적용·해제했습니다. 미니 새로고침 후 스타일 복원, 두 창의 시험용 localStorage 공유, 점유된 단축키 변경 실패 후 기존 등록 유지도 통과했습니다. |
| 최소화와 화면 밖 복원 | 최소화 후 호출로 메인이 복원됐습니다. 세 번째 실행에서 저장된 두 창의 좌표를 (-20000, -15000)으로 바꿔 사용 가능한 모니터의 작업 영역에 제목 표시줄이 돌아오는 것을 확인했습니다. 물리 모니터 분리 시험은 미실행입니다. |
| 기존 설정 호환성 | 네 번째 실행에서 v0.1.0 형식의 사용자 지정 설정 8개를 읽고 단축키 비활성, 항상 위, 트레이 체크, 설정 UI와 원본 파일 SHA256 유지를 확인했습니다. |
| Windows x64 실제 업그레이드 | tests/local-upgrade.ps1 통과. 공개한 v0.1.0 설치본의 SHA256 확인 후 임시 디렉터리에 설치했습니다. v1.0.0 후보를 경로 인수 없이 설치해 동일 경로와 등록 정보 갱신, 실행 파일 교체 및 릴리스 바이너리 일치, 시작 메뉴 바로가기와 설정 파일 해시 보존, 제거 후 등록·바로가기·설치 경로 정리를 확인했습니다. |
| macOS 숨김 시작과 재호출 | [Intel과 Apple Silicon 검증](https://github.com/stack1245/ClassicChat/actions/runs/50794720594)에서 후보 DMG 해시를 대조했습니다. 두 Mach-O 슬라이스 모두 배포 대상이 14.0입니다. 각 실행기에서 정상 실행 시 창 표시, startHidden 저장 후 재시작 시 숨김, macOS open 재호출 시 같은 PID로 창 표시를 Core Graphics로 확인했습니다. |
| Windows 실행 파일 | 설치된 x64 바이너리의 PE32+·0x8664·GUI 서브시스템과 OS 및 서브시스템 버전 필드 6.0을 검사했습니다. 설치 프로그램의 최소 버전은 10.0.17763입니다. [Windows 11 ARM64 후보 재검사](https://github.com/stack1245/ClassicChat/actions/runs/50795142662)에서 원래 설치본의 SHA256을 대조하고 PE32+·0xaa64·GUI, OS 및 서브시스템 버전 필드 6.2를 확인했습니다. 설치된 앱의 창 응답, 기본 대상 mini, 제거 및 등록 정리도 통과했습니다. 헤더 값만으로 OS의 API 및 런타임 호환성을 보장하지 않습니다. |
| 최소 OS 제약 | 현재 Windows 11 빌드 26300, macOS 15.8.3에서 시험했습니다. 저장소 자체 실행기는 0개입니다. [GitHub의 macOS 14 실행기 종료 공지](https://github.com/actions/runner-images/issues/13518)에 따라 macOS 14 실기는 별도 환경이 필요합니다. Windows 10 빌드 17763도 실기 확인이 필요합니다. |
| 외부 링크 전달 | [Windows 별도 시험](https://github.com/stack1245/ClassicChat/actions/runs/50800111136)에서 메인 웹뷰의 외부 HTTP 이동 요청이 Rust 내비게이션 처리기를 거쳐 임시 루프백 서버에 도착했습니다. 메인 문서의 출처·탐색 시작 시각 및 앱 웹뷰 1개 유지도 확인했습니다. ARM64 실행기에서 같은 검사를 시도했을 때 디버깅 포트를 열지 못해 x64 네이티브 시험으로 분리했습니다. |
| SHA256 | 아래 세 파일을 tests/checksums.ps1로 dist/v1.0.0에 모아 SHA256SUMS.txt를 생성하고 각 복사본을 재검증했습니다. |
| 인라인 스타일 차단 | tests/strict.html의 style-src 'none' 조건에서 Windows WebView2와 [macOS 15 Intel·Apple Silicon WKWebView](https://github.com/stack1245/ClassicChat/actions/runs/50800954888)가 모두 통과했습니다. 동일한 Classic Mode 코드로 생성한 대체 스타일시트 1개와 규칙 3개, 중복 적용 방지, 안내 버튼 숨김·복구, 본문·입력 내용 보존과 잔여 스타일 제거를 확인했습니다. 이 시험은 오프라인 문서에서 실행했으며 실제 로그인 후 선택자 일치 여부는 별도입니다. |
| Windows 설정 화면 | tests/native.ps1과 tests/settings-live.js에서 실제 settings.html을 불러와 밝은 테마와 어두운 테마 각각 380×480, 520×480에서 배경색과 가로 넘침 없음을 확인했습니다. 설정 웹뷰에만 Tab, Enter, Escape, Ctrl+Shift+F9를 전달해 녹화·취소·적용 후 설정 IPC 조회값까지 두 너비에서 확인했습니다. OS 전역 단축키는 기록 중 비활성화하고 이후 복원했습니다. |
| 출시 전 실기 | 로그인 후 세션과 IdP 인증 완료, 로그인 후 DOM, 실제 사이트에서 WKWebView 로그인과 대화 동작, 단축키 입력·트레이 전체 메뉴, 다중 모니터, 최소 OS와 Mac 상호작용 등은 미검증입니다. 코드 서명과 공증은 적용하지 않았습니다. |

~~~text
29bd3119dbdeaa2306bd2116012e61bcdbe7136dca8c4f8cd875480dc31c79c9  ClassicChat-1.0.0-x64.exe
93a004b41706cee285a49bb4c07783fe94bbe82ecb5b6df7bd0c15111f65d76b  ClassicChat-1.0.0-arm64.exe
9c5547084a445acbd69101931344b78efb3d7750a836cb963feffa678011f371  ClassicChat_1.0.0_universal.dmg
~~~

아래는 이전 버전의 검증 기록입니다. v1.0.0에서는 기본 호출 대상이 mini이고 창 상태 저장 대상도 main과 mini로 확대됐습니다.

# ClassicChat v0.1.0 검증 기록

빌드 기준 커밋은 adf1b44입니다. 통과는 표시한 범위에 한정됩니다.

## 정적 검증

| 명령 | 결과 |
| --- | --- |
| `npm install` | 통과, 취약점 보고 0건 |
| `cargo fmt --manifest-path src-tauri/Cargo.toml --all -- --check` | 통과, exit 0 |
| `cargo clippy --manifest-path src-tauri/Cargo.toml --all-targets -- -D warnings` | 통과, exit 0 |
| `cargo check --manifest-path src-tauri/Cargo.toml` | 통과, exit 0 |
| `cargo test --manifest-path src-tauri/Cargo.toml` | 통과, exit 0, 호스트·설정·단축키 충돌 3건 |
| `node --check ui/settings.js`, `node --check ui/classic.js` | 통과, exit 0 |

M1부터 M5까지 통합한 상태로 검증했습니다. 각 단계의 독립 실행 기록은 없습니다.

## 빌드

- Windows 11 x64에서 `npm run tauri build -- --no-bundle`과 `iscc /Qp installer/classicchat.iss` 모두 통과했습니다. 각 exit 0, ClassicChat-0.1.0-x64.exe.
- macOS에서 `npm run tauri build -- --target universal-apple-darwin`을 실행했습니다. 첫 빌드 후 검증에서 lipo 인자 순서 오류로 exit 1이 발생해 수정했습니다. 최종 빌드, arm64·x86_64 확인, hdiutil verify 모두 통과했습니다. 각 exit 0, ClassicChat_0.1.0_universal.dmg. [최종 검증 로그](https://github.com/stack1245/ClassicChat/actions/runs/50596701216)
- 서명과 공증은 적용하지 않았습니다. 설치·제거 실기는 미실행입니다.

## 마일스톤과 수용 기준

| 범위 | 통과 | 실패 또는 미실행 |
| --- | --- | --- |
| M1 | 비공개 저장소 생성·푸시, Windows 재실행 시 두 번째 프로세스 종료 및 동일 창 복원 | 백그라운드에서 재실행한 뒤 전경 포커스 비교 실패. 일반 사용자 실행은 미실행 |
| M2 · F1 | HTTPS 허용 목록 및 차단 URL 단위 테스트, 생성된 권한 파일에 settings 전용 local-ui와 core:default만 존재, 설정 명령의 창 검사 | 실계정 로그인·세션·원격 IPC·외부 브라우저 실기 미실행 |
| M3 · F3, F4 | Windows 닫기 후 숨김, 재실행 복원, closeToTray 해제 후 종료, 저장한 항상 위 속성 확인 | 트레이 6개 항목과 미니 창 실기 미실행 |
| M4 · F2 | 정상 등록부터 3개 후보 모두 충돌까지 모의 테스트, 잘못된 키와 대상 거부 | OS 충돌·실제 키 입력·변경 롤백 실기 미실행 |
| M5 · F5, F6 | 설정 UI 및 CSS 모의 테스트, Windows 손상 원본 백업·기본값 8개 복원, main 단독 상태 파일 확인 | 실제 DOM·CSP·다중 모니터·macOS 상호작용 미실행 |

## 미니창 메뉴 추가 후 Windows x64 소스 검증

Rust 8건, JavaScript 8건과 native.ps1 4회 실행을 통과했습니다. 미니창의 420×640 내부 크기, 메뉴 구성, 새 대화 홈 이동, 저장된 대화가 없을 때 메인창 주소 보존과 최소화 복원, 미니창 재사용을 확인했습니다. 저장된 대화 경로는 단위 검사만 통과했습니다. 실제 로그인 후 대화 전환, 파일 드롭 첨부와 새 설치본 검증은 별도로 필요합니다. 위 패키지 결과는 이전 빌드에 해당합니다.

## 실기 확인 절차

1. 일반 실행 후 창을 닫고 앱을 재실행합니다. 같은 창이 전경으로 복귀하고 입력 포커스를 받아야 합니다.
2. 각 IdP로 로그인한 뒤 미니 창과 재시작 후 세션을 확인합니다. 외부 링크는 기본 브라우저로 열리고 원격 창에서 설정 명령은 거부돼야 합니다.
3. 다른 앱에서 단축키를 누르고 길게 누릅니다. 대상 창이 한 번만 전환돼야 합니다. 후보 키를 차례로 점유하면 폴백 또는 오류가 표시되고 변경 실패 시 기존 키가 유지돼야 합니다.
4. 트레이 좌클릭과 메뉴 순서 및 각 동작을 확인합니다. Windows는 앱 정보 복사, 새로고침, 메인 창 열기, 미니 창 열기, 로그아웃, 종료 순으로 6개입니다. 작업 표시줄 점프 목록에서도 미니 창 열기, 새로고침, 종료를 실행합니다. macOS는 미니 창 열기 다음에 화면 캡처, 메인 창 항상 위, Classic Mode, 설정이 추가돼 총 10개입니다. 설정 창은 하나만 열리고 메인 창 항상 위를 해제해도 미니 창은 항상 위에 남아야 합니다. 로그아웃은 별도 시험 계정에서 두 창 모두 확인합니다.
5. Classic Mode를 켜고 대화 이동·새로고침 후 전송, 스크롤, 복사, 입력을 시험합니다. 끄면 추가한 스타일이 모두 제거돼야 합니다.
6. 창 이동·최대화·재시작 후 위치와 크기를 확인하고 보조 모니터를 분리해 화면 밖 창이 중앙에 복원되는지 확인합니다. WebView2 미설치 환경에서 설치 안내를 확인합니다.

## TODO(verify)

- `src-tauri/src/main.rs:24` — OAuth 리디렉션, 팝업 도메인 및 임베디드 로그인 허용 여부
- `ui/classic.css:1` — 실제 로그인 화면의 데스크톱·미니 선택자
- `ui/classic.js:33` — 두 웹뷰의 CSP 환경에서 constructed stylesheet 적용 여부

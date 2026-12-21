# ClassicChat 1.0.0 출시 기준

[Windows Classic 공식 안내](https://help.openai.com/en/articles/9982051-using-the-chatgpt-windows-app)와 [macOS 지원 안내](https://help.openai.com/en/articles/9275200-downloading-the-chatgpt-macos-app)를 기준으로 한다. 로컬 Windows Classic 1.2026.190.0의 패키지 최소 빌드는 18362다. 더 넓은 공개 기준인 17763에서도 확인한다.

각 단계의 모든 항목에 실행 환경과 결과가 남아야 출시할 수 있다. 미실행은 통과로 집계하지 않는다.

| 단계 | 완료 기준 |
| --- | --- |
| M1 창과 호출 | 처음에는 미니 창이 작업 영역 하단 중앙에 나타난다. 이동과 재시작 후 위치를 유지하고 모니터 분리 후에도 접근 가능하다. 기존 설정은 보존한다. 중복 실행과 최소화 복원 시 동일한 창과 웹뷰가 입력 포커스를 받는다. |
| M2 대화와 로그인 | 실제 로그인과 인증 팝업, 메인·미니 간 세션 공유, 재시작 후 유지, 새 대화·전송·복사·스크롤·첨부를 확인한다. 외부 링크는 기본 브라우저에서 열리고 원격 IPC는 거부된다. |
| M3 단축키와 상주 | Alt 또는 Option과 Space를 함께 누르면 한 번만 전환된다. OS 등록 충돌과 변경 실패 복구, 트레이의 모든 항목, 닫기와 종료, 항상 위, 시작 숨김, macOS Dock 재호출을 확인한다. |
| M4 화면과 설정 | 두 테마에서 키보드로 설정을 바꾸고 재시작 후 유지한다. 손상 원본을 보존한다. Classic Mode를 켰다가 꺼도 입력 및 대화 내용이 보존되고 실제 CSP 아래에서 스타일이 완전히 제거된다. |
| M5 배포 | Windows 10 17763 이상 x64·ARM64와 macOS 14 이상 Intel·Apple Silicon에서 설치, 실행, 제거를 확인한다. WebView2 미설치 안내, 업데이트 시 설정 보존, 서명·공증 상태를 기록한다. 정적 검사, 테스트, 패키지 아키텍처와 체크섬을 확인하고 검증 기록을 갱신한 후 태그와 릴리스를 게시한다. |

## 원본 동작 대조 기준

Windows 기준 앱은 OpenAI.ChatGPT-Desktop 1.2026.190.0입니다. 신규 프로필과 기존 프로필을 구분해 실제 창 크기·위치·전환, 제목 표시줄과 메뉴, 바로가기와 점프 목록, 로그인과 대화 이전, 화면 캡처 첨부, 시작 작업, Copilot 키, 오류 화면과 재시도를 비교합니다. 런타임 설정으로 갈리는 동작은 기준 환경의 활성 구성을 확인합니다. macOS는 별도의 원본 앱으로 창과 메뉴, 단축키, 캡처, 앱 연동을 비교합니다. 각 항목은 기준 앱과 후보의 동일한 입력에 대해 결과를 기록하고 차이가 남으면 완료 처리하지 않습니다.

## 재현 명령

Windows에서 npm install 후 다음 검사를 실행한다. macOS는 저장소의 Universal macOS 워크플로에서 두 아키텍처와 DMG를 검증한다.

```powershell
cargo fmt --manifest-path src-tauri/Cargo.toml --all -- --check
cargo clippy --manifest-path src-tauri/Cargo.toml --all-targets -- -D warnings
cargo check --manifest-path src-tauri/Cargo.toml
cargo test --manifest-path src-tauri/Cargo.toml
node --test tests/*.cjs
npm run tauri build -- --no-bundle
iscc installer/classicchat.iss
./tests/installer.ps1
rustup target add aarch64-pc-windows-msvc
npm run tauri build -- --no-bundle --target aarch64-pc-windows-msvc
iscc /DArm64 installer/classicchat.iss
```

Windows x64에서 실행 중인 ClassicChat이 없을 때 PowerShell 7과 Node.js 24로 `./tests/webview.ps1`을 실행한다. 실행 파일은 먼저 릴리스 모드로 빌드한다. 검사는 임시 WebView2 프로필에서만 루프백 디버깅 포트를 열고, 테스트가 시작한 프로세스를 종료한 다음 임시 프로필을 휴지통으로 옮긴다. 실행 중 로그인하지 않는다.

Windows 네이티브 통합 검사는 Node.js 24가 설치된 PowerShell 7에서 `./tests/native.ps1`로 실행한다. 테스트 전용 Rust 모듈이 별도 식별자로 창과 트레이를 생성한다. 첫 실행에서는 로컬 설정 창의 WebView2 컨트롤러로 테마와 키보드 조작을 검사한다. 첫 프로세스에서 저장한 위치를 두 번째 프로세스가 확인한다. 세 번째는 화면 밖 위치, 네 번째는 오른쪽 가장자리에 1픽셀만 걸친 위치, 다섯 번째는 이전 버전의 설정 호환성을 검사한다. 여섯 번째는 인증 팝업을 원래 사이트로 이동한 뒤 메인·미니·팝업이 첫 실행의 localStorage와 IndexedDB 시험 값을 읽는지, 로그아웃 명령으로 보조 창이 닫히는지 검사한다. 종료 후 해당 프로필만 휴지통으로 옮긴다. 네트워크, WebView2와 사용 가능한 단축키 후보가 필요하다. 테스트 중 개인 계정에 로그인하지 않는다.

Windows x64 실제 업그레이드는 설치 이력과 기존 바로가기가 없는 환경에서 `./tests/local-upgrade.ps1 -CandidateSHA256 <확인한 SHA256>`으로 검사한다. dist에 v0.1.0과 v1.0.0 x64 설치본을 두고 src-tauri/target/release에 후보 빌드의 실행 파일을 둔다. 테스트는 이전 패키지의 고정 AppId를 사용하므로 기존 설치가 있으면 실행을 중단한다. 임시 경로에 구버전을 설치하고 후보를 덮어 설치한 뒤 패키지의 제거 프로그램으로 정리한다.

GitHub Actions의 Windows upgrade and reinstall 시험에는 성공한 main 빌드 실행 ID와 설치 파일 SHA-256을 입력한다. 기본 x64 시험은 v0.1.0에서 업그레이드한다. arm64_reinstall을 켜면 ARM64 후보를 재설치한다. 두 시험 모두 빈 프로필의 GitHub 호스트에서만 시험용 설정을 생성하고 실제 창의 위치·크기·항상 위 속성을 확인한다.

macOS in-place upgrade 시험에는 main의 Universal macOS 빌드 ID와 후보 DMG SHA-256을 입력한다. 공개된 v0.1.0을 실행하고 사용자 지정 창 상태와 설정을 적용해 다시 실행한 뒤 같은 경로에서 후보를 실행한다. 두 프로세스의 창 좌표와 크기 및 종료 후 설정 파일이 일치해야 한다.

# ClassicChat

Lightweight desktop wrapper for ChatGPT. ClassicChat is an unofficial project and is not affiliated with OpenAI. ChatGPT and OpenAI are trademarks of their respective owners.

## 사용법

1.0.0 후보의 지원 목표는 Windows 10 빌드 17763 이상(x64·ARM64)과 macOS 14 이상(Intel·Apple Silicon)입니다. 현재 검증 범위는 [검증 기록](VERIFICATION.md)과 [출시 기준](MILESTONES.md)을 참고하십시오. Windows에서는 설치 프로그램을 실행합니다. WebView2가 없으면 Microsoft Edge WebView2 Runtime을 설치한 뒤 다시 실행합니다. macOS에서는 Universal DMG에서 앱을 응용 프로그램 폴더로 복사합니다. 두 배포본 모두 서명되지 않았으며 macOS 공증을 받지 않았습니다.

- Windows에서 Alt+Space, macOS에서 Option+Space로 창을 표시하거나 숨깁니다. 1.0.0부터 새 설치의 기본 대상은 미니 창이며 기존에 저장한 대상은 유지됩니다. 시작할 때 단축키가 이미 사용 중이면 다른 키를 자동 등록하지 않습니다. 충돌을 해소한 뒤 설정에서 같은 키를 다시 적용할 수 있습니다. Windows에서는 Ctrl+,로, macOS에서는 트레이의 Settings로 설정을 열어 실제 등록 결과를 확인하고 단축키와 대상 창을 변경할 수 있습니다.
- Windows 메인 창과 미니 창에서 Ctrl+더하기로 확대하고 Ctrl+빼기로 축소합니다. 두 창의 배율은 50~500% 범위에서 10%포인트씩 함께 바뀝니다. Ctrl+0으로 100%로 돌아갑니다.
- 트레이 아이콘을 왼쪽 클릭하면 미니 창이 열리거나 숨겨집니다. Copy app info는 앱 이름과 버전, 운영체제 이름과 버전, 아키텍처를 클립보드에 복사합니다.
- Windows에서는 Copy app info에 사용자 로캘과 ClassicChat 프로필 전용 식별자도 포함됩니다. 첫 복사 때 임의로 생성한 UUID를 `%LOCALAPPDATA%\io.github.stack1245.classicchat\device-id`에 보관합니다. 하드웨어 번호나 다른 앱의 식별자를 읽지 않습니다. 공개 게시물에 붙여넣기 전에 `device_id`를 지우는 편이 좋습니다.
- 기본적으로 메인 창을 닫으면 트레이에 남습니다. 완전히 종료하려면 Windows 트레이에서 Quit, macOS에서 Quit ClassicChat을 선택합니다.
- 미니 창은 항상 위에 표시됩니다. 메인 창은 Settings의 Main window always on top으로 설정합니다. Classic Mode는 일부 업그레이드 안내를 숨기고 사용자 메시지의 모서리를 각지게 표시합니다.
- 미니 창은 처음에 포인터가 있는 모니터의 하단 중앙에 뜹니다. 같은 화면에서는 이동한 위치를 기억합니다. 다른 화면에서 호출하면 그 화면의 작업 영역 하단으로 이동합니다.
- Windows 미니 창에는 메뉴 막대가 없습니다. Ctrl+Shift+O로 새 대화를 엽니다. Ctrl+Shift+M은 저장된 일반 대화 및 GPT 대화 주소를 메인 창에서 엽니다. 전송하지 않은 입력은 옮겨지지 않습니다.
- 화면 캡처는 Windows 대화 창에서 Ctrl+Shift+S로, macOS에서는 Mini Chat 메뉴의 Take Screenshot…으로 시작합니다. Windows에서는 활성 대화에서 Choose window or screen을 눌러 캡처 대상을 정합니다. 미리보기에서 드래그로 영역을 자르고 Attach를 누르면 원래 대화에 PNG 붙여넣기를 시도합니다. 전체 화면을 선택하면 미리보기 창 자체가 포함될 수 있습니다. 활성 대화가 없거나 Use Snipping Tool을 선택하면 Windows 캡처 도구를 사용하고 Ctrl+V로 직접 붙여넣습니다. macOS에서는 대화 입력란에 커서를 두고 실행하면 선택한 PNG를 클립보드에 복사하고 동일한 대화의 활성 입력란에 붙여넣기를 시도합니다. 입력란이나 대화가 달라지면 자동 첨부를 건너뜁니다. 캡처 중 클립보드가 변경되면 다시 선택합니다. 자동 첨부가 되지 않으면 클립보드 내용을 확인한 뒤 Command+V로 붙여넣습니다. 취소하면 이전 클립보드 내용이 남을 수 있습니다. 첨부 미리보기를 확인한 뒤 전송합니다.
- Windows 설치 중 로그인 시 백그라운드 시작을 선택하면 현재 계정에만 시작 바로가기를 만듭니다. 기본값은 해제입니다. 등록 후에는 Settings의 Windows startup apps…에서 켜거나 끌 수 있습니다. Start hidden은 일반 실행 때 창을 숨기는 별도 설정입니다.
- Windows 설치본은 작업 표시줄 점프 목록에 Open companion window, Reload, Quit ClassicChat 명령을 등록합니다. Windows 정책에 따라 메뉴가 표시되지 않을 수 있습니다.
- 로그인에는 운영체제 웹뷰의 기본 프로필을 사용합니다. 외부 링크는 기본 브라우저에서 열립니다. 일부 인증 제공자는 내장 웹뷰에서의 로그인을 제한할 수 있습니다.

## 빌드

Node.js, Rust 및 해당 OS의 Tauri v2 빌드 환경을 준비합니다. Windows 설치본에는 Inno Setup 6, macOS Universal 빌드에는 Rust의 aarch64-apple-darwin 및 x86_64-apple-darwin 타깃이 필요합니다.

```sh
npm install
cargo fmt --manifest-path src-tauri/Cargo.toml --all -- --check
cargo clippy --manifest-path src-tauri/Cargo.toml --all-targets -- -D warnings
cargo check --manifest-path src-tauri/Cargo.toml
cargo test --manifest-path src-tauri/Cargo.toml

# Windows
npm run tauri build -- --no-bundle
iscc installer/classicchat.iss

# macOS
npm run tauri build -- --target universal-apple-darwin
```

[MIT License](LICENSE) · [검증 기록](VERIFICATION.md)

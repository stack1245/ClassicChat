# ClassicChat

Lightweight desktop wrapper for ChatGPT. ClassicChat is an unofficial project and is not affiliated with OpenAI. ChatGPT and OpenAI are trademarks of their respective owners.

## 사용법

1.0.0 후보의 지원 목표는 Windows 10 빌드 17763 이상(x64·ARM64)과 macOS 14 이상(Intel·Apple Silicon)입니다. 현재 검증 범위는 [검증 기록](VERIFICATION.md)과 [출시 기준](MILESTONES.md)을 참고하십시오. Windows에서는 설치 프로그램을 실행합니다. WebView2가 없으면 Microsoft Edge WebView2 Runtime을 설치한 뒤 다시 실행합니다. macOS에서는 Universal DMG에서 앱을 응용 프로그램 폴더로 복사합니다. 두 배포본 모두 서명되지 않았으며 macOS 공증을 받지 않았습니다.

- Windows에서 Alt+Space, macOS에서 Option+Space로 창을 표시하거나 숨깁니다. 1.0.0부터 새 설치의 기본 대상은 미니 창이며 기존에 저장한 대상은 유지됩니다. 충돌하면 Ctrl+Alt+Space, Alt+Shift+Space 순으로 시도합니다. 트레이의 Settings에서 실제 등록 결과를 확인하고 단축키와 대상 창을 변경할 수 있습니다.
- 기본적으로 메인 창을 닫으면 트레이에 남습니다. 완전히 종료하려면 Quit ClassicChat을 선택합니다.
- Always on Top은 메인 창과 미니 창에 함께 적용됩니다. Classic Mode는 일부 업그레이드 안내를 숨기고 사용자 메시지의 모서리를 각지게 표시합니다.
- 로그인 정보는 운영체제 웹뷰의 기본 프로필에 남습니다. 외부 링크는 기본 브라우저에서 열립니다. 일부 인증 제공자는 내장 웹뷰에서의 로그인을 제한할 수 있습니다.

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

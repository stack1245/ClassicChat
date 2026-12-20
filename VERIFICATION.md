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

## 실기 확인 절차

1. 일반 실행 후 창을 닫고 앱을 재실행합니다. 같은 창이 전경으로 복귀하고 입력 포커스를 받아야 합니다.
2. 각 IdP로 로그인한 뒤 미니 창과 재시작 후 세션을 확인합니다. 외부 링크는 기본 브라우저로 열리고 원격 창에서 설정 명령은 거부돼야 합니다.
3. 다른 앱에서 단축키를 누르고 길게 누릅니다. 대상 창이 한 번만 전환돼야 합니다. 후보 키를 차례로 점유하면 폴백 또는 오류가 표시되고 변경 실패 시 기존 키가 유지돼야 합니다.
4. 트레이 좌클릭과 메뉴 6개를 실행합니다. 체크 상태, 설정 창 단일 인스턴스, 두 창의 항상 위 동작, Quit 후 종료를 확인합니다.
5. Classic Mode를 켜고 대화 이동·새로고침 후 전송, 스크롤, 복사, 입력을 시험합니다. 끄면 추가한 스타일이 모두 제거돼야 합니다.
6. 창 이동·최대화·재시작 후 위치와 크기를 확인하고 보조 모니터를 분리해 화면 밖 창이 중앙에 복원되는지 확인합니다. WebView2 미설치 환경에서 설치 안내를 확인합니다.

## TODO(verify)

- `src-tauri/src/main.rs:24` — OAuth 리디렉션, 팝업 도메인 및 임베디드 로그인 허용 여부
- `ui/classic.css:1` — 실제 로그인 화면의 데스크톱·미니 선택자
- `ui/classic.js:33` — 두 웹뷰의 CSP 환경에서 constructed stylesheet 적용 여부

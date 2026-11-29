# MemoBar

macOS 메뉴 막대(Menu Bar) 팝오버에서 통합 Markdown 편집, 하위 페이지 계층, 날짜·시간 기반 기한 알림을 가볍게 사용할 수 있는 미니멀 macOS 앱입니다.

## 주요 기능

- **메뉴 막대 전용 앱**: Dock 아이콘과 별도 메인 창 없이 메뉴 막대 아이콘(`note.text`)으로만 동작합니다 (`LSUIElement = true`, `.accessory` 정책).
- **통합 실시간 Markdown 편집기**:
  - 별도의 편집/미리보기 전환 없이 하나의 편집 화면에서 제목(`#`, `##`, `###`), 굵게(`**텍스트**`), 기울임(`*텍스트*`), 취소선(`~~텍스트~~`), 목록(`-`, `*`, `1.`), 체크박스(`- [ ]`, `- [x]`), 인라인 코드(`` `코드` ``), 인용(`>`), 구분선(`---`) 서식이 실시간으로 반영됩니다.
  - 원본 Markdown 텍스트를 그대로 유지하므로 복사/붙여넣기, 실행 취소(`⌘Z`), 한글 IME 조합이 자연스럽게 동작합니다.
  - 체크박스 `[ ]` / `[x]`를 클릭해 바로 완료 상태를 토글할 수 있습니다.
- **접을 수 있는 페이지 목차 & 검정에 가까운 다크 테마**:
  - 왼쪽: 접고 펼 수 있는 계층형 페이지 목차(`목차`), `기한순` 정렬 토글, 새 페이지 추가(`+`), 우클릭 메뉴(`하위 페이지 추가`, `페이지 삭제`).
  - 오른쪽 상단: 목차 열기/접기 버튼, 페이지별 기한(날짜 및 시간) 선택 및 해제.
- **`/page`로 하위 페이지 생성**:
  - 편집기 줄에 `/page` 또는 `/page 하위 페이지 제목`을 입력하고 `Enter`를 누르면 현재 메모 아래에 별도 제목과 본문을 가진 하위 페이지가 생성되고 바로 열립니다.
- **날짜·시간 기한, 기한순 정렬 및 메뉴 막대 빨간 점 표시**:
  - 페이지마다 날짜와 시간을 포함한 기한을 설정할 수 있으며, 어느 페이지든 기한이 **1시간 이내로 다가오거나 지나면** 팝오버가 닫혀 있어도 메뉴 막대 아이콘에 작은 빨간 점이 표시됩니다.
  - 지난 기한은 지우거나 미래(1시간 초과)로 변경할 때까지 빨간 점이 유지되며, 기한이 없는 페이지는 제외됩니다.
  - 기존 날짜만 저장된 항목은 해당 날짜의 종료 시각(`23:59:59`)으로 처리됩니다.
  - 앱 시작, 기한 변경/삭제, 시간 경과(주기 타이머), 잠자기 복귀 시 자동으로 갱신됩니다.
- **자동 저장 및 기존 `memo.txt` 무손실 이관**:
  - 저장 경로: `~/Library/Application Support/MemoBar/workspace.json`
  - 기존 단일 `~/Library/Application Support/MemoBar/memo.txt`가 있는 경우 내용 유실 없이 첫 페이지로 자동 이관하며, 원본 `memo.txt`는 백업으로 보존합니다.

## 요구 사항

- macOS 13.0 이상
- Swift 6.0 이상 (Xcode 또는 Command Line Tools)

## 빌드 및 실행 방법

### 1. 바로 빌드 후 실행 (개발/테스트용)

```bash
swift run MemoBar
```

### 2. `.app` 번들 빌드 및 실행 (권장)

```bash
./scripts/build-app.sh
open build/MemoBar.app
```

원한다면 생성된 `build/MemoBar.app`을 `/Applications` 폴더로 복사해서 사용할 수 있습니다.

## 테스트 실행

```bash
swift test
```

Xcode 없이 macOS Command Line Tools만 설치된 환경에서는 Swift Testing 매크로 플러그인을 명시해 실행할 수 있습니다.

```bash
swift test -Xswiftc -load-plugin-library -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib
```

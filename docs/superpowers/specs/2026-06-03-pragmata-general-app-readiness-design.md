# PRAGMATA 일반 앱 전환 및 적용 준비도 설계

## 목적

`PragmataTrainerMenuBar`를 메뉴바 중심 앱에서 일반 macOS 창 앱으로 전환한다. 사용자는 메뉴 항목을 추측해서 누르는 대신, 한 화면에서 현재 준비 상태를 보고 `값 적용` 또는 `값 원복`을 실행한다.

핵심 목표는 다음과 같다.

1. 게임에 값을 적용하기 위해 필요한 준비 조건을 명확히 보여준다.
2. `PRAGMATA.exe` 실행 여부와 실제 적용 가능 여부를 분리해서 표시한다.
3. 평소 UI는 단순하게 유지하고, 적용 버튼을 누르면 단계별 확인 흐름을 실행한다.
4. 후보가 불안정한 강화 부품은 기본 적용 범위에 넣지 않는다.

## 사용자 흐름

기본 화면은 하나의 창으로 구성한다.

```text
PRAGMATA Trainer

상태: 설정 필요 / 게임 미실행 / 게임 감지됨 / 적용 가능 / 최근 실패

준비 상태
- CrossOver wine
- PRAGMATA 폴더
- 트레이너 도구
- 게임 실행
- 메모리 접근
- 적용 대상 발견

[준비 상태 확인]
[값 적용]
[값 원복]

[마지막 로그 열기] [설정]
```

`값 적용`은 마법사처럼 동작한다. 별도의 복잡한 wizard 화면을 만들지는 않고, 버튼 실행 중 단계별 상태를 갱신하고 실패 시 해당 단계의 안내를 표시한다.

```text
1. 경로 확인
2. PRAGMATA.exe 실행 확인
3. read-only scan 실행
4. 적용 대상 발견 확인
5. 사용자 확인
6. write action 실행
7. 결과 표시
```

## 적용 전 준비 조건

앱은 적용 가능 상태를 다음 단계로 나누어 평가한다.

### 1. 설정 준비

- CrossOver `wine` 실행 파일이 존재한다.
- CrossOver bottle 이름이 설정되어 있다.
- PRAGMATA 설치 폴더가 존재한다.
- 필요한 trainer 도구가 존재한다.
  - `pragmata_win_trainer.exe`
  - `pragmata_luna_patch.exe`
  - `pragmata_resource_probe.exe`

### 2. 게임 실행 준비

- macOS 프로세스 목록에서 `PRAGMATA.exe`가 감지된다.
- 이 단계는 빠른 힌트일 뿐이며, 적용 가능 상태의 최종 근거로 사용하지 않는다.

### 3. 메모리 접근 준비

- Windows-side trainer 또는 probe를 CrossOver bottle 안에서 실행한다.
- `pid > 0`이 출력된다.
- `open_process=ok`가 출력된다.

### 4. 적용 대상 준비

- read-only scan 결과에서 적용 대상 패턴이 발견된다.
- 탄약 적용은 `pragmata_win_trainer.exe --scan-ammo` 결과를 사용한다.
- 루나 필라멘트 적용은 `pragmata_luna_patch.exe --scan-luna-filament` 또는 이후 갱신된 scan 결과를 사용한다.
- 강화 부품은 후보가 안정화되지 않았으므로 기본 readiness 성공 조건에 포함하지 않는다.

## 기본 적용 범위

`값 적용`은 기본적으로 다음만 실행한다.

1. 탄약 적용
2. 루나 필라멘트 적용

강화 부품은 현재 `value=1` 후보가 너무 많고 false candidate 이력이 있으므로 포함하지 않는다. 이후 `1 -> 2 -> 3`처럼 실제 게임 수치 변화로 후보가 안정화되면 별도 기능으로 추가한다.

`값 원복`은 기존 원복 가능한 항목만 실행한다.

1. 탄약 원복
2. 루나 필라멘트 원복

## UI 구조

### 메인 창

일반 AppKit 앱으로 전환한다. 기존 status item 메뉴는 제거한다.

메인 창은 다음 책임만 가진다.

- 현재 readiness 상태 표시
- 준비 상태 확인 실행
- 값 적용 실행
- 값 원복 실행
- 마지막 로그 열기
- 설정 화면 열기

### 설정 화면

설정 기능은 메인 창에서 숨기고 `설정` 버튼 뒤로 이동한다.

포함 항목:

- 자동 탐색 다시 실행
- CrossOver wine 선택
- PRAGMATA 폴더 선택
- Bottle 이름 설정
- 트레이너 도구 설치/교체
- 설치된 트레이너 도구 열기
- 설치된 트레이너 도구 제거
- 설정 파일 위치 열기
- 설정 초기화

## 상태 모델

새로운 core 모델을 추가한다.

```swift
public enum TrainerReadinessState: Equatable, Sendable {
    case needsSetup
    case gameNotRunning
    case gameDetected
    case applyReady
    case failed(String)
}
```

세부 checklist는 별도 구조로 둔다.

```swift
public struct TrainerReadinessReport: Equatable, Sendable {
    public var state: TrainerReadinessState
    public var checks: [TrainerReadinessCheck]
    public var logURL: URL?
}

public struct TrainerReadinessCheck: Equatable, Sendable {
    public var title: String
    public var status: TrainerReadinessCheckStatus
    public var detail: String
}
```

UI는 이 report만 렌더링한다. 경로 진단, 프로세스 감지, trainer scan parsing은 UI에서 직접 판단하지 않는다.

## 명령 실행 정책

- `준비 상태 확인`은 write action을 실행하지 않는다.
- `값 적용`은 먼저 readiness check를 실행한다.
- readiness가 `applyReady`가 아니면 write action을 실행하지 않는다.
- write action 전에는 확인 dialog를 표시한다.
- 실행 결과는 기존처럼 log file에 남긴다.
- 실패 dialog에는 exit code, 실패 단계, 로그 경로를 보여준다.

## 오류 처리

오류는 사용자가 다음 행동을 알 수 있도록 구체적으로 표현한다.

예시:

```text
게임 미실행
PRAGMATA.exe를 찾지 못했습니다. CrossOver/Steam에서 PRAGMATA를 실행하고 게임 화면까지 진입한 뒤 다시 시도하세요.
```

```text
메모리 접근 실패
게임은 감지됐지만 trainer가 OpenProcess에 실패했습니다. 게임이 완전히 로드된 뒤 다시 시도하세요.
```

```text
적용 대상 미발견
게임은 실행 중이지만 적용 가능한 메모리 패턴을 찾지 못했습니다. 인벤토리 또는 게임플레이 화면 진입 후 다시 확인하세요.
```

## 테스트 전략

구현은 test-first로 진행한다.

1. `TrainerReadinessReport`가 경로 누락을 `needsSetup`으로 분류하는 테스트
2. `PRAGMATA.exe` 미감지를 `gameNotRunning`으로 분류하는 테스트
3. scan 출력의 `pid=0` 또는 `PRAGMATA.exe was not found`를 게임 미실행으로 분류하는 테스트
4. `open_process=ok`와 target 발견 출력을 `applyReady`로 분류하는 테스트
5. `값 적용` command sequence가 readiness 실패 시 write command를 만들지 않는 테스트
6. `값 적용` command sequence가 readiness 성공 시 탄약 + 루나 필라멘트 적용 순서를 만드는 테스트
7. build script가 일반 app bundle을 생성하고 `LSUIElement`를 제거했는지 검증

## 범위 제외

- 강화 부품 적용 기능 추가
- SwiftUI 전면 재작성
- REFramework, DLL proxy, patch PAK 재시도
- save file 편집
- 자동 게임 실행
- background daemon 또는 launch agent

## 마이그레이션 메모

현재 target과 bundle 이름은 우선 유지한다. 사용자가 원하면 후속 작업에서 `PragmataTrainer`로 rename한다. 이번 변경은 동작 안정성과 UI 단순화가 목적이며, 이름 변경은 별도 diff로 분리한다.

# Host 중심 VM 개발/배포 운영 설계

## 목적

하나의 노트북 Host PC에서 여러 고객사 개발 업무를 수행하되, 고객사별 VM은 동시에 하나만 켤 수 있다는 제약을 줄인다.

기존 흐름은 Host 또는 VM에서 구현한 뒤 VM을 켜고 WinMerge로 기준 폴더와 비교하고, 변경 파일을 운영 서버 또는 배포 환경으로 복사한 뒤 컴파일/배포하는 방식이다. 이 방식은 고객사 전환 시 VM 기동, 비교, 파일 선별, 복사 작업이 반복되어 시간이 많이 들고 실수가 발생하기 쉽다.

새 흐름은 Host PC를 개발 이력과 변경 파일 산출의 기준으로 삼고, VM은 고객사별 컴파일/배포 환경으로만 사용한다. 변경 파일 식별은 WinMerge가 아니라 Git diff와 release 추출 스크립트가 담당한다.

## 전제

- Host PC에 고객사별 소스 전체 보관이 허용된다.
- 고객사별 형상관리 방식은 Git, SVN, 무형상관리 등으로 다를 수 있다.
- 구현은 Host PC에서 수행한다.
- 최종 컴파일과 배포는 고객사별 VM 또는 VM에서 접속 가능한 배포 환경에서 수행한다.
- VM은 노트북 메모리 제약상 한 번에 하나만 구동하는 것을 기준으로 한다.
- WinMerge는 필수 비교 도구가 아니라 검증용 보조 도구로 낮춘다.

## 권장안

Host PC에 고객사별 표준 작업 공간을 만들고, 각 고객사 작업 공간 안에 `baseline`, `repo`, `release`, `vm-sync`, `docs`를 분리한다.

```text
C:\work\customers\
  pulmuone\
    baseline\
    repo\
    release\
    vm-sync\
    docs\
  kkm\
    baseline\
    repo\
    release\
    vm-sync\
    docs\
  viewworks\
    baseline\
    repo\
    release\
    vm-sync\
    docs\
  lscable\
    baseline\
    repo\
    release\
    vm-sync\
    docs\
```

`repo`는 Host에서 실제 구현하는 Git 작업본이다. `baseline`은 고객사 현재 기준본 또는 운영 반영 기준 스냅샷이다. `release`는 특정 배포 단위에서 변경된 파일만 추출한 산출물이다. `vm-sync`는 VM으로 넘길 준비가 끝난 파일 묶음 또는 Git bundle을 두는 전달 구역이다. `docs`는 작업 메모, 분석 결과, agentmemory/understand-anything 연계 문서를 둔다.

## 구성 요소

### 1. Customer Workspace

고객사별 루트 디렉터리다. 고객사 간 파일, 배포 산출물, 지식화 산출물을 섞지 않는다.

각 고객사는 같은 폴더 구조와 같은 명령 흐름을 사용한다. 고객사마다 형상관리 방식이 달라도 Host 내부 표준은 동일하게 유지한다.

### 2. Baseline

`baseline`은 비교 기준이다. 최초 도입 시 고객사 VM 또는 기존 개발 폴더에서 현재 기준 소스를 복사한다.

무형상관리 고객사의 경우 `baseline`이 기존 WinMerge 기준 폴더 역할을 대체한다. Git/SVN 고객사의 경우에도 특정 배포 기준점을 `baseline`에 보관하면 실제 운영 반영 기준을 명확히 확인할 수 있다.

### 3. Repo

`repo`는 Host에서 작업하는 Git 저장소다. 고객사가 Git을 쓰지 않더라도 Host 내부에서는 Git으로 관리한다.

최초 기준본을 첫 커밋으로 만든 뒤 모든 변경은 브랜치와 커밋으로 기록한다. 고객사 원격 Git/SVN이 있는 경우에는 Host repo가 직접 연결되거나, 별도 import/export 절차를 둔다.

### 4. Release

`release`는 이번 배포 대상 파일만 모은 폴더다.

Git diff 결과를 기준으로 변경 파일 목록을 만들고, 해당 파일만 원래 경로 구조를 유지하여 release 폴더로 복사한다. 삭제 파일은 별도 manifest에 기록한다.

예시는 다음과 같다.

```text
release\
  2026-06-26-order-fix\
    files\
      src\...
      web\...
    manifest.json
    changed-files.txt
    deleted-files.txt
    release-notes.md
```

### 5. VM Sync

`vm-sync`는 VM으로 넘길 수 있는 최종 전달 구역이다.

VM에서 Host 공유 폴더를 접근할 수 있으면 `release`를 직접 읽어도 된다. VM에서 Git 사용이 가능하면 Host repo를 pull한다. VM 네트워크가 제한되면 release 폴더를 압축 파일로 만들어 공유 폴더나 이동식 전달 경로에 둔다.

## 표준 작업 흐름

### 최초 고객사 등록

1. 고객사 루트 폴더를 만든다.
2. 현재 기준 소스를 `baseline\current`에 복사한다.
3. 동일한 내용을 `repo`에 복사하고 Git 저장소를 초기화한다.
4. 첫 커밋을 `baseline-import`로 만든다.
5. 기준 태그를 만든다.

예시 태그:

```text
pulmuone-baseline-2026-06-26
kkm-baseline-2026-06-26
viewworks-baseline-2026-06-26
lscable-baseline-2026-06-26
```

### 구현

1. Host의 고객사 `repo`에서 작업 브랜치를 만든다.
2. Codex, IDE, agentmemory, understand-anything을 Host에서 사용한다.
3. 변경은 의미 단위로 커밋한다.
4. 배포 준비 시 기준 태그 또는 기준 브랜치와 현재 브랜치를 diff한다.

브랜치 예시:

```text
work/order-fix
work/interface-patch
hotfix/login-timeout
```

### 변경 파일 산출

1. 기준 태그와 현재 HEAD 사이의 변경 파일을 계산한다.
2. 변경/추가 파일은 `release\<배포명>\files`에 원래 경로로 복사한다.
3. 삭제 파일은 `deleted-files.txt`와 `manifest.json`에 기록한다.
4. 커밋 범위, 생성 시각, 작업자, 브랜치, 기준 태그를 manifest에 기록한다.
5. 필요하면 WinMerge로 `baseline`과 `repo` 또는 `release`를 검증한다.

### VM 반영

VM 반영 방식은 고객사별로 하나를 기본값으로 정한다.

1. Git 가능 고객사: VM에서 Host repo 또는 bare repo를 `git pull`한다.
2. Git 설치 불가 고객사: VM에서 Host 공유 폴더의 `release`만 가져간다.
3. 네트워크 제한 고객사: Host에서 release zip을 만들고 VM으로 수동 전달한다.

VM에서는 소스 변경 파일 선별을 하지 않는다. VM은 받은 repo 또는 release를 기준으로 컴파일과 배포만 수행한다.

### 배포 후 기준 갱신

배포가 완료되면 Host repo에 배포 태그를 남긴다.

```text
pulmuone-release-2026-06-26-order-fix
```

운영 반영 기준이 바뀌면 `baseline`도 갱신한다. 고객사에서 운영본을 다시 내려받아야 하는 경우에는 `baseline\YYYY-MM-DD-release-name` 형태로 스냅샷을 보관하고 `baseline\current`를 최신 기준으로 맞춘다.

## 데이터 흐름

```text
고객사 VM/기존 기준 소스
  -> Host baseline
  -> Host repo 최초 커밋
  -> Host repo 구현
  -> Git diff 기반 release 생성
  -> VM pull 또는 release 수신
  -> VM 컴파일/배포
  -> Host repo release 태그
  -> Host baseline 갱신
```

## Git 전략

고객사별 `repo`는 독립 저장소로 운영한다. 하나의 monorepo에 모든 고객사를 넣지 않는다. 고객사별 보안 경계, 배포 주기, 툴 체인이 다르므로 저장소를 분리하는 편이 운영상 안전하다.

기본 브랜치는 `main`으로 둔다. `main`은 현재 배포 기준 또는 배포 완료 기준을 나타낸다. 작업은 `work/*` 또는 `hotfix/*` 브랜치에서 수행한다. 배포가 완료되면 작업 브랜치를 `main`에 병합하고 release 태그를 남긴다.

외부 Git/SVN이 있는 고객사는 외부 기준과 Host 내부 기준의 관계를 고객사별 문서에 기록한다. 외부 저장소와 직접 동기화할 수 있으면 remote를 연결하고, 불가능하면 export/import 절차를 release 단계에 포함한다.

## Agentmemory와 Understand-Anything 활용

Host repo를 기준으로 분석한다. VM 내부에서만 Codex 세션을 유지하지 않는다.

고객사별 `docs` 아래에 다음 산출물을 둔다.

```text
docs\
  notes\
  architecture\
  release-history\
  agentmemory\
  understand\
```

민감한 접속 정보, 계정, 인증서, 운영 서버 IP, 고객사 내부 URL은 Git에 커밋하지 않는다. 필요한 경우 `docs\local-private`처럼 `.gitignore` 대상 폴더에만 둔다.

## 예외 처리

### 삭제 파일

release의 `files` 폴더만 복사하면 삭제가 반영되지 않는다. 삭제 파일은 `deleted-files.txt`와 `manifest.json`에 반드시 기록하고, VM 배포 절차에서 삭제 반영 여부를 확인한다.

### 바이너리 파일

대용량 바이너리나 컴파일 산출물은 기본적으로 Git에 넣지 않는다. 소스에 포함되어야 하는 바이너리 리소스는 고객사별 `.gitignore` 예외 규칙으로 명시한다.

### 고객사별 생성 파일

컴파일 산출물, 로그, IDE 설정, 캐시, 서버별 설정 파일은 `.gitignore`로 제외한다. 단, 배포에 필요한 설정 템플릿은 예시 파일로 관리한다.

### VM에서 긴급 수정 발생

원칙적으로 VM에서 직접 소스를 수정하지 않는다. 불가피하게 VM에서 수정한 경우, 해당 파일을 Host repo로 가져와 별도 커밋으로 기록한 뒤 release를 다시 생성한다.

## 검증

1. 변경 파일 목록이 의도한 파일만 포함하는지 확인한다.
2. release 폴더의 경로 구조가 원본과 동일한지 확인한다.
3. 삭제 파일 목록이 배포 절차에 반영되는지 확인한다.
4. VM에서 pull 또는 release 수신 후 컴파일이 성공하는지 확인한다.
5. 배포 완료 후 release 태그와 release 폴더가 서로 같은 커밋 범위를 가리키는지 확인한다.

WinMerge 검증이 필요한 경우에는 다음 비교만 수행한다.

```text
baseline\current <-> repo
release\<배포명>\files <-> VM 반영 대상
```

## 단계적 도입

1. 고객사 하나를 파일럿으로 선정한다.
2. 기존 기준 소스를 Host의 `baseline`과 `repo`로 가져온다.
3. 작은 수정 건 하나를 Host에서 구현한다.
4. Git diff 기반으로 release를 만든다.
5. VM에서 release를 받아 컴파일/배포한다.
6. 문제가 없으면 나머지 고객사에 같은 표준을 적용한다.

파일럿 고객사는 최근 변경 범위가 작고, 배포 절차가 비교적 단순한 곳을 선택한다.

## 성공 기준

- 고객사 전환 시 기존 Codex 세션과 Host 작업 흐름을 유지할 수 있다.
- 변경 파일 식별을 VM에서 수동 WinMerge로 수행하지 않는다.
- 배포 단위마다 변경 파일 목록, 삭제 파일 목록, release notes, Git 태그가 남는다.
- VM은 구현 공간이 아니라 컴파일/배포 검증 공간으로 사용된다.
- 고객사별 업무 지식과 코드 분석 산출물이 Host에서 누적된다.

## 1차 구현 범위

1차 구현은 운영 표준과 자동화 뼈대를 만드는 데 집중한다.

- 고객사별 표준 폴더 생성 스크립트
- 기존 기준본을 Git repo로 등록하는 초기화 스크립트
- Git diff 기반 release 추출 스크립트
- release manifest 생성
- 고객사별 README 템플릿
- 샘플 고객사 1곳 파일럿 적용 절차

VM 내부 자동 배포, 운영 서버 접속 자동화, 고객사별 컴파일 자동화는 1차 범위에 포함하지 않는다. 이 항목들은 고객사별 보안 정책과 툴 체인이 확인된 뒤 별도 단계로 진행한다.

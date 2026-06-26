# Host 중심 VM 개발/배포 운영 설계

## 목적

하나의 노트북 Host PC에서 여러 고객사 개발 업무를 수행하되, 고객사별 VM은 동시에 하나만 켤 수 있다는 제약을 줄인다.

기존 흐름은 Host 또는 VM에서 구현한 뒤 VM을 켜고 WinMerge로 기준 폴더와 비교하고, 변경 파일을 운영 서버 또는 배포 환경으로 복사한 뒤 컴파일/배포하는 방식이다. 이 방식은 고객사 전환 시 VM 기동, 비교, 파일 선별, 복사 작업이 반복되어 시간이 많이 들고 실수가 발생하기 쉽다.

새 흐름은 Host PC를 개발 이력, 변경 파일 산출, 고객사별 업무 지식 축적의 기준으로 삼고, VM은 고객사별 컴파일/배포 환경으로만 사용한다. 변경 파일 식별은 WinMerge가 아니라 Git diff와 release 추출 스크립트가 담당한다.

## 전제

- Host PC에 고객사별 소스 전체 보관이 허용된다.
- 고객사별 형상관리 방식은 Git, SVN, 무형상관리 등으로 다를 수 있다.
- 구현은 Host PC에서 수행한다.
- 최종 컴파일과 배포는 고객사별 VM 또는 VM에서 접속 가능한 배포 환경에서 수행한다.
- 각 VM에서 Host PC에 구성된 Git 저장소 접근이 가능하다.
- VM은 노트북 메모리 제약상 한 번에 하나만 구동하는 것을 기준으로 한다.
- WinMerge는 필수 비교 도구가 아니라 검증용 보조 도구로 낮춘다.

## 권장안

현재 작업 루트인 `C:\Users\ASUS\dxt-work-area`를 운영 기준 루트로 사용한다. 이 루트 저장소는 고객사 소스 자체를 담는 monorepo가 아니라, 고객사별 작업공간, 자동화 스크립트, 운영 문서, 템플릿을 관리하는 orchestration 저장소다.

고객사별 작업 폴더 안에는 `baseline`, `repo`, `release`, `refs`, `docs`를 분리한다. `repo` 아래에는 고객사별 실제 개발 모듈을 별도 Git 저장소로 둔다.

```text
C:\Users\ASUS\dxt-work-area\
  customers\
    pulmuone\
      baseline\
      repo\
        awc\
        bmide\
        configurations\
        customizations\
      release\
      refs\
      docs\
    kkm\
      baseline\
      repo\
        awc\
        bmide\
        configurations\
        customizations\
      release\
      refs\
      docs\
    viewworks\
      baseline\
      repo\
        awc\
        bmide\
        configurations\
        customizations\
      release\
      refs\
      docs\
    lscable\
      baseline\
      repo\
        awc\
        bmide\
        configurations\
        customizations\
      release\
      refs\
      docs\
  siemens\
    docs\
    manuals\
    knowledge_base\
    support_cases\
  scripts\
  templates\
  config\
  docs\
```

`repo\awc`, `repo\bmide`, `repo\configurations`, `repo\customizations`는 서로 다른 Git 저장소다. 반면 사용자가 VSCode와 Codex로 여는 작업 단위는 고객사 폴더인 `customers\<customer>`다. 즉, 작업 컨텍스트 단위와 Git 저장소 단위가 다르다.

## 구성 요소

### 1. Customer Workspace

고객사별 루트 디렉터리다. 고객사 간 파일, 배포 산출물, 지식화 산출물을 섞지 않는다.

사용자는 고객사 루트 폴더를 VSCode로 열고 Codex 세션을 진행한다. 이 폴더 안에는 여러 모듈 Git 저장소가 포함될 수 있으므로, 커밋/푸시/태그는 각 모듈 저장소 단위로 수행한다.

### 2. Baseline

`baseline`은 비교 기준이다. 최초 도입 시 고객사 VM 또는 기존 개발 폴더에서 현재 기준 소스를 복사한다.

무형상관리 고객사의 경우 `baseline`이 기존 WinMerge 기준 폴더 역할을 대체한다. Git/SVN 고객사의 경우에도 특정 배포 기준점을 `baseline`에 보관하면 실제 운영 반영 기준을 명확히 확인할 수 있다.

`baseline`은 배포 산출물 생성의 기준 확인용이며, 일반 개발 작업은 `repo\<module>`에서 수행한다.

### 3. Module Repositories

`repo` 아래의 각 모듈 디렉터리는 독립 Git 저장소다.

기본 모듈은 다음 네 가지다.

```text
awc
bmide
configurations
customizations
```

고객사별로 필요 없는 모듈은 생성하지 않을 수 있고, 추가 모듈이 필요하면 고객사 설정에 명시한다. 고객사가 Git을 쓰지 않더라도 Host 내부에서는 각 모듈을 Git으로 관리한다.

최초 기준본을 각 모듈 저장소의 첫 커밋으로 만든 뒤 모든 변경은 브랜치와 커밋으로 기록한다. 고객사 원격 Git/SVN이 있는 경우에는 모듈 저장소가 직접 연결되거나, 별도 import/export 절차를 둔다.

### 4. Release

`release`는 이번 배포 대상 파일만 모은 폴더다.

Git diff 결과를 기준으로 변경 파일 목록을 만들고, 해당 파일만 원래 경로 구조를 유지하여 release 폴더로 복사한다. 삭제 파일은 별도 manifest에 기록한다.

모듈이 여러 개이므로 release 산출물은 모듈별로 분리한다.

```text
release\
  2026-06-26-order-fix\
    manifest.json
    release-notes.md
    modules\
      awc\
        files\
        changed-files.txt
        deleted-files.txt
      bmide\
        files\
        changed-files.txt
        deleted-files.txt
      configurations\
        files\
        changed-files.txt
        deleted-files.txt
      customizations\
        files\
        changed-files.txt
        deleted-files.txt
```

`release` 폴더 자체는 별도 Git 저장소로 만들지 않는다. release는 각 모듈 Git 저장소의 기준 태그와 대상 커밋에서 재생성 가능한 산출물이기 때문이다. 대신 manifest, release notes, 기준 태그, 대상 커밋을 정확히 남긴다.

### 5. Refs

`refs`는 고객사별 참조 문서 영역이다.

매뉴얼, 프로젝트 수행 완료 문서, 업무 관련 문서, 고객사별 분석 자료를 둔다. 대외비 문서나 접속 정보가 포함될 수 있으므로 기본적으로 고객사 모듈 Git 저장소에는 넣지 않는다. 별도 보관 정책이 필요하면 고객사별 README에 명시한다.

### 6. Siemens Knowledge Workspace

`siemens`는 특정 고객사에 종속되지 않는 Teamcenter, Active Workspace, BMIDE, configuration, customization 공통 지식 영역이다.

```text
siemens\
  docs\
  manuals\
  knowledge_base\
  support_cases\
```

`manuals`에는 Teamcenter와 Active Workspace 버전별 문서와 매뉴얼을 둔다. `support_cases`에는 고객사 이슈 처리 중 Siemens Support Center에서 확인한 유효한 결과를 출처와 함께 저장한다. `knowledge_base`에는 원문을 바탕으로 재구성한 위키형 지식 문서를 둔다.

대량 문서와 공통 기술 지식은 고객사 폴더에 복제하지 않는다. 고객사별 이슈에서 공통 기술 지식이 필요하면 고객사 문서에서 `siemens` 지식 항목을 참조한다.

## 표준 작업 흐름

### 최초 고객사 등록

1. 고객사 루트 폴더를 만든다.
2. 필요한 모듈 저장소 목록을 결정한다.
3. 현재 기준 소스를 `baseline\current`에 복사한다.
4. 모듈별 기준 소스를 `repo\<module>`에 복사하고 Git 저장소를 초기화한다.
5. 각 모듈 저장소의 첫 커밋을 `baseline-import`로 만든다.
6. 각 모듈 저장소에 기준 태그를 만든다.
7. 고객사 README에 VM 경로, 모듈 목록, 배포 방식, 기준 태그를 기록한다.

예시 태그:

```text
pulmuone-awc-baseline-2026-06-26
pulmuone-bmide-baseline-2026-06-26
pulmuone-configurations-baseline-2026-06-26
pulmuone-customizations-baseline-2026-06-26
```

### 구현

1. `customers\<customer>`를 VSCode로 연다.
2. Codex, IDE, agentmemory, understand-anything을 Host에서 사용한다.
3. 변경이 필요한 모듈 저장소에서 작업 브랜치를 만든다.
4. 변경은 의미 단위로 커밋한다.
5. 배포 준비 시 모듈별 기준 태그 또는 기준 브랜치와 현재 브랜치를 diff한다.

브랜치 예시:

```text
work/order-fix
work/interface-patch
hotfix/login-timeout
```

### 변경 파일 산출

1. 배포 대상 모듈 목록을 결정한다.
2. 모듈별 기준 태그와 대상 커밋 사이의 변경 파일을 계산한다.
3. 변경/추가 파일은 `release\<배포명>\modules\<module>\files`에 원래 경로로 복사한다.
4. 삭제 파일은 모듈별 `deleted-files.txt`와 전체 `manifest.json`에 기록한다.
5. 커밋 범위, 생성 시각, 작업자, 브랜치, 기준 태그, 대상 커밋을 manifest에 기록한다.
6. 필요하면 WinMerge로 `baseline`과 모듈 repo 또는 release를 검증한다.

### VM 반영

기본 VM 반영 방식은 VM 내부에서 Host에 구성된 Git 저장소를 clone 또는 pull하는 방식이다.

1. 최초 1회 VM에서 모듈 저장소를 clone한다.
2. 이후 배포 시 VM에서 대상 모듈 저장소를 pull한다.
3. VM에서 컴파일과 배포를 수행한다.
4. VM에서는 변경 파일 선별을 하지 않는다.

`release`는 변경 파일 묶음 검증과 수동 반영이 필요한 경우를 위한 산출물이다. VM에서 Host Git 접근이 가능하므로 `vm-sync`는 1차 표준 구조에서 제외하고, 네트워크 제한 또는 수동 전달이 필요한 고객사가 생길 때 선택적으로 도입한다.

### 배포 후 기준 갱신

배포가 완료되면 각 모듈 저장소에 배포 태그를 남긴다.

```text
pulmuone-awc-release-2026-06-26-order-fix
pulmuone-customizations-release-2026-06-26-order-fix
```

운영 반영 기준이 바뀌면 `baseline`도 갱신한다. 고객사에서 운영본을 다시 내려받아야 하는 경우에는 `baseline\YYYY-MM-DD-release-name` 형태로 스냅샷을 보관하고 `baseline\current`를 최신 기준으로 맞춘다.

## 데이터 흐름

```text
고객사 VM/기존 기준 소스
  -> Host customers\<customer>\baseline
  -> Host customers\<customer>\repo\<module> 최초 커밋
  -> Host 고객사 폴더에서 구현
  -> 모듈별 Git diff 기반 release 생성
  -> VM에서 모듈 repo clone 또는 pull
  -> VM 컴파일/배포
  -> 모듈별 release 태그
  -> Host baseline 갱신
```

## Git 전략

Git 저장소 단위는 고객사 폴더가 아니라 `repo\<module>`이다. 하나의 고객사 폴더 안에 여러 Git 저장소가 들어간다.

기본 브랜치는 `main`으로 둔다. `main`은 현재 배포 기준 또는 배포 완료 기준을 나타낸다. 작업은 `work/*` 또는 `hotfix/*` 브랜치에서 수행한다. 배포가 완료되면 작업 브랜치를 `main`에 병합하고 release 태그를 남긴다.

이 루트 orchestration 저장소는 고객사 소스 변경 이력을 관리하지 않는다. 루트 저장소는 scripts, templates, config, 운영 문서만 관리한다. 고객사 실제 소스와 배포 파일은 각 모듈 저장소 또는 고객사별 로컬 작업 폴더에서 관리한다.

외부 Git/SVN이 있는 고객사는 외부 기준과 Host 내부 기준의 관계를 고객사별 문서에 기록한다. 외부 저장소와 직접 동기화할 수 있으면 remote를 연결하고, 불가능하면 export/import 절차를 release 단계에 포함한다.

## Agentmemory와 Understand-Anything 활용

고객사별 Codex 작업은 `customers\<customer>`를 VSCode로 열고 수행한다. 이 경로가 세션의 주 작업 컨텍스트가 되므로, 고객사별 업무 지식은 폴더 경로, 파일 경로, 커밋, 개념 태그를 통해 분리한다.

agentmemory는 로컬 memory server를 중심으로 세션, 관찰, 파일, 개념, 커밋 연결 정보를 저장하고 BM25, vector, graph 확장 검색을 함께 사용한다. 기본적으로 전역 서버 성격이 있으므로 고객사 경계를 명확히 하려면 다음 규칙을 적용한다.

- 한 Codex 세션에서는 한 고객사 폴더만 다룬다.
- 기억할 때 고객사 코드와 모듈명을 개념 태그에 포함한다.
- 고객사 간 공유 가능한 지식은 `siemens` 또는 공통 기술 태그로 저장한다.
- 고객사 대외비 정보, 계정, 접속 정보, 운영 서버 정보는 agentmemory에 저장하지 않는다.
- 더 강한 분리가 필요하면 agentmemory 인스턴스 또는 포트를 고객사별로 나누는 방식을 별도 검토한다.

understand-anything은 대상 디렉터리의 `.understand-anything\knowledge-graph.json`에 지식 그래프를 생성한다. 분석 범위는 세 가지로 나눈다.

```text
customers\<customer>\repo\<module>     # 모듈 코드 그래프
customers\<customer>                  # 고객사 통합 작업공간 그래프
siemens\knowledge_base                # 공통 솔루션 지식 그래프
```

대량 매뉴얼과 참조 문서는 먼저 `knowledge_base`의 위키형 Markdown으로 정리한 뒤 `understand-knowledge` 흐름으로 그래프화한다. 코드 저장소 분석은 `understand` 흐름을 사용한다.

고객사별 `docs` 아래에는 다음 산출물을 둔다.

```text
docs\
  notes\
  architecture\
  release-history\
  agentmemory\
  understand\
```

민감한 접속 정보, 계정, 인증서, 운영 서버 IP, 고객사 내부 URL은 Git에 커밋하지 않는다. 필요한 경우 `docs\local-private`처럼 `.gitignore` 대상 폴더에만 둔다.

## VSCode 실행 자동화

고객사별 작업은 고객사 루트 폴더를 VSCode로 여는 방식이므로, 단일 실행 파일 또는 배치 파일로 고객사 폴더를 열 수 있게 한다.

예시:

```text
scripts\Open-CustomerWorkspace.ps1 -Customer pulmuone
scripts\open-pulmuone.cmd
scripts\open-kkm.cmd
scripts\open-viewworks.cmd
scripts\open-lscable.cmd
```

실행 시 `customers\<customer>`를 VSCode로 열고, 필요하면 해당 고객사 README를 함께 확인하도록 안내한다.

## 예외 처리

### 삭제 파일

release의 `files` 폴더만 복사하면 삭제가 반영되지 않는다. 삭제 파일은 모듈별 `deleted-files.txt`와 전체 `manifest.json`에 반드시 기록하고, VM 배포 절차에서 삭제 반영 여부를 확인한다.

### 바이너리 파일

대용량 바이너리나 컴파일 산출물은 기본적으로 Git에 넣지 않는다. 소스에 포함되어야 하는 바이너리 리소스는 고객사별 `.gitignore` 예외 규칙으로 명시한다.

### 고객사별 생성 파일

컴파일 산출물, 로그, IDE 설정, 캐시, 서버별 설정 파일은 `.gitignore`로 제외한다. 단, 배포에 필요한 설정 템플릿은 예시 파일로 관리한다.

### VM에서 긴급 수정 발생

원칙적으로 VM에서 직접 소스를 수정하지 않는다. 불가피하게 VM에서 수정한 경우, 해당 파일을 Host의 해당 모듈 repo로 가져와 별도 커밋으로 기록한 뒤 release를 다시 생성한다.

## 검증

1. 변경 파일 목록이 의도한 모듈과 파일만 포함하는지 확인한다.
2. release 폴더의 경로 구조가 원본 모듈 저장소와 동일한지 확인한다.
3. 삭제 파일 목록이 배포 절차에 반영되는지 확인한다.
4. VM에서 clone 또는 pull 후 컴파일이 성공하는지 확인한다.
5. 배포 완료 후 모듈별 release 태그와 release manifest가 서로 같은 커밋 범위를 가리키는지 확인한다.
6. 고객사 VSCode 실행 스크립트가 올바른 고객사 루트 폴더를 여는지 확인한다.
7. understand-anything 출력이 고객사 또는 모듈별 `.understand-anything` 아래에 생성되는지 확인한다.

WinMerge 검증이 필요한 경우에는 다음 비교만 수행한다.

```text
baseline\current <-> repo\<module>
release\<배포명>\modules\<module>\files <-> VM 반영 대상
```

## 단계적 도입

1. 현재 루트 `C:\Users\ASUS\dxt-work-area`에 표준 폴더와 자동화 스크립트를 만든다.
2. Siemens 공통 지식 폴더를 먼저 만든다.
3. 고객사 하나를 파일럿으로 선정한다.
4. 기존 기준 소스를 Host의 `baseline`과 모듈별 `repo`로 가져온다.
5. 작은 수정 건 하나를 Host에서 구현한다.
6. 모듈별 Git diff 기반으로 release를 만든다.
7. VM에서 해당 모듈 repo를 pull하여 컴파일/배포한다.
8. 문제가 없으면 나머지 고객사에 같은 표준을 적용한다.

파일럿 고객사는 최근 변경 범위가 작고, 배포 절차가 비교적 단순한 곳을 선택한다.

## 성공 기준

- 고객사 전환 시 기존 Codex 세션과 Host 작업 흐름을 유지할 수 있다.
- 고객사 폴더 단위로 VSCode를 열고, 모듈 Git 저장소 단위로 커밋/푸시할 수 있다.
- 변경 파일 식별을 VM에서 수동 WinMerge로 수행하지 않는다.
- VM은 Host Git 저장소를 clone 또는 pull하여 컴파일/배포한다.
- release와 vm-sync는 불필요한 중복 Git 저장소로 관리하지 않는다.
- 배포 단위마다 변경 파일 목록, 삭제 파일 목록, release notes, Git 태그가 남는다.
- 고객사별 업무 지식과 코드 분석 산출물이 Host에서 누적된다.
- Siemens 공통 기술 지식은 고객사별 자료와 분리되어 재사용 가능하게 관리된다.

## 1차 구현 범위

1차 구현은 운영 표준과 자동화 뼈대를 만드는 데 집중한다.

- 루트 기준 `.gitignore`와 README 작성
- 고객사별 표준 폴더 생성 스크립트
- Siemens 공통 지식 폴더 생성 스크립트
- 고객사별 모듈 Git repo 초기화 스크립트
- 모듈별 Git diff 기반 release 추출 스크립트
- release manifest 생성
- 고객사별 README 템플릿
- 고객사별 VSCode 실행 스크립트
- agentmemory/understand-anything 운용 가이드
- 샘플 고객사 1곳 파일럿 적용 절차

VM 내부 자동 배포, 운영 서버 접속 자동화, 고객사별 컴파일 자동화는 1차 범위에 포함하지 않는다. 이 항목들은 고객사별 보안 정책과 툴 체인이 확인된 뒤 별도 단계로 진행한다.

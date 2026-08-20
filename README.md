# 서버 리소스 모니터링 앱 — AWS 클라우드 인프라 배포

GPU 서버 운영 중 `gpu-burn`으로 부하를 걸고 IPMI로 실측 온도를 재검증하던 실무 경험을, 웹 대시보드 앱으로 재현하고 AWS 클라우드 인프라 위에 직접 배포한 프로젝트입니다. AWS SAA에서 배운 이론을 실제로 손으로 구현하며 검증하는 것이 목표였습니다.

- **핵심 지표**: CPU/메모리 사용률 (실측, `psutil`)
- **인프라**: Docker → GitHub Actions CI → Terraform(IaC) → ECS Fargate → CloudWatch/Auto Scaling까지 전 과정을 코드로 구성
- **배포 URL**: (데모 종료 후 `terraform destroy`로 리소스 정리됨 — 재현 시 `terraform apply`로 수 분 내 복구 가능)

---

## 목차

1. [아키텍처](#아키텍처)
2. [기술 스택](#기술-스택)
3. [설계 판단 — 왜 이렇게 만들었는가](#설계-판단--왜-이렇게-만들었는가)
4. [CI/CD 파이프라인](#cicd-파이프라인)
5. [트러블슈팅](#트러블슈팅)
6. [모니터링 및 Auto Scaling 검증](#모니터링-및-auto-scaling-검증)
7. [배운 점](#배운-점)

---

## 아키텍처

![아키텍처 다이어그램](./docs/01-architecture.png)

- **사용자 브라우저 → ALB → ECS Fargate(Private Subnet)** 순으로 트래픽이 전달되며, ECS Task는 외부에서 직접 접근할 수 없습니다.
- **app + db(PostgreSQL) + redis**를 하나의 Task Definition에 묶어 `awsvpc` 네트워크 모드로 `localhost` 통신하게 구성했습니다 (docker-compose 환경과 동일한 통신 방식 재현).
- **VPC Endpoint**를 통해 NAT Gateway 없이 ECR·CloudWatch에 접근하도록 구성했습니다 (아래 설계 판단 참고).
- **CloudWatch 알람 → SNS → 이메일**, **CloudWatch → Auto Scaling** 두 갈래로 모니터링과 자동 대응을 분리했습니다.

---

## 기술 스택

| 구분 | 사용 기술 |
|---|---|
| Backend | Flask, PostgreSQL, Redis |
| Container | Docker, Docker Compose |
| CI | GitHub Actions |
| IaC | Terraform |
| Cloud | AWS (VPC, ECR, ECS Fargate, ALB, CloudWatch, SNS, Auto Scaling) |

---

## 설계 판단 — 왜 이렇게 만들었는가

단순히 정석대로 다 갖추기보다, **비용과 트래픽 패턴을 따져서 필요한 것만 선택**하려 했습니다.

### NAT Gateway 대신 VPC Endpoint

Private Subnet의 ECS Task가 외부와 통신해야 하는 대상을 따져보면 ECR(이미지 pull)과 CloudWatch(로그 전송)뿐이었습니다. NAT Gateway(월 약 3~4만 원)를 쓰는 대신, AWS 내부 서비스로만 가는 전용 통로인 **VPC Endpoint**(S3 Gateway + ECR API/DKR + CloudWatch Logs Interface)로 대체했습니다. 실제로 우리 트래픽 패턴에 정확히 맞는 구성이라 판단했습니다.

### RDS Multi-AZ는 사용하지 않음

DB에 저장하는 데이터는 CPU/메모리 로그와 알람 이벤트 정도로, 데이터 유실이나 짧은 다운타임이 비즈니스에 영향을 주지 않습니다. Multi-AZ RDS(대기 복제본 비용 2배)를 쓰는 대신, 로그성 데이터의 중요도를 고려해 단일 구성으로 유지했습니다.

### Public/Private Subnet은 분리

위와 달리 이 부분은 비용이 거의 들지 않으면서(서브넷 자체는 무료) 보안 원칙(DB·앱 서버를 외부에 노출하지 않는 것)에 해당하므로, 비용 문제와 무관하게 유지했습니다.

---

## CI/CD 파이프라인

![GitHub Actions 성공 화면](./docs/02-ci-success.png)

`main` 브랜치 push 시:

1. Python 문법 검증 (`python -m py_compile`)
2. Docker 이미지 빌드
3. **ECR**로 push (`latest` + 커밋 해시 태그)

초기에는 GHCR을 사용했으나, ECS와의 연동성과 VPC Endpoint를 통한 비용 절감을 위해 **ECR로 전환**했습니다.

---

## 트러블슈팅

실제 배포 과정에서 겪은 문제들과 해결 과정입니다. 완성된 결과보다 이 과정에서의 판단이 더 많은 걸 보여준다고 생각해 남깁니다.

### 1. Private Subnet에서 Docker Hub 이미지 pull 실패

![CannotPullContainerError](./docs/04-dockerhub-error.png)

**증상**: ECS Task가 `CannotPullContainerError`로 계속 재시작됨

**원인**: `app` 이미지는 ECR에서 정상적으로 pull됐지만, `postgres:16`과 `redis:7-alpine`은 Docker Hub 이미지였습니다. Private Subnet에는 ECR/CloudWatch 전용 VPC Endpoint만 구성되어 있어, Docker Hub로 나가는 경로 자체가 없었습니다.

**해결**: postgres, redis 이미지를 각각 ECR로 미러링(pull → tag → push)하고, Task Definition의 이미지 경로를 ECR 주소로 변경했습니다.

**배운 점**: NAT Gateway를 생략하면 Private Subnet에서 접근 가능한 대상이 AWS 서비스로 한정된다는 것을 실제로 확인했습니다.

### 2. 로컬 개발 환경의 보안 정책으로 Docker/Terraform 실행 차단

로컬 Windows 환경에 조직 Application Control 정책이 걸려 있어 Docker Desktop과 Terraform 실행 파일이 모두 차단되었습니다 (`Virtualization support not detected`, `An Application Control policy has blocked this file`).

**해결**: **AWS CloudShell**로 작업 환경을 이전해 Terraform·Docker 작업을 진행했습니다. 로컬 개발 환경에 제약이 있을 때 클라우드 네이티브 도구로 대체하는 경험을 했습니다.

### 3. GitHub Secrets 이름 불일치

```
Credentials could not be loaded, please check your action inputs:
Could not load credentials from any providers
```

GHCR → ECR 전환 과정에서 GitHub Secrets를 `ACCESS_KEY_ID`로 등록했으나, `ci.yml`은 `AWS_ACCESS_KEY_ID`를 참조하고 있어 인증에 실패했습니다. Actions 로그에서 정확한 에러 메시지를 확인하고 Secrets 이름을 수정해 해결했습니다.

### 4. `.gitignore` 누락으로 인한 민감 정보 노출

docker-compose로 구성한 app+db+redis가 실제 리눅스 서버에서 정상 작동하는지, 본격적인 클라우드 인프라(Terraform, ECS Fargate)를 구축하기 전에 먼저 검증하기 위해 임시로 띄운 EC2 환경에서, `.pem` 키 파일과 Terraform 상태 파일(`terraform.tfstate`, 680MB 규모의 `.terraform` 프로바이더 캐시 포함)이 실수로 GitHub에 커밋된 사례가 있었습니다. `git rm --cached`로 추적에서 제거하고, `.gitignore`에 `*.pem`, `terraform.tfstate`, `.terraform/` 등을 추가해 재발을 방지했습니다. 잠깐이라도 Public 레포에 노출된 키는 안전하다고 볼 수 없어, 해당 EC2 인스턴스를 즉시 종료했습니다. (이 EC2는 초기 검증용 임시 환경으로, 최종 아키텍처는 ECS Fargate 기반입니다.)

---

## 모니터링 및 Auto Scaling 검증

### 1. Terraform으로 인프라 구성

![terraform apply 결과](./docs/03-terraform-apply.png)

### 2. ECS Fargate 컨테이너 정상 구동

![app, db, redis 컨테이너 실행 확인](./docs/05-containers-running.png)

### 3. ALB를 통한 외부 접속 성공

![대시보드 접속 화면](./docs/06-dashboard.png)

Target Group에서 ECS Task가 정상(Healthy)으로 등록된 것도 함께 확인했습니다. ALB가 `/healthz` 엔드포인트를 30초 간격으로 호출해, 정상 응답하는 Task로만 트래픽을 라우팅합니다.

![Target Group Healthy](./docs/07-target-group-healthy.png)

### 4. 부하 테스트 → CloudWatch 알람 → 이메일 알림 → 자동 복구

대시보드의 부하 테스트 버튼으로 `stress-ng`를 실행해 CPU 사용률을 인위적으로 높이고, CloudWatch 알람(임계치 70%, 2분 연속 초과)이 실제로 발동하는지 확인했습니다.

CloudWatch 알람 이력 — 상태 전환(OK → ALARM → OK)이 그래프와 로그로 남아 있습니다.

![CloudWatch 알람 기록](./docs/08-cloudwatch-history.png)

SNS를 통한 이메일 알림도 정상적으로 발송·복구되었습니다.

| ALARM 발동 | 복구(OK) |
|---|---|
| ![ALARM 이메일](./docs/09-alarm-email.png) | ![OK 이메일](./docs/10-ok-email.png) |

### 5. Auto Scaling — CPU 기준 Task 자동 확장

CPU 부하가 지속되자 Auto Scaling(Target Tracking, CPU 목표치 50%)이 Task 개수를 1개에서 2개로 자동 확장했습니다.

| 평상시 (1개) | 부하 시 자동 확장 (2개) |
|---|---|
| ![Task 1개](./docs/11-task-1.png) | ![Task 2개로 확장](./docs/12-task-2-scaled.png) |

---

## 배운 점

- **비용과 설계 원칙은 별개의 축**이라는 걸 실감했습니다. Multi-AZ RDS는 비용 대비 효과가 낮아 생략했지만, Public/Private Subnet 분리는 비용이 거의 들지 않으면서 보안 원칙에 해당해 그대로 유지하는 등, 두 판단의 근거가 다르다는 걸 프로젝트를 진행하며 명확히 정리할 수 있었습니다.
- **로컬 개발 환경이 막혀도 클라우드 네이티브 도구(CloudShell)로 우회할 수 있다**는 걸 실제로 경험했습니다.
- **CI/CD에서 실패한 로그를 정확히 읽는 것**이 문제 해결 속도를 크게 좌우한다는 걸 체감했습니다 (Secrets 이름 오타, ECR 권한 문제 등 모두 로그의 정확한 에러 메시지에서 원인을 특정했습니다).
- 실무에서는 `POSTGRES_PASSWORD` 같은 값을 코드에 평문으로 두지 않고 AWS Secrets Manager나 SSM Parameter Store로 관리해야 한다는 점도 이번 프로젝트를 통해 명확히 인식했습니다.

---

## 실행 방법 (로컬 재현)

```bash
git clone https://github.com/shinanyu/monitoring-app.git
cd monitoring-app
docker compose up --build
```

## 인프라 재현 (AWS)

```bash
cd terraform
terraform init
terraform apply
```

`alert_email` 변수(CPU/메모리 알람을 받을 이메일)는 `terraform.tfvars`에 별도로 지정합니다.

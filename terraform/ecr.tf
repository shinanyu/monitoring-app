# ---------------------------------------------
# ECR 리포지토리: Docker 이미지 저장소
# 기존 GHCR 대신 여기로 옮겨서, VPC Endpoint로 NAT Gateway 없이 pull 가능하게 함
# ---------------------------------------------
resource "aws_ecr_repository" "app" {
  name                 = "${var.project_name}-app"
  image_tag_mutability = "MUTABLE" # latest 태그를 계속 덮어쓸 수 있게 허용

  image_scanning_configuration {
    scan_on_push = true # push할 때마다 취약점 스캔 자동 실행 (보안 체크, 비용 없음)
  }

  tags = {
    Name = "${var.project_name}-ecr"
  }
}

# ---------------------------------------------
# db, redis용 ECR 리포지토리
# Docker Hub 이미지(postgres:16, redis:7-alpine)를 미러링해서 저장
# Private Subnet에서 NAT Gateway 없이 VPC Endpoint로 pull 가능하게 하기 위함
# ---------------------------------------------
resource "aws_ecr_repository" "db" {
  name                 = "${var.project_name}-db"
  image_tag_mutability = "MUTABLE"

  image_scanning_configuration {
    scan_on_push = true
  }

  tags = {
    Name = "${var.project_name}-ecr-db"
  }
}

resource "aws_ecr_repository" "redis" {
  name                 = "${var.project_name}-redis"
  image_tag_mutability = "MUTABLE"

  image_scanning_configuration {
    scan_on_push = true
  }

  tags = {
    Name = "${var.project_name}-ecr-redis"
  }
}

# 오래된 이미지 자동 정리 (비용 관리: 이미지 계속 쌓이면 스토리지 비용 발생)
resource "aws_ecr_lifecycle_policy" "app" {
  repository = aws_ecr_repository.app.name

  policy = jsonencode({
    rules = [
      {
        rulePriority = 1
        description  = "최근 10개 이미지만 보관, 나머지는 자동 삭제"
        selection = {
          tagStatus   = "any"
          countType   = "imageCountMoreThan"
          countNumber = 10
        }
        action = {
          type = "expire"
        }
      }
    ]
  })
}

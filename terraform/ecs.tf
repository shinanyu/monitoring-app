# ---------------------------------------------
# CloudWatch Log Group: 컨테이너 로그 저장 위치
# ---------------------------------------------
resource "aws_cloudwatch_log_group" "ecs" {
  name              = "/ecs/${var.project_name}"
  retention_in_days = 7 # 로그 보관 기간 (비용 관리: 무한 보관 방지)

  tags = {
    Name = "${var.project_name}-log-group"
  }
}

# ---------------------------------------------
# ECS Cluster
# ---------------------------------------------
resource "aws_ecs_cluster" "main" {
  name = "${var.project_name}-cluster"

  setting {
    name  = "containerInsights"
    value = "disabled" # Container Insights는 별도 과금이라 포트폴리오 단계에서는 끔
  }

  tags = {
    Name = "${var.project_name}-cluster"
  }
}

# ---------------------------------------------
# ECS Task Definition
# app + db + redis 세 컨테이너를 하나의 Task 안에 정의
# awsvpc 네트워크 모드라 컨테이너끼리 localhost로 통신 가능 (docker-compose와 유사한 구조)
# ---------------------------------------------
resource "aws_ecs_task_definition" "app" {
  family                   = "${var.project_name}-task"
  requires_compatibilities  = ["FARGATE"]
  network_mode              = "awsvpc"
  cpu                        = 512  # 0.5 vCPU (3개 컨테이너 합산 기준)
  memory                     = 1024 # 1GB
  execution_role_arn         = aws_iam_role.ecs_task_execution.arn
  task_role_arn              = aws_iam_role.ecs_task.arn

  container_definitions = jsonencode([
    {
      name      = "app"
      image     = "${aws_ecr_repository.app.repository_url}:latest"
      essential = true
      portMappings = [
        { containerPort = 8000, protocol = "tcp" }
      ]
      environment = [
        { name = "DATABASE_URL", value = "postgresql://user:pass@localhost:5432/monitoring" },
        { name = "REDIS_URL", value = "redis://localhost:6379" },
        { name = "CPU_ALERT_THRESHOLD", value = "70" }
      ]
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.ecs.name
          "awslogs-region"        = var.aws_region
          "awslogs-stream-prefix" = "app"
        }
      }
    },
    {
      name      = "db"
      image     = "${aws_ecr_repository.db.repository_url}:16"
      essential = true
      portMappings = [
        { containerPort = 5432, protocol = "tcp" }
      ]
      environment = [
        { name = "POSTGRES_USER", value = "user" },
        { name = "POSTGRES_PASSWORD", value = "pass" },
        { name = "POSTGRES_DB", value = "monitoring" }
      ]
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.ecs.name
          "awslogs-region"        = var.aws_region
          "awslogs-stream-prefix" = "db"
        }
      }
    },
    {
      name      = "redis"
      image     = "${aws_ecr_repository.redis.repository_url}:7-alpine"
      essential = true
      portMappings = [
        { containerPort = 6379, protocol = "tcp" }
      ]
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.ecs.name
          "awslogs-region"        = var.aws_region
          "awslogs-stream-prefix" = "redis"
        }
      }
    }
  ])

  tags = {
    Name = "${var.project_name}-task"
  }
}

# ---------------------------------------------
# ECS Service
# Task를 실제로 몇 개, 어느 서브넷에 띄울지 관리
# ---------------------------------------------
resource "aws_ecs_service" "app" {
  name            = "${var.project_name}-service"
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.app.arn
  desired_count   = 1 # 우선 1개로 시작 (Auto Scaling 단계에서 조정 예정)
  launch_type     = "FARGATE"

  network_configuration {
    subnets          = aws_subnet.private[*].id # Private Subnet에 배치 (외부 직접 접근 불가)
    security_groups  = [aws_security_group.ecs.id]
    assign_public_ip = false # Private Subnet이라 퍼블릭 IP 불필요 (VPC Endpoint로 ECR 접근)
  }

  depends_on = [
    aws_iam_role_policy_attachment.ecs_task_execution,
    aws_vpc_endpoint.ecr_api,
    aws_vpc_endpoint.ecr_dkr,
    aws_vpc_endpoint.s3,
    aws_vpc_endpoint.logs
  ]

  tags = {
    Name = "${var.project_name}-service"
  }
}

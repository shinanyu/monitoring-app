# ---------------------------------------------
# ECS Task Execution Role
# ECS가 "컨테이너를 실행하기 위해" 필요한 권한 (ECR pull, CloudWatch Logs 쓰기)
# 컨테이너 안의 애플리케이션 코드가 갖는 권한이 아니라, ECS 자체가 갖는 권한임
# ---------------------------------------------
resource "aws_iam_role" "ecs_task_execution" {
  name = "${var.project_name}-ecs-execution-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "ecs-tasks.amazonaws.com"
        }
      }
    ]
  })

  tags = {
    Name = "${var.project_name}-ecs-execution-role"
  }
}

# AWS가 미리 만들어둔 관리형 정책: ECR pull + CloudWatch Logs 쓰기 권한 포함
resource "aws_iam_role_policy_attachment" "ecs_task_execution" {
  role       = aws_iam_role.ecs_task_execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

# ---------------------------------------------
# ECS Task Role
# 컨테이너 "안"의 애플리케이션 코드가 다른 AWS 서비스를 호출할 때 쓰는 권한
# 지금 앱은 별도 AWS API를 호출하지 않으므로 최소 권한(빈 역할)으로 생성
# ---------------------------------------------
resource "aws_iam_role" "ecs_task" {
  name = "${var.project_name}-ecs-task-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "ecs-tasks.amazonaws.com"
        }
      }
    ]
  })

  tags = {
    Name = "${var.project_name}-ecs-task-role"
  }
}

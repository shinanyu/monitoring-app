output "vpc_id" {
  description = "생성된 VPC의 ID"
  value       = aws_vpc.main.id
}

output "public_subnet_ids" {
  description = "Public Subnet ID 목록"
  value       = aws_subnet.public[*].id
}

output "private_subnet_ids" {
  description = "Private Subnet ID 목록"
  value       = aws_subnet.private[*].id
}

output "alb_security_group_id" {
  description = "ALB 보안 그룹 ID"
  value       = aws_security_group.alb.id
}

output "ecs_security_group_id" {
  description = "ECS 보안 그룹 ID"
  value       = aws_security_group.ecs.id
}

output "ecr_repository_url" {
  description = "이미지를 push할 ECR 리포지토리 주소"
  value       = aws_ecr_repository.app.repository_url
}

output "ecs_cluster_name" {
  description = "생성된 ECS 클러스터 이름"
  value       = aws_ecs_cluster.main.name
}

output "ecs_service_name" {
  description = "생성된 ECS 서비스 이름"
  value       = aws_ecs_service.app.name
}

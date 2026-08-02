variable "aws_region" {
  description = "리소스를 생성할 AWS 리전"
  type        = string
  default     = "ap-northeast-2" # 서울
}

variable "project_name" {
  description = "리소스 이름에 붙일 프로젝트 식별자 (태그/네이밍 통일용)"
  type        = string
  default     = "monitoring-app"
}

variable "vpc_cidr" {
  description = "VPC 전체 IP 대역"
  type        = string
  default     = "10.0.0.0/16"
}

# 고가용성을 위해 서로 다른 AZ 2개 사용
variable "availability_zones" {
  description = "사용할 가용 영역 목록 (서울 리전 기준 2개)"
  type        = list(string)
  default     = ["ap-northeast-2a", "ap-northeast-2c"]
}

# ALB가 위치할 Public Subnet 대역 (AZ별로 하나씩)
variable "public_subnet_cidrs" {
  description = "Public Subnet CIDR 목록"
  type        = list(string)
  default     = ["10.0.0.0/24", "10.0.1.0/24"]
}

# ECS Task(앱/DB/Redis)가 위치할 Private Subnet 대역
variable "private_subnet_cidrs" {
  description = "Private Subnet CIDR 목록"
  type        = list(string)
  default     = ["10.0.10.0/24", "10.0.11.0/24"]
}

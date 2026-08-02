# ---------------------------------------------
# VPC
# ---------------------------------------------
resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name = "${var.project_name}-vpc"
  }
}

# ---------------------------------------------
# Public Subnet (ALB가 위치할 곳, 인터넷 게이트웨이로 직접 나가는 경로 보유)
# ---------------------------------------------
resource "aws_subnet" "public" {
  count = length(var.public_subnet_cidrs)

  vpc_id                  = aws_vpc.main.id
  cidr_block               = var.public_subnet_cidrs[count.index]
  availability_zone        = var.availability_zones[count.index]
  map_public_ip_on_launch  = true # 이 서브넷에서 시작하는 리소스는 자동으로 퍼블릭 IP 부여

  tags = {
    Name = "${var.project_name}-public-${var.availability_zones[count.index]}"
  }
}

# ---------------------------------------------
# Private Subnet (ECS Task, DB, Redis가 위치할 곳, 외부에서 직접 접근 불가)
# ---------------------------------------------
resource "aws_subnet" "private" {
  count = length(var.private_subnet_cidrs)

  vpc_id            = aws_vpc.main.id
  cidr_block        = var.private_subnet_cidrs[count.index]
  availability_zone = var.availability_zones[count.index]

  tags = {
    Name = "${var.project_name}-private-${var.availability_zones[count.index]}"
  }
}

# ---------------------------------------------
# Internet Gateway (VPC가 인터넷과 통신하기 위한 관문)
# ---------------------------------------------
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "${var.project_name}-igw"
  }
}

# ---------------------------------------------
# Public Route Table: 0.0.0.0/0(모든 외부 트래픽) 요청을 IGW로 보냄
# ---------------------------------------------
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = {
    Name = "${var.project_name}-public-rt"
  }
}

resource "aws_route_table_association" "public" {
  count = length(aws_subnet.public)

  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

# ---------------------------------------------
# Private Route Table
# ---------------------------------------------
# 참고: NAT Gateway는 아직 연결하지 않음 (시간당 + 데이터 전송 과금 발생)
# ECS 단계에서 이미지를 ECR로 옮기고, ECR/CloudWatch용 VPC Endpoint를 붙이는 방식으로
# NAT Gateway 없이 아웃바운드 인터넷 접근을 대체할 계획 (비용 최적화)
resource "aws_route_table" "private" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "${var.project_name}-private-rt"
  }
}

resource "aws_route_table_association" "private" {
  count = length(aws_subnet.private)

  subnet_id      = aws_subnet.private[count.index].id
  route_table_id = aws_route_table.private.id
}

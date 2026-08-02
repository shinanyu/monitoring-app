terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.aws_region

  # aws configure로 이미 인증 설정을 해뒀기 때문에
  # access_key/secret_key를 여기 직접 적지 않아도 됨 (보안상 절대 하드코딩 금지)
}

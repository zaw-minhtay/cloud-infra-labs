terraform {
  required_version = ">= 1.9, < 2.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "= 6.40.0"
    }
  }
}
variable "accounts" {
  type = object({ network = string, dev = string, prod = string })
  validation {
    condition     = length(distinct(values(var.accounts))) == 3 && alltrue([for id in values(var.accounts) : can(regex("^[0-9]{12}$", id))])
    error_message = "Use three distinct 12-digit sandbox account IDs."
  }
}
variable "az_ids" {
  type = set(string)
  validation {
    condition     = length(var.az_ids) == 2 && alltrue([for az in var.az_ids : startswith(az, "apne1-az")])
    error_message = "Select two distinct Tokyo AZ IDs available in all accounts."
  }
}
provider "aws" {
  region              = "ap-northeast-1"
  profile             = "lab05-network"
  allowed_account_ids = [var.accounts.network]
  default_tags {
    tags = { Lab = "architecture-05" }
  }
}
provider "aws" {
  alias               = "dev"
  region              = "ap-northeast-1"
  profile             = "lab05-dev"
  allowed_account_ids = [var.accounts.dev]
  default_tags {
    tags = { Lab = "architecture-05" }
  }
}
provider "aws" {
  alias               = "prod"
  region              = "ap-northeast-1"
  profile             = "lab05-prod"
  allowed_account_ids = [var.accounts.prod]
  default_tags {
    tags = { Lab = "architecture-05" }
  }
}

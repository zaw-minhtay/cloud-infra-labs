variable "name" { type = string }
variable "cidr" { type = string }
variable "az_ids" { type = set(string) }
variable "gateway" { type = string }

resource "aws_vpc" "this" {
  cidr_block           = var.cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = "lab05-${var.name}" }
}
resource "aws_subnet" "service" {
  for_each                = var.az_ids
  vpc_id                  = aws_vpc.this.id
  availability_zone_id    = each.key
  cidr_block              = cidrsubnet(var.cidr, 8, index(sort(tolist(var.az_ids)), each.key) + 1)
  map_public_ip_on_launch = false
  tags                    = { Name = "lab05-${var.name}-private-${each.key}" }
}
resource "aws_subnet" "transit" {
  for_each             = var.az_ids
  vpc_id               = aws_vpc.this.id
  availability_zone_id = each.key
  cidr_block           = cidrsubnet(var.cidr, 12, index(sort(tolist(var.az_ids)), each.key) + 160)
  tags                 = { Name = "lab05-${var.name}-tgw-${each.key}" }
}
resource "aws_ec2_transit_gateway_vpc_attachment" "this" {
  transit_gateway_id                              = var.gateway
  transit_gateway_default_route_table_association = false
  transit_gateway_default_route_table_propagation = false
  vpc_id                                          = aws_vpc.this.id
  subnet_ids                                      = [for s in aws_subnet.transit : s.id]
  tags                                            = { Name = "lab05-${var.name}" }
}
resource "aws_route_table" "private" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "lab05-${var.name}-private" }
}
resource "aws_route_table_association" "private" {
  for_each       = var.az_ids
  subnet_id      = aws_subnet.service[each.key].id
  route_table_id = aws_route_table.private.id
}
output "vpc" { value = aws_vpc.this.id }
output "subnets" { value = [for s in aws_subnet.service : s.id] }
output "attachment" { value = aws_ec2_transit_gateway_vpc_attachment.this.id }
output "rt" { value = aws_route_table.private.id }
terraform {
  required_providers {
    aws = { source = "hashicorp/aws" }
  }
}

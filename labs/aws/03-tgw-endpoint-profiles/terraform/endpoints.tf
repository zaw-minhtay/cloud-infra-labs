variable "enable_logs" {
  type        = bool
  default     = false
  description = "Add CloudWatch Logs as a second private DNS and endpoint example."
}
locals {
  services = var.enable_logs ? toset(["sts", "logs"]) : toset(["sts"])
}
resource "aws_security_group" "endpoint" {
  vpc_id      = module.shared.vpc
  name_prefix = "lab05-endpoints-"
  description = "Private API connections from lab workload subnets"
}
resource "aws_vpc_security_group_ingress_rule" "https" {
  for_each          = toset(["10.10.1.0/24", "10.10.2.0/24", "10.30.1.0/24", "10.30.2.0/24"])
  security_group_id = aws_security_group.endpoint.id
  cidr_ipv4         = each.key
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}
resource "aws_vpc_endpoint" "service" {
  for_each            = local.services
  vpc_id              = module.shared.vpc
  service_name        = "com.amazonaws.ap-northeast-1.${each.key}"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = module.shared.subnets
  security_group_ids  = [aws_security_group.endpoint.id]
  private_dns_enabled = true
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = "*"
      Action    = each.key == "sts" ? "sts:GetCallerIdentity" : "logs:DescribeLogGroups"
      Resource  = "*"
      Condition = { StringEquals = { "aws:PrincipalAccount" = [var.accounts.dev, var.accounts.prod] } }
    }]
  })
  tags = { Name = "lab05-${each.key}" }
}
resource "aws_route53profiles_resource_association" "service" {
  for_each     = local.services
  name         = "lab05-${each.key}"
  profile_id   = aws_route53profiles_profile.dns.id
  resource_arn = aws_vpc_endpoint.service[each.key].arn
}
output "inspection" {
  value = {
    profile_id      = aws_route53profiles_profile.dns.id
    transit_gateway = aws_ec2_transit_gateway.hub.id
    endpoints       = { for k, v in aws_vpc_endpoint.service : k => v.network_interface_ids }
    dev_subnets     = module.dev.subnets
    prod_subnets    = module.prod.subnets
    transit_tables  = { for k, v in aws_ec2_transit_gateway_route_table.rt : k => v.id }
  }
}

locals {
  spokes            = { dev = "10.10.0.0/16", prod = "10.30.0.0/16" }
  cidrs             = merge(local.spokes, { shared = "10.100.0.0/16" })
  endpoint_networks = toset(["10.100.1.0/24", "10.100.2.0/24"])
  attachments       = { dev = module.dev.attachment, prod = module.prod.attachment }
}
resource "aws_ec2_transit_gateway" "hub" {
  auto_accept_shared_attachments  = "disable"
  default_route_table_association = "disable"
  default_route_table_propagation = "disable"
  tags                            = { Name = "lab05" }
}
resource "aws_route53profiles_profile" "dns" {
  name = "lab05-shared-services"
}
resource "aws_ram_resource_share" "network" {
  name                      = "lab05-network"
  allow_external_principals = false
}
resource "aws_ram_resource_association" "resources" {
  for_each           = { gateway = aws_ec2_transit_gateway.hub.arn, dns = aws_route53profiles_profile.dns.arn }
  resource_share_arn = aws_ram_resource_share.network.arn
  resource_arn       = each.value
}
resource "aws_ram_principal_association" "consumers" {
  for_each           = local.spokes
  principal          = var.accounts[each.key]
  resource_share_arn = aws_ram_resource_share.network.arn
  depends_on         = [aws_ram_resource_association.resources]
}
resource "aws_ec2_transit_gateway_vpc_attachment_accepter" "spoke" {
  for_each                                        = local.attachments
  transit_gateway_attachment_id                   = each.value
  transit_gateway_default_route_table_association = false
  transit_gateway_default_route_table_propagation = false
}
resource "aws_ec2_transit_gateway_route_table" "rt" {
  for_each           = toset(["spokes", "return"])
  transit_gateway_id = aws_ec2_transit_gateway.hub.id
  tags               = { Name = "lab05-${each.key}" }
}
resource "aws_ec2_transit_gateway_route_table_association" "spoke" {
  for_each                       = local.attachments
  transit_gateway_attachment_id  = aws_ec2_transit_gateway_vpc_attachment_accepter.spoke[each.key].id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.rt["spokes"].id
}
resource "aws_ec2_transit_gateway_route_table_association" "shared" {
  transit_gateway_attachment_id  = module.shared.attachment
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.rt["return"].id
}
resource "aws_ec2_transit_gateway_route" "forward" {
  for_each                       = local.endpoint_networks
  destination_cidr_block         = each.key
  transit_gateway_attachment_id  = module.shared.attachment
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.rt["spokes"].id
}
resource "aws_ec2_transit_gateway_route" "reverse" {
  for_each                       = local.spokes
  destination_cidr_block         = each.value
  transit_gateway_attachment_id  = aws_ec2_transit_gateway_vpc_attachment_accepter.spoke[each.key].id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.rt["return"].id
}
resource "aws_route" "reverse" {
  for_each               = local.spokes
  route_table_id         = module.shared.rt
  destination_cidr_block = each.value
  transit_gateway_id     = aws_ec2_transit_gateway.hub.id
  depends_on             = [aws_ec2_transit_gateway_route_table_association.shared]
}
module "shared" {
  source  = "./modules/vpc"
  name    = "shared"
  cidr    = local.cidrs.shared
  az_ids  = var.az_ids
  gateway = aws_ec2_transit_gateway.hub.id
}
module "dev" {
  providers  = { aws = aws.dev }
  depends_on = [aws_ram_principal_association.consumers]
  source     = "./modules/vpc"
  name       = "dev"
  cidr       = local.cidrs.dev
  az_ids     = var.az_ids
  gateway    = aws_ec2_transit_gateway.hub.id
}
module "prod" {
  providers  = { aws = aws.prod }
  depends_on = [aws_ram_principal_association.consumers]
  source     = "./modules/vpc"
  name       = "prod"
  cidr       = local.cidrs.prod
  az_ids     = var.az_ids
  gateway    = aws_ec2_transit_gateway.hub.id
}
resource "aws_route" "dev" {
  provider               = aws.dev
  for_each               = local.endpoint_networks
  route_table_id         = module.dev.rt
  destination_cidr_block = each.key
  transit_gateway_id     = aws_ec2_transit_gateway.hub.id
  depends_on             = [aws_ec2_transit_gateway_route_table_association.spoke]
}
resource "aws_route53profiles_association" "dev" {
  provider    = aws.dev
  name        = "lab05-dev"
  profile_id  = aws_route53profiles_profile.dns.id
  resource_id = module.dev.vpc
  depends_on  = [aws_route53profiles_resource_association.service, aws_ram_principal_association.consumers]
}
resource "aws_route" "prod" {
  provider               = aws.prod
  for_each               = local.endpoint_networks
  route_table_id         = module.prod.rt
  destination_cidr_block = each.key
  transit_gateway_id     = aws_ec2_transit_gateway.hub.id
  depends_on             = [aws_ec2_transit_gateway_route_table_association.spoke]
}
resource "aws_route53profiles_association" "prod" {
  provider    = aws.prod
  name        = "lab05-prod"
  profile_id  = aws_route53profiles_profile.dns.id
  resource_id = module.prod.vpc
  depends_on  = [aws_route53profiles_resource_association.service, aws_ram_principal_association.consumers]
}

# Architecture 05 — Shared AWS endpoints with Transit Gateway and Route 53 Profiles

**Proposed design** · [AWS Lab 03](../../labs/aws/03-tgw-endpoint-profiles/README.md) · [Edit in draw.io](diagram.drawio)

## Problem statement

A network team supports separate Dev and Production accounts. Both need regional AWS APIs from isolated subnets. Every new account currently requires peering changes and repeated DNS associations for each service. The team wants a predictable onboarding process that keeps workload traffic separated.

## Requirements

- Use three sandbox accounts in Tokyo, two physical Availability Zones and no internet egress from workload subnets.
- Resolve the regional STS name privately in both workload accounts without custom zones, hard-coded endpoint URLs or Resolver forwarding.
- Limit workload transit to the two shared endpoint subnets. Never advertise one application network to the other.
- Verify a signed request from each account. Add CloudWatch Logs without changing consumer routes or creating another Profile.

## Diagram

![Two isolated workload accounts reach shared interface endpoints through Transit Gateway and share DNS through a Route 53 Profile](diagram.png)

Purple shows the network path. Blue shows DNS associations. The network team shares both resources through AWS RAM. EC2 probes are temporary console resources.

## Components and environment

| Account | VPC | Private subnets | Responsibility |
|---|---|---|---|
| Network | 10.100.0.0/16 | 10.100.1.0/24 and 10.100.2.0/24 | TGW, routing, RAM, Profile and endpoint ENIs |
| Dev | 10.10.0.0/16 | 10.10.1.0/24 and 10.10.2.0/24 | Workload VPC, attachment and Profile association |
| Production | 10.30.0.0/16 | 10.30.1.0/24 and 10.30.2.0/24 | Separate workload and account identity |

Each VPC also reserves its own x.x.10.0/28 and x.x.10.16/28 subnets for transit attachments. These use the main table's local route. The two AZ IDs must match across accounts.

## Request and data flow

1. The Dev probe asks its VPC Resolver for `sts.ap-northeast-1.amazonaws.com`. The shared Profile extends endpoint-managed private DNS into Dev. The resolver returns endpoint addresses in Network.
2. The private subnet table sends both endpoint /24s to TGW. The Dev attachment uses the **spokes** transit table. Its only routes target those /24s through the Shared attachment.
3. The endpoint security group admits HTTPS from the workload subnet. PrivateLink delivers the signed request to STS. GetCallerIdentity returns the caller's account ID.
4. The endpoint subnet table sends replies to TGW. The Shared attachment uses a separate **return** table with Dev and Production /16 routes to their respective attachments.

| Ingress attachment | Transit table | Allowed destinations |
|---|---|---|
| Dev or Production | spokes | 10.100.1.0/24 and 10.100.2.0/24 via Shared |
| Shared | return | 10.10.0.0/16 via Dev and 10.30.0.0/16 via Production |

## Key decisions and trade-offs

- [Architecture 04](../04-centralized-vpc-endpoints/README.md) uses peering and service-specific zones. It costs less for a small, stable environment. Here the fixed Profile fee buys simpler DNS onboarding. Each new VPC still needs a network attachment, routes and authorization.
- Associate supported endpoints directly with the Profile. No customer-managed hosted zone is created. A consumer needs connectivity as well as DNS.
- Start with STS. Enable Logs only for the extension. Check each additional service's DNS names, endpoint policy support and AZ availability. Keep S3 and DynamoDB gateway endpoints local if later required. Neither is needed by these probes.

## Security

The RAM share targets only the two sandbox account IDs within one organization. TGW automatic acceptance, default table association and propagation are disabled. Terraform accepts the two attachments by ID. The endpoint group allows port 443 from the four workload /24s. Endpoint policies scope requests to the two accounts and the single action for each service. IAM still governs the caller. Getting caller identity tests connectivity and identity, not permission to read application data.

## Scaling and reliability

A regional endpoint has an interface in each selected AZ. Use clients with retries and test both IPs. Multi-AZ placement does not protect against a bad shared policy or route. Before onboarding a service, review quotas and free addresses. Roll out first in a separate sandbox Profile if consumers cannot tolerate a simultaneous change.

## Cost estimate

USD for one Tokyo deployment. The base assumes the organization has no existing Profile usage in this Region. The lab uses two VPC associations in the first 100. Verify rates before deploying.

| Fixed item | USD/hour | 2 hours | 730 hours |
|---|---:|---:|---:|
| Route 53 Profiles | 0.750 | 1.50 | 547.50 |
| 3 TGW VPC attachments × 0.070 | 0.210 | 0.42 | 153.30 |
| STS endpoint in 2 AZs × 0.014 | 0.028 | 0.056 | 20.44 |
| **Base network** | **0.988** | **1.98** | **721.24** |
| Optional Logs, additional | 0.028 | 0.056 | 20.44 |

Allow extra for partial billing hours, tax, EC2, EBS and traffic. Example probe allowance for two hours is roughly $0.06 using two instances at an assumed $0.014/hour plus 16 GiB gp3 at $0.10/GiB-month. Budget $0.02/GB for TGW processing and $0.01/GB for the first PrivateLink processing tier where applicable. With an existing Profile in the same owner account and Region, check the aggregate association count before estimating incremental charges.

## What I'd improve next

Split the single lab state into separately controlled network and workload pipelines. Add route regression tests and alert on changes to Profile associations, ingress rules and transit routes.

## Official references

- [AWS direct endpoint and Profile integration](https://aws.amazon.com/blogs/networking-and-content-delivery/streamlining-multi-vpc-dns-management-with-amazon-route-53-profiles-and-interface-vpc-endpoint-integration/)
- [TGW VPC attachments and AZ routing](https://docs.aws.amazon.com/vpc/latest/tgw/tgw-vpc-attachments.html) · [Network segmentation](https://aws.github.io/aws-networking-best-practices/connectivity/within-aws/)
- [Route 53 pricing](https://aws.amazon.com/route53/pricing/) · [TGW pricing](https://aws.amazon.com/transit-gateway/pricing/) · [PrivateLink pricing](https://aws.amazon.com/privatelink/pricing/) · [Tokyo AmazonVPC price list](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonVPC/current/ap-northeast-1/index.json)

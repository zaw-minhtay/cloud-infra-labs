# Architecture 04 — Centralized VPC endpoints with cross-account peering

**Status** Proposed design, not deployed. • [Editable diagram](diagram.drawio) • [AWS Lab 02](../../labs/aws/02-centralized-vpc-endpoints/README.md)

## Problem statement

Dev, Staging and Production need to call AWS APIs without internet access. Creating the same interface endpoints in each VPC triples the fixed endpoint cost and gives the network team three sets of policies to maintain.

## Requirements

- Use two AWS accounts in Tokyo (`ap-northeast-1`). Keep Dev, Staging and Production isolated within the application account.
- Resolve standard regional API names privately. Permit HTTPS to approved endpoint interfaces and local S3 access without an internet gateway, NAT or default route.
- Place each shared endpoint in two Availability Zones. A request must still be possible through the surviving IP when one endpoint interface is unreachable.

## Diagram

![Three isolated application VPCs peer directly with a two-AZ endpoint VPC in the network account](diagram.png)

Dashed blue lines show DNS associations. Purple lines show connectivity. DNS queries use each workload's local VPC Resolver. Only the API connection crosses the peer.

## Components

| Owner | Resource | Responsibility |
|---|---|---|
| Application account | Three private EC2 probes | Exercise the same regional API names in each environment |
| Application account | One S3 gateway endpoint per VPC | Route regional S3 traffic, including ECR image layers, locally |
| Both accounts | Three direct VPC peers | Each workload has its own connection to the network VPC |
| Network account | Six interface endpoints | ECR API, ECR registry, STS, Secrets Manager, CloudWatch Logs and SSM API |
| Network account | Route 53 private hosted zones | Publish custom aliases and authorize workload VPC associations |

## Environment

| VPC | VPC CIDR | Private subnet(s) | Peer label |
|---|---|---|---|
| Dev | 10.10.0.0/16 | 10.10.1.0/24 | pcx-dev-shared |
| Staging | 10.20.0.0/16 | 10.20.1.0/24 | pcx-stg-shared |
| Production | 10.30.0.0/16 | 10.30.1.0/24 | pcx-prod-shared |
| Shared | 10.100.0.0/16 | 10.100.1.0/24 and 10.100.2.0/24 | All three |

Each workload routes only the two endpoint subnets through its peer. Both endpoint subnet route tables return traffic to each workload subnet through its corresponding peer. The labels above stand for actual peering IDs.

## Private DNS design

The [AWS peering walkthrough](https://aws.amazon.com/blogs/networking-and-content-delivery/centralize-access-using-vpc-interface-endpoints/) uses SQS. We apply its service-specific zone pattern to six DNS names in Tokyo. Six zones are a lab choice, not a PrivateLink requirement. Each application VPC is associated with all six custom zones. Shared is associated with five custom zones. For the registry, Shared uses endpoint-managed DNS as required by the [ECR guide](https://docs.aws.amazon.com/AmazonECR/latest/userguide/vpc-endpoints.html). The custom registry wildcard for the application VPCs is a proposed lab extension.

## Request / data flow

1. A Dev workload queries `sts.ap-northeast-1.amazonaws.com`. Its associated private zone returns the private addresses of the shared STS endpoint.
2. The workload connects to one address on TCP 443 via the Dev peer. The endpoint security group checks the original source address.
3. PrivateLink delivers the request to regional STS. The caller retains its application-account identity. The response follows the Dev return route.
4. For an ECR pull, authentication and registry requests use the two shared ECR endpoints. Layer downloads take the workload's local S3 gateway route.

## Key decisions and trade-offs

| Decision | Benefit | Cost or limitation |
|---|---|---|
| Direct peering | Three connections and no transit hub | Each new VPC needs routes, DNS associations and security rules. CIDRs must not overlap across a peer. |
| Custom private zones | Existing regional service names work across accounts | Maintain aliases for each service. For ECR registry, keep managed DNS in Shared and publish the wildcard in a workload-only zone. |
| Centralized interfaces | 12 endpoint AZ placements instead of 36 | Shared policy or DNS errors affect all three environments. Cross-AZ charges can apply. |
| Local S3 gateways | No hourly gateway endpoint charge | Each workload owns its S3 routing and policy. Gateway endpoints cannot be shared through peering. |

## Security

Allow only approved workload sources on HTTPS. Scope application roles to their own resources and restrict endpoint policies where supported. A shared endpoint ID alone cannot distinguish Dev from Production. Use role and resource policies for that boundary. Keep test instances private and prohibit east-west routes. The SSM endpoint covers API calls only. Session Manager needs additional messaging connectivity.

## Scaling and reliability

Six endpoints each create one interface per selected AZ. Reserve addresses before adding services. Use regional aliases and clients that retry other resolved IPs. DNS alone does not guarantee immediate recovery. Monitor rejected connections in VPC Flow Logs and review supported API events in CloudTrail.

## Cost estimate

Illustrative Tokyo budget in USD, using **assumed** rates. Check the linked pricing pages before deploying. Assume 730 hours per month, six private zones, three Linux probes and three 8 GiB gp3 volumes.

| Item | Calculation | 2 hours | 730 hours |
|---|---|---:|---:|
| Endpoint interfaces | 12 × $0.014/hour | $0.34 | $122.64 |
| Private zones | 6 × $0.50/month, conservatively budget a full month | $3.00 | $3.00 |
| EC2 | 3 × $0.014/hour | $0.08 | $30.66 |
| EBS | 24 GiB × $0.10/month | $0.01 | $2.40 |
| **Estimated total** | Before traffic and tax | **$3.43** | **$158.70** |

Route 53 waives the hosted-zone fee when a zone is deleted within 12 hours. With that waiver the two-hour example is about $0.43. Add endpoint data processing, applicable cross-AZ transfer, service requests and optional logging. Distributed interfaces alone would cost $367.92/month at the same assumed rate.

## What I'd improve next

Test per-AZ failure recovery and compare Route 53 Profiles with manual associations as the VPC count grows.

## AWS references

[Centralized endpoints and peering](https://aws.amazon.com/blogs/networking-and-content-delivery/centralize-access-using-vpc-interface-endpoints/) · [ECR endpoints](https://docs.aws.amazon.com/AmazonECR/latest/userguide/vpc-endpoints.html) · [PrivateLink pricing](https://aws.amazon.com/privatelink/pricing/) · [Route 53 pricing](https://aws.amazon.com/route53/pricing/) · [EC2 pricing](https://aws.amazon.com/ec2/pricing/on-demand/) · [EBS pricing](https://aws.amazon.com/ebs/pricing/)

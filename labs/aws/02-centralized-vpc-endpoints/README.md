# Lab 02 — Centralized VPC endpoints with cross-account peering

**Status** Written, not yet run on AWS. All checks below are expected outcomes.

[Architecture 04](../../../architectures/04-centralized-vpc-endpoints/README.md) · [Build, verify and clean up](SETUP.md)

## Goal

Prove that an EC2 instance without internet access can call regional STS through a different account's endpoint while retaining its application-account identity. Then repeat in Staging and Production.

## Architecture

![Application and network account boundaries, peering and private DNS](../../../architectures/04-centralized-vpc-endpoints/diagram.png)

## What you'll practise

1. Create isolated subnets and cross-account peering with explicit return routes.
2. Publish a network-owned endpoint through a private zone associated with another account.
3. Validate DNS, connectivity and identity separately. Remove a Dev route and check that Staging still works.
4. Expand the working pattern to six services and compare local S3 access with centralized HTTPS traffic.

## Tools and services

Use the VPC, Route 53, IAM and EC2 consoles plus AWS CLI v2 for cross-account DNS. The probe uses Amazon Linux 2023 user data, so it needs no SSH, public IP, package download or Session Manager connection.

## Files in this lab

- [SETUP.md](SETUP.md) contains the build sequence, probe, failure exercise and cleanup.
- The architecture folder holds the [PNG](../../../architectures/04-centralized-vpc-endpoints/diagram.png) and [editable source](../../../architectures/04-centralized-vpc-endpoints/diagram.drawio).

## Validation checklist

| Check | Pass condition |
|---|---|
| DNS | Regional STS resolves to the two addresses listed on the network account's endpoint |
| Identity | STS returns the application account ID from each VPC |
| Isolation | No internet default route or route to another application subnet. Public HTTPS fails. |
| Failure containment | Dev loses STS access when both endpoint routes are removed. Staging still succeeds. |
| Recovery | Restoring Dev routes restores STS access without a DNS change |

## Cost

Budget about $3.43 for two hours at the illustrative rates in the [cost breakdown](../../../architectures/04-centralized-vpc-endpoints/README.md#cost-estimate), before traffic, taxes or waivers. Start with STS only and [clean up](SETUP.md#part-4-clean-up) when done.

## Troubleshooting and follow-up

No live results yet. Use the [diagnostic table](SETUP.md#troubleshooting) to isolate failures. Record observed IPs, timing and recovery during the first run. Redact account IDs and resource identifiers before publishing evidence.

## References

[AWS peering routing](https://docs.aws.amazon.com/vpc/latest/peering/vpc-peering-routing.html) · [Cross-account DNS associations](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/hosted-zone-private-associate-vpcs-different-accounts.html)

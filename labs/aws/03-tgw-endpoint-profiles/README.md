# Lab 03 — Shared AWS endpoints with Transit Gateway and Route 53 Profiles

**Advanced** · [Console and Terraform steps](SETUP.md) · [Architecture 05](../../../architectures/05-tgw-endpoint-profiles/README.md)

> Proposed exercise. No AWS deployment or measured results yet. Use three sandbox accounts. The network alone costs about $0.99/hour until removed.

## Goal

Use a single STS interface endpoint from two isolated AWS accounts. Show that both clients get private IPs and retain separate identities. Remove a transit route to see where DNS succeeds but HTTPS fails.

## Architecture

![Separation of DNS sharing and transit routing](../../../architectures/05-tgw-endpoint-profiles/diagram.png)

## What you'll practise

1. Share a transit gateway and one DNS Profile across accounts.
2. Inspect two transit routing tables and test the absence of a Dev-to-Production path.
3. Compare the endpoint network interfaces with DNS results from private EC2 probes.
4. Add an optional second endpoint through Terraform and verify its name in both workloads.

## Tools and services

Terraform 1.9+ with the locked AWS provider, AWS CLI v2, the AWS console and three short-lived credential profiles. No custom hosted zones, NAT gateways, SSH or Kubernetes.

## Files in this lab

| File | Purpose |
|---|---|
| [SETUP.md](SETUP.md) | Prerequisites, rollout, recovery and cleanup |
| [providers.tf](terraform/providers.tf) | Account guards and provider aliases |
| [main.tf](terraform/main.tf) | RAM, TGW, isolated routes and consumer associations |
| [VPC module](terraform/modules/vpc/main.tf) | Two private and two transit subnets per VPC |
| [endpoints.tf](terraform/endpoints.tf) | Security rules, policy, Profile associations and output IDs |
| [probe.sh](probe.sh) | First-boot EC2 checks in each account |

## Cost and cleanup

[Cost model](../../../architectures/05-tgw-endpoint-profiles/README.md#cost-estimate) · [Teardown](SETUP.md#clean-up). Budget about $2.04 for two hours with two temporary probes before variable charges. Terraform does not own the console probes. Remove them before destroying the network.

## Troubleshooting and future work

Use the [diagnostic checks](SETUP.md#troubleshooting) before changing permissions. Record actual results after the first run. Compare the fixed DNS cost with the number of associations saved when adding a third workload account.

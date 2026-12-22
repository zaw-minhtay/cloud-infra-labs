# Lab 02 — Centralized VPC endpoints with cross-account peering

[Start the console walkthrough](SETUP.md) · [Architecture 04](../../../architectures/04-centralized-vpc-endpoints/README.md)

> **Status** Written for two sandbox accounts in Tokyo. No live AWS run yet. The checks describe expected results.

## Goal

Call regional AWS STS from a private EC2 instance in Dev, Staging and Production with no internet gateway, NAT or default route. Prove that a failed peering route can break HTTPS while DNS continues to work.

## Architecture

![Three isolated VPCs use a shared two-AZ endpoint VPC across account boundaries](../../../architectures/04-centralized-vpc-endpoints/diagram.png)

The application account owns the instances and local S3 gateway endpoints. The network account owns six interface endpoints and six service-specific private hosted zones for this design. The application VPCs have no routes to one another.

## What you'll practise

| Milestone | Evidence to collect |
|---|---|
| Peer the accounts | Three active peers and the correct return routes |
| Test the endpoint before adding a zone | A signed call using the regional endpoint-specific URL returns the application account ID |
| Share the STS name | Two private addresses matching the STS endpoint interfaces |
| Verify identity | All three probes return the application account ID |
| Isolate a failure | Dev loses HTTPS while Staging succeeds. Dev recovers after route restoration. |
| Complete the diagram | Six services resolve privately and each S3 prefix list targets a local gateway endpoint |

## Tools and services

Use the AWS Management Console and its built-in CloudShell. The shell handles cross-account Route 53 operations unavailable in the Route 53 console. EC2 user data runs the tests. No local CLI, Terraform, SSH key or inbound access is required.

## Files in this lab

- [SETUP.md](SETUP.md) walks through the console fields, verification, failure test and teardown.
- [Probe user data](probe.sh) is the exact script to paste into the EC2 launch wizard. [Open the script](probe.sh) and use **Copy raw file**.
- [Editable architecture diagram](../../../architectures/04-centralized-vpc-endpoints/diagram.drawio)

## Cost

At the [illustrative Tokyo rates](../../../architectures/04-centralized-vpc-endpoints/README.md#cost-estimate), a two-hour full build costs about **$3.43** before data, tax and waivers, or about **$0.43** if all six hosted zones qualify for the under-12-hour waiver. Extra test launches add compute and storage. Check current prices first. Stopping EC2 leaves interface endpoints billable.

## Troubleshooting and follow-up

See [diagnostics](SETUP.md#troubleshooting). Record observed results after running. Remove identifying account details from shared screenshots. A useful follow-up is to test a real ECR image pull with a scoped role and a preloaded image.

## References

[AWS centralized endpoints](https://aws.amazon.com/blogs/networking-and-content-delivery/centralize-access-using-vpc-interface-endpoints/) · [Private zone sharing](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/hosted-zone-private-associate-vpcs-different-accounts.html) · [AWS PrivateLink pricing](https://aws.amazon.com/privatelink/pricing/)

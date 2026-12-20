# Step-by-step guide — Lab 02 Centralized VPC endpoints

[Lab overview](README.md) · [Address plan and diagram](../../../architectures/04-centralized-vpc-endpoints/README.md#environment)

## Part 1. Prepare your environment

Use two sandbox accounts and the Tokyo Region. The Production label is a simulation. Use CLI v2 profiles named `app` and `network` on your workstation. Verify that these return **different** IDs.

```bash
export AWS_DEFAULT_REGION=ap-northeast-1
aws sts get-caller-identity --profile app --query Account --output text
aws sts get-caller-identity --profile network --query Account --output text
```

You need permissions to create VPC resources and private zones in the relevant accounts, accept peering, authorize and associate zones, and launch an instance with an EC2 role. Tag lab resources `Lab=centralized-vpce-02` and keep a list of created IDs.

## Part 2. Build and deploy

### 1. Create the private networks

In **VPC → Your VPCs → Create VPC**, choose **VPC only** for each entry in the [address plan](../../../architectures/04-centralized-vpc-endpoints/README.md#environment). Enable DNS resolution and DNS hostnames, use AmazonProvidedDNS, and create the listed IPv4 subnets. Select two distinct Tokyo AZs for the network subnets. Disable automatic public IP assignment. Leave the default network ACLs in place for this lab.

Associate one dedicated route table with each workload subnet and one shared table with both endpoint subnets. Keep local routes. Do not attach internet gateways, NAT gateways, IPv6 ranges or default routes.

### 2. Establish the peers

In the application account, use **VPC → Peering connections → Create peering connection** once per workload. Select that workload as requester and enter the network account ID and shared VPC ID as accepter. Accept all three requests in the network account. Wait for Active status.

| Route table | Destination | Target |
|---|---|---|
| Each workload | 10.100.1.0/24 and 10.100.2.0/24 as separate routes | Its own peer |
| Shared | 10.10.1.0/24 | Dev peer |
| Shared | 10.20.1.0/24 | Staging peer |
| Shared | 10.30.1.0/24 | Production peer |

### 3. Create the first endpoint

In the network account create a security group allowing inbound TCP 443 from the three workload subnet CIDRs only. In **VPC → Endpoints → Create endpoint**, select AWS services, `com.amazonaws.ap-northeast-1.sts`, Interface, the shared VPC, both endpoint subnets, IPv4 and that group. Disable **Enable DNS name** because you will own the private zone. Wait for Available.

Record both endpoint ENI IPs and the **regional** endpoint DNS name and hosted zone ID from the endpoint's DNS entries. Avoid the AZ-specific names.

### 4. Publish the private name

In the network account create a Route 53 **private** hosted zone for `sts.ap-northeast-1.amazonaws.com` initially associated with the shared VPC. Create an A alias at the zone apex targeting the regional STS interface endpoint. Select the endpoint in the console or use its regional DNS name and alias target zone ID.

Use the **private hosted zone ID** below, distinct from the alias target zone ID. Replace the four example values. Run from the workstation in Bash. Confirm each association succeeds before deleting its authorization.

```bash
set -e
ZONE=Z_REPLACE_ME
for VPC in vpc-DEV vpc-STG vpc-PROD; do
  SPEC="VPCRegion=ap-northeast-1,VPCId=$VPC"
  aws route53 create-vpc-association-authorization --profile network \
    --hosted-zone-id "$ZONE" --vpc "$SPEC"
  aws route53 associate-vpc-with-hosted-zone --profile app \
    --hosted-zone-id "$ZONE" --vpc "$SPEC"
  aws route53 delete-vpc-association-authorization --profile network \
    --hosted-zone-id "$ZONE" --vpc "$SPEC"
done
```

Deleting the authorization leaves the association intact. Check the zone's associated VPCs before testing.

### 5. Launch probes

Create an EC2-trusted role in the application account and attach it as an instance profile. No extra identity permission is needed for GetCallerIdentity. Create a probe security group in each workload VPC with no inbound rules. Remove default outbound access and allow TCP 443 to both endpoint subnet CIDRs.

Launch one Amazon Linux 2023 x86_64 t3.micro per workload with an 8 GiB gp3 root volume, delete on termination, IMDSv2 required, the profile, no public IP and no key pair. Paste this into **Advanced details → User data** before launch. It runs once on first boot.

```bash
#!/bin/bash
exec >/dev/console 2>&1
echo 'BEGIN endpoint probe'
host=sts.ap-northeast-1.amazonaws.com
getent ahostsv4 "$host" | awk '{print $1}' | sort -u
AWS_MAX_ATTEMPTS=2 aws sts get-caller-identity --region ap-northeast-1 \
  --endpoint-url "https://$host" --query Account --output text \
  --cli-connect-timeout 4 --cli-read-timeout 5
if curl -IsS --max-time 5 https://example.com >/dev/null; then
  echo 'FAIL public HTTPS reachable'
else
  echo 'Public HTTPS unavailable'
fi
echo 'END endpoint probe'
```

### 6. Extend to the full diagram

After STS passes, repeat steps 3–4 for the other five services. Prefix each suffix with `com.amazonaws.ap-northeast-1.`. Use an apex A alias unless indicated otherwise.

| Suffix | Private zone | Record |
|---|---|---|
| ecr.api | api.ecr.ap-northeast-1.amazonaws.com | Apex |
| ecr.dkr | dkr.ecr.ap-northeast-1.amazonaws.com | Wildcard A alias named `*` for account-specific registries |
| secretsmanager | secretsmanager.ap-northeast-1.amazonaws.com | Apex |
| logs | logs.ap-northeast-1.amazonaws.com | Apex |
| ssm | ssm.ap-northeast-1.amazonaws.com | Apex |

In each workload VPC create an S3 **Gateway** endpoint for Tokyo and associate the workload route table. Allow outbound HTTPS to the regional S3 managed prefix list on the probe group. Confirm the prefix-list route points to the local gateway endpoint. For ECR pulls allow the regional ECR layer bucket in the gateway policy. Scope workload permissions to the test resources before using other services. The STS probe alone does not validate image pulls or Session Manager.

## Part 3. Verify

1. In EC2 select each instance, then **Actions → Monitor and troubleshoot → Get system log**. Wait for the probe markers. Compare the IPs with the STS endpoint ENIs and the returned ID with the application account ID. The public request should fail.
2. Inspect route tables as well as the probe. A blocked request alone cannot distinguish a security group deny from a missing route. Confirm no peer routes between application VPCs and no internet default route.
3. In the sandbox only, record and remove both Dev routes to the endpoint subnets. Launch fresh Dev and Staging probes using the same settings. DNS should still resolve in both, but only Staging should reach STS.
4. Immediately restore both Dev routes through the Dev peer, even if the check fails. Repeat with a fresh Dev probe. Expect the original account ID. Terminate extra probes promptly.

## Part 4. Clean up

1. Terminate every lab probe, including replacements. Confirm root volumes were deleted. Remove the dedicated instance profile and role.
2. In the application account disassociate the three workload VPCs from each private zone using `aws route53 disassociate-vpc-from-hosted-zone --profile app --hosted-zone-id "$ZONE" --vpc "$SPEC"` for each zone and VPC pair. Keep the shared VPC associated until zone deletion.
3. In the network account remove custom alias records and delete the lab private zones. Delete any unused association authorizations.
4. Delete the interface endpoints and local S3 gateway endpoints. Wait for endpoint ENIs to disappear. Remove peering routes in both accounts and delete the peers.
5. Remove lab security groups, subnets, custom route tables and VPCs. Check both accounts for leftover endpoints, volumes, instances and private zones.

## Troubleshooting

| Symptom | Check first |
|---|---|
| Public STS addresses | Zone name, app VPC association, VPC DNS settings and regional hostname |
| Private IPs but timeout | Forward and return routes, endpoint group ingress and probe egress |
| Unable to locate credentials | Instance profile, trust policy and IMDS availability |
| ECR login succeeds but layers fail | Local S3 route, outbound prefix list and bucket permissions |
| No new probe output | User data runs on initial launch. Use a fresh instance for repeat tests. |

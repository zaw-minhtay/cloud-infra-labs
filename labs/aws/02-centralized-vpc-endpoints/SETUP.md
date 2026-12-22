# Step-by-step guide — Lab 02 Centralized VPC endpoints

[Overview](README.md) · [Build](#build) · [Verify](#verify) · [Full design](#full-design) · [Clean up](#clean-up)

> **Status** These steps have not been run end-to-end on AWS. Use empty sandbox accounts. Production is a lab label.

The [AWS walkthrough](https://aws.amazon.com/blogs/networking-and-content-delivery/centralize-access-using-vpc-interface-endpoints/) tests SQS first with an endpoint-specific URL, then with the standard service name. This lab uses STS in Tokyo for the same comparison. Steps 11–12 extend the example to our architecture. The six-zone layout and registry wildcard are lab choices.

## Prepare

Open two browser profiles. Sign in to the **Application** account in one and the **Network** account in the other. Set both to **Asia Pacific (Tokyo)**. Record the two account IDs from the top-right account menu. IAM and Route 53 have global consoles.

Use identities allowed to manage the lab VPCs, endpoints, peering, security groups, hosted zones, VPC associations and CloudShell. Application also needs EC2 launch permissions and permission to create and pass the lab role. Never attach these zones to existing production VPCs. A private zone changes name resolution for every workload in an associated VPC.

Use the name prefix `lab02-` and keep a list of IDs. Create the network first, then STS, then the other five endpoints. You can stop after step 10 and clean up for a lower-cost exercise.

## Build

### 1. Create four VPCs

In the account shown, open **VPC → Your VPCs → Create VPC**. Choose **VPC only**, enter the name and manually enter the IPv4 CIDR. Select **No IPv6 CIDR block**, default tenancy and **Create VPC**. Repeat for each row.

| Account | VPC name | IPv4 CIDR |
|---|---|---|
| Application | lab02-dev | 10.10.0.0/16 |
| Application | lab02-stg | 10.20.0.0/16 |
| Application | lab02-prod | 10.30.0.0/16 |
| Network | lab02-shared | 10.100.0.0/16 |

Select each VPC → **Actions → Edit VPC settings**. Enable **DNS resolution** and **DNS hostnames**. Save. Keep AmazonProvidedDNS and the default network ACL. Do not create an internet gateway, NAT gateway or default route.

### 2. Create five private subnets

Open **VPC → Subnets → Create subnet**. Select the VPC. Enter the subnet name, AZ and CIDR below. In Shared use **Add new subnet** for the second row. Choose **Create subnet**.

| VPC | Subnet name | AZ | IPv4 CIDR |
|---|---|---|---|
| Dev | lab02-dev-private | Any Tokyo AZ | 10.10.1.0/24 |
| Staging | lab02-stg-private | Any Tokyo AZ | 10.20.1.0/24 |
| Production | lab02-prod-private | Any Tokyo AZ | 10.30.1.0/24 |
| Shared | lab02-endpoints-a | First available Tokyo AZ | 10.100.1.0/24 |
| Shared | lab02-endpoints-c | Different Tokyo AZ | 10.100.2.0/24 |

For each subnet check **Actions → Edit subnet settings**. Keep automatic public IPv4 assignment off. Use AZ IDs if matching physical zones across accounts.

### 3. Associate route tables

In each account open **VPC → Route tables → Create route table**. Create one per VPC, named `lab02-rt-dev`, `lab02-rt-stg`, `lab02-rt-prod` or `lab02-rt-shared`. Select the matching VPC. Open the table → **Subnet associations → Edit subnet associations**. Select the matching private subnet, or both endpoint subnets for Shared. Save. Leave the local route intact.

### 4. Request and accept three peers

1. **Application** — Open **VPC → Peering connections → Create peering connection**. Name it `lab02-dev-shared`. Select Dev as requester.
2. Under accepter choose **Another account**, enter the Network account ID, select **This Region**, and paste the Shared VPC ID. Create the connection.
3. **Network** — Open **Peering connections**. Check the requester VPC and account ID. Choose **Actions → Accept request** and confirm.
4. Repeat for Staging and Production. Record each `pcx-...` ID in both sessions. Verify all three show **Active**. The peering DNS option is unnecessary for these custom private hosted zones.

### 5. Add routes in both directions

Open **VPC → Route tables**, select the named table, then **Routes → Edit routes → Add route**. Enter one destination per row. Select **Peering connection** and the actual peer ID. Save changes.

| Account | Table suffix | Destination(s) | Peer |
|---|---|---|---|
| Application | dev | 10.100.1.0/24 and 10.100.2.0/24 | Dev–Shared |
| Application | stg | 10.100.1.0/24 and 10.100.2.0/24 | Staging–Shared |
| Application | prod | 10.100.1.0/24 and 10.100.2.0/24 | Production–Shared |
| Network | shared | 10.10.1.0/24 | Dev–Shared |
| Network | shared | 10.20.1.0/24 | Staging–Shared |
| Network | shared | 10.30.1.0/24 | Production–Shared |

Check for nine active non-local routes across the four tables. No application table should point to another application VPC.

### 6. Create security groups

Open **VPC → Security groups → Create security group**. Enter the name, description and VPC. Use **Add rule** for each CIDR.

- **Network** — In Shared create `lab02-endpoints`. Allow inbound HTTPS (TCP 443) separately from `10.10.1.0/24`, `10.20.1.0/24` and `10.30.1.0/24`. Return traffic is stateful.
- **Application** — Create `lab02-probe-dev`, `lab02-probe-stg` and `lab02-probe-prod` in their own VPCs. Keep inbound empty. Remove the default all-traffic outbound rule. Add two outbound HTTPS rules targeting `10.100.1.0/24` and `10.100.2.0/24`.

### 7. Create the shared STS endpoint

**Network** — Open **VPC → Endpoints → Create endpoint**.

1. Enter `lab02-sts`. Choose **AWS services**. Filter for the exact service `com.amazonaws.ap-northeast-1.sts`, type **Interface**.
2. Select Shared. Under **Additional settings** clear **Enable DNS name**. Step 9 provides a custom private name.
3. Select both endpoint subnets, one per AZ, and IPv4. Select only `lab02-endpoints` as the security group.
4. For this isolated STS exercise choose **Custom** under Policy and paste the policy below. Create the endpoint. Wait for **Available**.
5. Open its **Subnets** or **Network interfaces** tab and record both private IPv4 addresses. Under **Details** identify the regional DNS name containing the endpoint ID but no AZ suffix.

```json
{
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": "*",
      "Action": "sts:GetCallerIdentity",
      "Resource": "*"
    }
  ]
}
```

This policy limits calls through this endpoint. The probe uses its own application-account role credentials.

### 8. Test the endpoint before creating the zone

**Application** — Open **IAM → Roles → Create role**. Select **AWS service → EC2** and the EC2 use case. Continue without attaching a permissions policy. Name the role `lab02-probe` and create it. The wizard creates an instance profile. [GetCallerIdentity](https://docs.aws.amazon.com/STS/latest/APIReference/API_GetCallerIdentity.html) requires signed credentials but no explicit permission.

Open **EC2 → Instances → Launch instances**. Launch one temporary Dev instance.

| Wizard field | Selection |
|---|---|
| Name | lab02-probe-dev |
| AMI | Amazon Linux 2023 standard, x86_64, with AWS CLI v2 |
| Instance type | t3.micro |
| Key pair | Proceed without a key pair |
| Network settings → Edit | Dev VPC, Dev private subnet, disable auto-assign public IP |
| Firewall | Select existing security group, lab02-probe-dev only |
| Storage | 8 GiB gp3, delete on termination |
| Advanced details | IAM instance profile lab02-probe, IMDSv2 required |
| User data | Paste the short script below as plain text. Replace the host with the regional DNS name copied in step 7, without https:// or a trailing dot. |

```bash
#!/bin/bash
exec > /dev/console 2>&1
host='REPLACE_WITH_REGIONAL_STS_VPCE_HOST'
getent ahostsv4 "$host" | awk '{print $1}' | sort -u
aws sts get-caller-identity --region ap-northeast-1 --endpoint-url "https://$host" \
  --query Account --output text --cli-connect-timeout 4 --cli-read-timeout 6
```

Choose **Launch instance**. Select the instance → **Actions → Monitor and troubleshoot → Get system log**. Look for the private IPs recorded in step 7 and the Application account ID. [PrivateLink endpoint DNS names](https://docs.aws.amazon.com/vpc/latest/privatelink/privatelink-access-aws-services.html) resolve to private addresses even outside the endpoint VPC. If this fails, check routes, security groups and the instance profile before changing DNS. Terminate this temporary instance after the check. Keep its role and security group.

### 9. Create and share the private DNS zone

**Network** — Go to **Route 53 → Hosted zones → Create hosted zone**. Enter `sts.ap-northeast-1.amazonaws.com`, choose **Private hosted zone**, select Tokyo and Shared, then create. Copy the new **hosted zone ID**.

Open the zone → **Create record**. Use simple routing, leave the name blank, select **A**, enable **Alias**, then **Alias to VPC endpoint**. Choose Tokyo and the regional STS endpoint from step 7. Leave target health evaluation off and save.

**[Cross-account exception](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/hosted-zone-private-associate-vpcs-different-accounts.html)** — AWS does not offer the direct authorization and association actions in the Route 53 console. Open the **CloudShell** terminal icon in each account. Use the default CloudShell environment, outside the lab VPCs. No local credentials or internet connection from EC2 are needed.

Paste this block in **both** shells after replacing the zone ID and three workload VPC IDs with identical values. Use the private zone ID from Route 53, not the endpoint's alias target zone ID. Check the printed account ID before each operation.

```bash
export AWS_PAGER=""
aws sts get-caller-identity --query Account --output text
ZONE=Z_REPLACE_ME
VPCS=(vpc-DEV vpc-STG vpc-PROD)
zone_op() {
  for id in "${VPCS[@]}"; do
    aws route53 "$1" --hosted-zone-id "$ZONE" \
      --vpc "VPCRegion=ap-northeast-1,VPCId=$id" || return 1
  done
}
```

**Network shell** — Authorize all three VPCs.

```bash
zone_op create-vpc-association-authorization
```

**Application shell** — Associate the VPCs. Wait for the changes to propagate and check all four VPCs appear in the Network account's hosted zone details.

```bash
zone_op associate-vpc-with-hosted-zone
```

**Network shell** — Remove the temporary authorizations once the associations exist. This keeps the associations active.

```bash
zone_op delete-vpc-association-authorization
```

If a command fails partway, check the existing associations and set `VPCS` to only the remaining IDs for that operation. Restore the full list before the next operation. Re-run the initialization block if CloudShell restarts.

## Verify

### 10. Test the standard regional name and simulate one route failure

Repeat the step 8 launch wizard with the existing role. This time paste [probe.sh](probe.sh) unchanged as user data. Launch fresh Dev, Staging and Production probes with matching subnets and security groups. Never add an SSH rule. [AWS CLI v2](https://docs.aws.amazon.com/sdkref/latest/guide/feature-sts-regionalized-endpoints.html) uses the regional STS endpoint with the specified Region. There is no endpoint URL override in this second test.


1. Select each instance → **Actions → Monitor and troubleshoot → Get system log**. Refresh after boot if necessary. Find `BEGIN VPCE LAB` and `END VPCE LAB`.
2. Check that STS shows the two IPs from step 7 and that **STS caller account** matches Application. The other five names may still return public addresses before step 11. DNS resolution alone does not provide internet access.
3. Expect **Public HTTPS unavailable**. Check the VPC tables separately for the absence of default routes and inter-workload routes. The probe's outbound rules also block public HTTPS, so a failed request by itself proves little.
4. **Sandbox only** — Record the Dev peer ID. On `lab02-rt-dev` choose **Routes → Edit routes**. Remove only the two Shared subnet routes and save. Leave DNS associations intact.
5. Launch fresh Dev and Staging probes as in step 10. Expect private STS addresses in both logs, **STS FAILED** in Dev and a successful account ID in Staging.
6. Restore both Dev routes immediately using step 5, even if the test fails. Launch a fresh Dev probe to confirm recovery. Terminate the extra instances. Rebooting does not normally repeat user data.

**Stopping here?** Go directly to [Clean up](#clean-up). Otherwise continue to reproduce the full architecture.

## Full design

### 11. Add the other five regional services

**Network** — Use the same subnets and security group as step 7. In the service search box prefix each suffix below with `com.amazonaws.ap-northeast-1.`. Create one interface endpoint per row. Use the service's default endpoint policy only in this isolated sandbox with the permissionless probe role. Never copy the STS policy to another service. Restrict endpoint policies and application IAM roles before permitting real workloads.

For the first four rows, leave endpoint-managed DNS off and repeat step 9 for each private zone. Set the new `ZONE` in **both** shells each time. Target the corresponding regional endpoint.

| Service suffix | Private zone | A alias name |
|---|---|---|
| ecr.api | api.ecr.ap-northeast-1.amazonaws.com | Blank |
| secretsmanager | secretsmanager.ap-northeast-1.amazonaws.com | Blank |
| logs | logs.ap-northeast-1.amazonaws.com | Blank |
| ssm | ssm.ap-northeast-1.amazonaws.com | Blank |
| ecr.dkr | dkr.ecr.ap-northeast-1.amazonaws.com | `*` |

**ECR registry exception (proposed lab extension)** — Follow this order for the last row. [ECR requires private DNS for its registry endpoint](https://docs.aws.amazon.com/AmazonECR/latest/userguide/vpc-endpoints.html). The endpoint-managed zone and a custom zone of the same name cannot both be associated with Shared.

1. Before creating the registry endpoint, create its custom private zone in Network with Shared as the initial VPC. Skip the alias for now. Complete the three cross-account operations from step 9 for that zone.
2. In the Route 53 zone details, edit VPC associations and remove **only Shared** once all three workload associations are present. If needed use Network CloudShell with the registry zone ID and the actual Shared VPC ID.

```bash
aws route53 disassociate-vpc-from-hosted-zone --hosted-zone-id "$ZONE" \
  --vpc VPCRegion=ap-northeast-1,VPCId=vpc-SHARED
```

3. Create the `ecr.dkr` endpoint in Shared with **Enable DNS name** selected. Its managed name applies in Shared. In the custom registry zone create a wildcard A alias with record name `*` targeting this regional endpoint. The custom zone serves the three workloads.

### 12. Create local S3 gateway endpoints and verify

**Application** — Open **VPC → Endpoints → Create endpoint → AWS services**. Select `com.amazonaws.ap-northeast-1.s3` of type **Gateway**. Select Dev and its private route table, then create the endpoint. Repeat for Staging and Production. For this lab use the default gateway policy with the test role. If you restrict it later, include the regional ECR layer bucket when testing image pulls.

For each probe security group choose **Outbound rules → Edit outbound rules → Add rule**. Select HTTPS and the AWS-managed prefix list for `com.amazonaws.ap-northeast-1.s3` as destination. Save.

- Verify each application table contains the S3 prefix list with its local `vpce-...` target. Shared should have six interface endpoints and twelve endpoint ENIs.
- Launch fresh probes. Compare all six DNS results with the corresponding endpoint IPs. The [registry hostname](https://docs.aws.amazon.com/AmazonECR/latest/userguide/Registries.html) includes an account ID. The sample ID tests wildcard DNS only.
- The script verifies signed STS access and DNS. It does not test ECR pulls, S3 object access, secret retrieval or Session Manager. Session Manager requires additional messaging connectivity.

## Clean up

Use the lab IDs you recorded. Do not remove unrelated resources.

1. **Application** — Select every lab instance, including replacements, then **Instance state → Terminate instance**. Confirm no lab volumes remain under **EBS → Volumes**. Delete the dedicated role under **IAM → Roles** after the instances terminate.
2. **Network** — If you built the registry endpoint, delete it first under **VPC → Endpoints → Actions → Delete VPC endpoints**. Wait for its managed DNS association to disappear. In Route 53 reassociate Shared with the custom registry zone before removing the workload associations. Leave one VPC attached to each zone until deletion.
3. **Application CloudShell** — Repeat the step 9 initialization with all three workload IDs and the correct zone ID. For **each** custom zone run the following command. Check Shared remains associated.

```bash
zone_op disassociate-vpc-from-hosted-zone
```

4. **Network** — Delete any outstanding authorizations from incomplete steps. In **Route 53 → Hosted zones**, open each lab zone, delete the alias records, keep the default NS and SOA records, then delete the zone.
5. **Both accounts** — In **VPC → Endpoints**, delete the remaining lab interface and gateway endpoints. Wait for the endpoint ENIs and gateway routes to disappear.
6. **Both accounts** — Remove the peering routes from the four tables. In Application delete all three peering connections. Delete the dedicated lab security groups in their respective accounts.
7. **Both accounts** — In **VPC → Your VPCs**, select each lab VPC → **Actions → Delete VPC**. Inspect the dependent resources before confirming. Verify that the lab subnets, route tables, VPCs, instances, volumes, endpoints and zones are gone.

## Troubleshooting

| Symptom | First check |
|---|---|
| STS resolves publicly | Check the regional name, private zone association, VPC DNS settings and alias target. |
| Private IPs but timeout | Check both directions of routing and TCP 443 rules on both ends. |
| Credentials unavailable | Confirm instance profile, EC2 trust and metadata access. |
| Zone association conflict | Check for another private zone or managed endpoint DNS with the same name. |
| No console markers | Check the standard AL2023 AMI and user data first line, then refresh the system log. |
| Registry names fail | Check the wildcard under dkr.ecr and the registry endpoint's regional target. |

## AWS console references

[Peering](https://docs.aws.amazon.com/vpc/latest/peering/create-vpc-peering-connection.html) · [Interface endpoints](https://docs.aws.amazon.com/vpc/latest/privatelink/create-interface-endpoint.html) · [Alias records](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/routing-to-vpc-interface-endpoint.html) · [Cross-account associations](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/hosted-zone-private-associate-vpcs-different-accounts.html) · [EC2 system log](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/instance-console.html)

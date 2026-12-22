# Step-by-step guide — Lab 03 Shared endpoints with Transit Gateway

[Overview](README.md) · [Design](../../../architectures/05-tgw-endpoint-profiles/README.md) · [Clean up](#clean-up)

> **Sandbox only.** The network costs approximately $0.988 per hour in Tokyo, even when idle. No live deployment has been performed. The steps describe expected results.

## 1. Prepare the three accounts

1. Use three empty accounts in one AWS Organization. The label Production means a sandbox. This lab creates new VPCs and must not be connected to real networks.
2. In the management account, check **AWS RAM → Settings → Sharing with AWS Organizations**. Use an organization with sharing already enabled or have the organization administrator review and enable it. [AWS prerequisites](https://docs.aws.amazon.com/ram/latest/userguide/getting-started-sharing.html). Terraform does not change organization settings.
3. On a workstation with Terraform 1.9 or newer (1.x), AWS CLI v2 and Bash, configure three temporary credential profiles named **lab05-network**, **lab05-dev** and **lab05-prod**. For IAM Identity Center, use `aws configure sso --profile NAME` and `aws sso login --profile NAME` for each. Do not store credentials in Terraform files.
4. Network needs permissions to manage VPCs, TGW, transit routes, attachment acceptance, endpoints, security groups, RAM and Route 53 Profiles. Dev and Prod need VPC, TGW attachment, route and Profile association permissions. Console probes also require EC2 launch, IAM role creation and PassRole permissions. Confirm resource quotas and organization policies before starting.

From the lab directory, verify identities and select two identical AZ **IDs** supported in every account. Check that the Network service list includes both selected zones for STS and, if used, Logs. Match Network zone names to IDs using the first command.

```bash
for who in network dev prod; do
  aws sts get-caller-identity --profile "lab05-$who" --query Account --output text
  aws ec2 describe-availability-zones --profile "lab05-$who" --region ap-northeast-1 \
    --filters Name=state,Values=available --query 'AvailabilityZones[].[ZoneName,ZoneId]' --output table
done
aws ec2 describe-vpc-endpoint-services --profile lab05-network --region ap-northeast-1 \
  --service-names com.amazonaws.ap-northeast-1.sts com.amazonaws.ap-northeast-1.logs \
  --query 'ServiceDetails[].[ServiceName,AvailabilityZones,PrivateDnsName,VpcEndpointPolicySupported]'
```

## 2. Initialize and review

The code uses local state for this isolated exercise. Work on encrypted storage, protect the state and plan, and retain them until cleanup. No existing VPCs, peering connections or private zones are required.

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars
```

Edit `terraform.tfvars`. Replace the three sample IDs and both example AZ IDs. Leave `enable_logs = false`. The provider aliases guard against account mix-ups.

```bash
terraform init
terraform fmt -check -recursive
terraform validate
terraform plan -out=lab.tfplan
terraform show lab.tfplan
```

Check for three new VPCs, twelve subnets, three attachments, two TGW route tables, a single RAM share, one Profile, two consumer Profile associations and one STS endpoint with managed private DNS. Stop if the plan changes existing resources, creates internet routes or shows unexpected accounts. Review any validation error before continuing.

## 3. Build and inspect

Only proceed after reviewing the plan and budget. The following command applies that saved plan immediately.

```bash
terraform apply lab.tfplan
terraform output inspection
```

Set each console to Tokyo. Compare the output IDs to these screens.

| Account and console | Expected result |
|---|---|
| Network → AWS RAM → Shared by me → Resource shares | lab05-network contains TGW and the Profile, shared with Dev and Prod only |
| Network → VPC → Transit gateway attachments | Three available VPC attachments, each spanning two AZs |
| Network → VPC → Transit gateway route tables → Associations and Routes | spokes has Dev and Prod and only the two shared /24 routes. return has Shared and both workload /16 routes. No dynamic propagation. |
| Network → VPC → Endpoints → lab05-sts | Available with private DNS on. Record both network interface IPs under Subnets or Network interfaces. |
| Network → Route 53 → Profiles → lab05-shared-services | The STS endpoint is associated directly. No manual zone or alias step. |
| Dev and Prod → Route 53 → Profiles | Each account's VPC is associated with the shared Profile. |
| Dev and Prod → VPC → Route tables | Private tables contain local and two shared /24 routes only. Check the main table for transit subnets remains local only. |

## 4. Test from isolated EC2 instances

In **each workload account**, open **IAM → Roles → Create role → AWS service → EC2**. Create `lab05-probe` with EC2 trust and no attached permissions. The instance profile supplies credentials for [GetCallerIdentity](https://docs.aws.amazon.com/STS/latest/APIReference/API_GetCallerIdentity.html).

Open **EC2 → Instances → Launch instances**. Use these values once per account.

| Field | Value |
|---|---|
| Name and image | lab05-probe, standard Amazon Linux 2023 x86_64 with CLI v2, t3.micro |
| Network settings → Edit | Select the matching VPC and a private /24 from the Terraform output, never a TGW /28. Disable public IP assignment. |
| Security group | Create lab05-probe with no inbound rules. Restrict outbound HTTPS to 10.100.1.0/24 and 10.100.2.0/24 via the security group editor. |
| Key and storage | No key pair. Use 8 GiB gp3 and delete on termination. |
| Advanced details | Choose lab05-probe as IAM instance profile, require IMDSv2 and paste [probe.sh](probe.sh) as plain user data including the first line. |

After launch, select the instance → **Actions → Monitor and troubleshoot → Get system log**. Refresh after boot. Look between the lab05 markers.

- **DNS** — The STS IPs match the Network endpoint ENIs. Logs can resolve publicly until enabled.
- **Identity** — Each instance prints its own workload account ID. No custom endpoint URL is used.
- **Segmentation** — Inspect the spokes TGW table and workload subnet tables for absence of any path to the other workload. This is a route inspection, not a packet-level isolation test.

## 5. Add a second service

Set `enable_logs = true` in the variables file. Run `terraform plan -out=logs.tfplan`. Expect a Logs endpoint and one Profile resource association. Investigate any replacements or unrelated changes. Apply with `terraform apply logs.tfplan`. Repeat the console checks and launch fresh probes. Both Logs IPs should now match the Logs endpoint. This verifies DNS, not authorization to read log groups.

## 6. Optional Dev-only failure test

1. In Dev record the TGW ID and both endpoint routes. Select **VPC → Route tables → lab05-dev-private → Routes → Edit routes**. Remove only the two shared /24 routes. Leave the Profile and transit tables unchanged.
2. Launch fresh probes in both accounts. Expect STS private addresses in both logs, a failed API call in Dev and a successful Prod call. User data normally runs only on first launch.
3. Immediately restore both routes even if testing fails. Run `terraform plan -out=repair.tfplan`, verify it restores only those two routes, then run `terraform apply repair.tfplan`. If Terraform is unavailable, re-add both /24s with the original TGW as target in the Dev console.
4. Launch a new Dev probe to confirm recovery. Run `terraform plan` and check for no changes. Terminate extra probes.

## Clean up

1. Dev and Prod → **EC2 → Instances**. Terminate all lab05 probes. Verify their volumes and interfaces are gone. Delete the two manually created probe security groups and the dedicated roles and instance profiles. Terraform cannot delete the VPCs while unmanaged interfaces remain.
2. With all profiles active and the original state and variables, review the destruction plan. Never use a previously saved deployment plan for cleanup.

```bash
terraform plan -destroy -out=destroy.tfplan
terraform show destroy.tfplan
terraform apply destroy.tfplan
terraform state list
```

3. Check all three accounts for leftover VPCs, volumes, instances and attachments. In Network check endpoints, TGW, Profile and RAM share. State should be empty. Keep the original state if cleanup fails. Delete saved plans once verified.

## Troubleshooting

| Symptom | Check |
|---|---|
| Resource not shared | Verify profile identities, organization-level RAM sharing, Tokyo selection and share visibility. After propagation generate a fresh plan. |
| Public STS response addresses | Check endpoint private DNS and both Profile association types. Query the regional name from a workload instance. |
| Private addresses but timeout | Check the private subnet routes, TGW attachment AZs, both transit tables, shared return routes and HTTPS groups. |
| No credentials | Check the instance profile, EC2 trust, IMDS and the standard AL2023 image. |
| Destroy blocked | Check manually launched probes and security groups. Wait for endpoint ENIs to disappear, then create a new destroy plan. |

[AWS endpoint association instructions](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/profile-associate-vpc-endpoints.html) · [Sharing Profiles](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/sharing-profiles.html)

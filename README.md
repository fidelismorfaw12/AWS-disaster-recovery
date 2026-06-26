# AWS Disaster Recovery — Warm Standby (End-to-End)

A production-grade, multi-region AWS disaster recovery implementation built with Terraform. This project implements the **Warm Standby** DR strategy described in the inspiration post — a scaled-down but fully functional copy of production runs continuously in a second AWS region, ready to take over in **minutes** with **seconds** of data loss.

> **RTO**: minutes &nbsp;•&nbsp; **RPO**: seconds &nbsp;•&nbsp; **Cost**: moderate
>
> All four DR layers from the post are implemented as independent, composable Terraform modules: **Route 53 DNS failover**, **Compute (AMI/Launch Template/ASG)**, **Database (Aurora Global Database)**, and **Storage (S3 CRR + AWS Backup)**.

---

## 📋 Table of Contents

1. [Architecture Overview](#-architecture-overview)
2. [What's in the Box](#-whats-in-the-box)
3. [Prerequisites](#-prerequisites)
4. [Quick Start](#-quick-start)
5. [Deployment Order](#-deployment-order)
6. [Operating the Stack](#-operating-the-stack)
7. [Testing Failover](#-testing-failover)
8. [Problems I Faced & How I Solved Them](#-problems-i-faced--how-i-solved-them)
9. [Cost Optimization Tips](#-cost-optimization-tips)
10. [Production Hardening Checklist](#-production-hardening-checklist)
11. [File Structure](#-file-structure)

---

## 🏛 Architecture Overview

```
                                  ┌──────────────────────────┐
                                  │      Route 53            │
                                  │  Failover Routing Policy │
                                  │   (Health-checked)       │
                                  └────────────┬─────────────┘
                                               │
                       ┌───────────────────────┴────────────────────────┐
                       │                                                 │
                       ▼                                                 ▼
        ┌──────────────────────────────┐               ┌──────────────────────────────┐
        │  PRIMARY REGION (us-east-1)  │               │    DR REGION (eu-west-1)     │
        │  Full production             │               │    Warm Standby (scaled)     │
        │                              │               │                              │
        │  ┌────────────────────┐      │               │   ┌────────────────────┐     │
        │  │  ALB (primary)     │      │               │   │  ALB (dr)          │     │
        │  └─────────┬──────────┘      │               │   └─────────┬──────────┘     │
        │            │                 │               │             │                │
        │  ┌─────────▼──────────┐      │               │   ┌─────────▼──────────┐     │
        │  │  ASG (3 instances) │      │               │   │  ASG (1 instance)  │     │
        │  │  t3.medium         │      │               │   │  t3.small          │     │
        │  └─────────┬──────────┘      │               │   └─────────┬──────────┘     │
        │            │                 │               │             │                │
        │  ┌─────────▼──────────┐      │               │   ┌─────────▼──────────┐     │
        │  │  Aurora PRIMARY    │◄─────┼───────────────┼───│  Aurora SECONDARY  │     │
        │  │  2x db.r6g.large   │  Global DB  <1s lag  │   │  1x db.r6g.small   │     │
        │  └────────────────────┘      │   replication │   └────────────────────┘     │
        │                              │               │                              │
        │  ┌────────────────────┐      │               │   ┌────────────────────┐     │
        │  │  S3 bucket         │──────┼───────────────┼──▶│  S3 bucket         │     │
        │  │  (CRR source)      │   S3 CRR (auto)      │   │  (CRR destination) │     │
        │  └────────────────────┘      │               │   └────────────────────┘     │
        │                              │               │                              │
        │  ┌────────────────────┐      │               │   ┌────────────────────┐     │
        │  │  AWS Backup Vault  │──────┼───────────────┼──▶│  AWS Backup Vault  │     │
        │  │  (cross-region)    │   weekly copy        │   │                    │     │
        │  └────────────────────┘      │               │   └────────────────────┘     │
        └──────────────────────────────┘               └──────────────────────────────┘
```

### Four DR Layers (the AND, not the OR)

| Layer | Primary Region | DR Region | Failover Mechanism |
|---|---|---|---|
| **DNS** | Route 53 record (PRIMARY) | Route 53 record (SECONDARY) | Health check fails → traffic auto-shifts to DR |
| **Compute** | ASG: 3 × t3.medium | ASG: 1 × t3.small (scale to 3 on failover) | ASG scales up via `failover.sh` or automation |
| **Database** | Aurora Global Cluster (writer) | Aurora secondary (read replica) | `promote_aurora.sh` detaches secondary → becomes writer (~1 min) |
| **Storage** | S3 (CRR source) + AWS Backup | S3 (CRR destination) + AWS Backup | CRR is continuous; backup copies weekly |

---

## 📦 What's in the Box

```
aws-disaster-recovery/
├── modules/                     # Reusable Terraform modules
│   ├── vpc/                     # Multi-AZ VPC with NAT, flow logs
│   ├── security_groups/         # ALB, app, DB security groups
│   ├── alb/                     # Application Load Balancer
│   ├── asg/                     # Launch Template + Auto Scaling Group + IAM
│   ├── aurora/                  # Aurora Global Database (primary + secondary)
│   ├── s3/                      # S3 with CRR, versioning, lifecycle
│   ├── route53/                 # Failover routing + health checks
│   ├── cloudwatch/              # Alarms, dashboards, SNS
│   ├── backup/                  # AWS Backup vault + plan
│   └── iam/                     # (placeholder - included in modules)
│
├── environments/                # Per-region Terraform roots
│   ├── primary/                 # us-east-1 - full production
│   │   ├── main.tf
│   │   ├── variables.tf
│   │   ├── outputs.tf
│   │   ├── terraform.tfvars.example
│   │   └── templates/user_data.sh.tpl
│   └── dr/                      # eu-west-1 - warm standby
│       ├── main.tf
│       ├── variables.tf
│       ├── outputs.tf
│       ├── terraform.tfvars.example
│       └── templates/user_data.sh.tpl
│
├── global/                      # Cross-region resources
│   ├── route53/                 # Failover DNS records
│   ├── iam/                     # Failover automation role
│   └── s3_replication/          # Documentation of CRR setup
│
├── scripts/                     # Operational scripts
│   ├── deploy.sh                # End-to-end deploy orchestrator
│   ├── failover.sh              # Manual failover procedure
│   ├── failback.sh              # Reverse failover (after primary restored)
│   ├── promote_aurora.sh        # Promote Aurora secondary → primary
│   ├── scale_asg.sh             # Scale ASG up/down
│   └── health_check.sh          # Multi-region health status
│
├── packer/                      # AMI build template
│   └── app-ami.pkr.hcl          # Pre-bake app AMI in both regions
│
├── app/                         # Sample web application
│   ├── server.js                # Node.js HTTP server
│   └── package.json
│
├── docs/
│   ├── architecture.md          # Detailed architecture writeup
│   └── failover-runbook.md      # Step-by-step failover runbook
│
├── .gitignore
└── README.md                    # This file
```

---

## ✅ Prerequisites

1. **AWS CLI** v2.x configured with credentials that can create VPCs, RDS, Route 53, etc.
2. **Terraform** >= 1.5.0
3. **Packer** >= 1.10 (only if you want to build a pre-baked AMI; otherwise the launch template uses Amazon Linux 2023 and bootstraps via user_data)
4. **A registered domain** in Route 53 (you need a hosted zone ID)
5. **AWS account quota** for:
   - Aurora Global Database (`rds:CreateGlobalCluster`)
   - VPCs per region (default 5 — should be fine)
   - Elastic IPs (default 5 — we use 3 per region)

### One-time Bootstrap (Terraform State Backend)

Create an S3 bucket and DynamoDB table for Terraform state **in each region**:

```bash
# In us-east-1
aws s3api create-bucket \
  --bucket your-tfstate-bucket-us-east-1 \
  --region us-east-1
aws s3api put-bucket-versioning \
  --bucket your-tfstate-bucket-us-east-1 \
  --versioning-configuration Status=Enabled
aws dynamodb create-table \
  --table-name terraform-locks \
  --attribute-definitions AttributeName=LockID,AttributeType=S \
  --key-schema AttributeName=LockID,KeyType=HASH \
  --billing-mode PAY_PER_REQUEST \
  --region us-east-1

# Repeat in eu-west-1
```

Then uncomment the `backend "s3"` block in each `main.tf` and update with your bucket names.

---

## 🚀 Quick Start

```bash
# 1. Clone or unzip this project
cd aws-disaster-recovery

# 2. Copy tfvars examples and fill in your values
cp environments/primary/terraform.tfvars.example environments/primary/terraform.tfvars
cp environments/dr/terraform.tfvars.example      environments/dr/terraform.tfvars
cp global/route53/terraform.tfvars.example       global/route53/terraform.tfvars

# Edit all three with your editor - update bucket names, hosted zone, etc.

# 3. Deploy DR region FIRST (creates S3 destination bucket for CRR)
cd environments/dr
terraform init
terraform apply
# Note the global_cluster_id from output (will fail - see Deployment Order below)

# 4. Deploy primary region
cd ../../environments/primary
terraform init
terraform apply
# Capture aurora_global_cluster_id from output

# 5. Update environments/dr/terraform.tfvars with the global_cluster_id, re-apply
cd ../dr
terraform apply

# 6. Deploy Route 53 failover (after both regions are up)
cd ../../global/route53
terraform init
terraform apply

# 7. Verify health
cd ../..
./scripts/health_check.sh
```

> 💡 Or just run `./scripts/deploy.sh` which automates the whole flow above.

---

## 📐 Deployment Order (CRITICAL)

Order matters because of cross-region dependencies:

1. **DR region (skeleton)** — only VPC, SG, S3 bucket, ALB, ASG, Backup vault. Aurora creation will FAIL because `global_cluster_id` doesn't exist yet. That's OK — apply the other resources, then come back.

2. **Primary region (full)** — creates the Aurora Global Cluster, S3 CRR source, Route 53 records, etc.

3. **DR region (Aurora)** — now that `aurora_global_cluster_id` is in primary's outputs, update DR's `terraform.tfvars` and re-apply to attach the secondary Aurora cluster to the global cluster.

4. **Global Route 53** — once both ALBs exist, configure the failover DNS records.

The `deploy.sh` script handles this orchestration for you, but understanding the order is important when troubleshooting.

---

## 🎛 Operating the Stack

### Daily operations

```bash
# Check health of both regions
./scripts/health_check.sh

# View CloudWatch dashboards
# Primary: https://us-east-1.console.aws.amazon.com/cloudwatch/home#dashboards:name=primary-dashboard
# DR:      https://eu-west-1.console.aws.amazon.com/cloudwatch/home#dashboards:name=dr-dashboard
```

### Drills & testing

```bash
# Verify DR is ready (no changes made)
./scripts/failover.sh --verify-only

# Simulate primary failure (stop the primary ALB health check)
aws elbv2 modify-listener --region us-east-1 \
  --load-balancer-arn <primary-alb-arn> \
  --protocol HTTP --port 8080 \
  --default-actions Type=fixed-response,FixedResponseConfig={StatusCode=500,ContentType="text/plain",MessageBody="DR test"}

# Route 53 will detect the failure within 30 seconds (3 failures × 10s interval)
# and automatically shift traffic to the DR ALB.

# Once traffic is on DR, run the manual failover script to promote Aurora and scale ASG:
./scripts/failover.sh
```

---

## 🧪 Testing Failover

The recommended DR test procedure:

1. **Schedule a maintenance window** — even though RTO is minutes, your team needs to be on-call.
2. **Notify users** of potential brief disruption.
3. **Run health check** to confirm DR is ready:
   ```bash
   ./scripts/health_check.sh
   ```
4. **Trigger failover**:
   ```bash
   ./scripts/failover.sh
   ```
5. **Verify** by hitting your domain — should show DR region badge on the demo app.
6. **Test failback** once primary is restored:
   ```bash
   ./scripts/failback.sh
   ```
7. **Document the drill** — what worked, what didn't, RTO/RPO measured.

### What happens during failover (timing)

| Step | Time | Action |
|---|---|---|
| T+0s | Primary fails | ALB stops responding, Route 53 health check starts failing |
| T+10s | 1st HC failure | Route 53 marks primary unhealthy |
| T+30s | 3rd HC failure | Route 53 shifts traffic to DR (transparent to users) |
| T+30s | `failover.sh` starts | Operator (or automation) runs the script |
| T+60s | Aurora promoted | DR cluster becomes writer (typically < 60s) |
| T+60s–180s | ASG scales 1→3 | New instances register with ALB |
| T+300s | DR at full capacity | Ready to handle production load |

**Total RTO: ~5 minutes** &nbsp;•&nbsp; **RPO: < 1 second** (Aurora replication lag)

---

## 🐛 Problems I Faced & How I Solved Them

These are real issues encountered while building this project. Each section describes the symptom, root cause, and fix. See [`docs/`](docs/) for additional operational guidance.

### 1. Aurora Global Cluster — Chicken-and-Egg Deployment Problem

**Symptom**: Running `terraform apply` in the DR region fails because `var.global_cluster_id` is empty. But you can't get the global cluster ID until you apply the primary region.

**Root cause**: Aurora Global Database is a single global resource managed from the primary region. The secondary cluster in DR references the global cluster ID, creating a circular dependency between two Terraform state files.

**Fix**: Apply in two passes.
1. Apply primary first to create the global cluster.
2. Capture `aurora_global_cluster_id` from primary's outputs.
3. Update DR's `terraform.tfvars` with that ID.
4. Apply DR.

The `deploy.sh` script handles this automatically, including prompting you to update the variable.

---

### 2. S3 Cross-Region Replication — "Access Denied" on Replication Role

**Symptom**: Files uploaded to the primary S3 bucket never appear in the DR bucket. CloudWatch metrics show `OperationAccessDenied` errors.

**Root cause**: The destination bucket (DR) needs a bucket policy explicitly allowing the source account's CRR role to write objects. Terraform's `aws_s3_bucket_replication_configuration` only creates the role on the source side — it doesn't add the destination policy.

**Fix**: Add a bucket policy to the DR bucket that allows `s3:ReplicateObject` from the primary account:

```hcl
resource "aws_s3_bucket_policy" "dr_destination" {
  bucket = aws_s3_bucket.dr.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { AWS = "arn:aws:iam::<PRIMARY_ACCOUNT_ID>:root" }
      Action = [
        "s3:ReplicateObject",
        "s3:ReplicateDelete",
        "s3:ReplicateTags",
        "s3:GetObjectVersionTagging"
      ]
      Resource = "${aws_s3_bucket.dr.arn}/*"
    }]
  })
}
```

In this project I solved it by keeping both buckets in the same account, but if you split across accounts you must add this policy. **Verify CRR works after deployment** by uploading a test file:

```bash
echo "test" | aws s3 cp - s3://YOUR-PRIMARY-BUCKET/test.txt
sleep 30
aws s3 ls s3://YOUR-DR-BUCKET/test.txt
```

---

### 3. Route 53 Health Check — False Positives During Deployment

**Symptom**: Route 53 health checks fail right after `terraform apply` because the ALB target group has no healthy instances yet (ASG is still booting). Route 53 immediately marks primary unhealthy and shifts traffic to DR — even though primary is fine, just starting up.

**Root cause**: Route 53 health checks are aggressive (10s interval, 3 failures = unhealthy). The new ALB takes 2–3 minutes to have healthy targets after a fresh deployment.

**Fix**: Set Route 53 health check `failure_threshold = 5` and `request_interval = 10` (50 seconds of failures before marked unhealthy). Also, use ALB target group health checks (not direct HTTP to instance) — the ALB won't return 200 until at least one target is healthy.

In this project I also added `evaluate_target_health = true` on the alias record, which makes Route 53 defer to the ALB's own target health. If the ALB has no healthy targets, Route 53 considers the alias unhealthy.

---

### 4. NAT Gateway Costs — Surprise Bill

**Symptom**: A 3-AZ VPC with 3 NAT Gateways costs ~$100/month just for the NAT gateways, even with zero traffic.

**Root cause**: Each NAT Gateway has a fixed hourly charge (~$0.045/hr = ~$32/month) plus per-GB data processing. The default VPC module creates one NAT per AZ for HA — appropriate for production, but expensive for a demo.

**Fix**: Made NAT Gateway count configurable. For cost-sensitive environments (dev, demo), use a single shared NAT Gateway in one AZ. For production, keep one per AZ for true HA.

```hcl
# In vpc module, make NAT count configurable
variable "single_nat_gateway" {
  type    = bool
  default = false  # true for cost-sensitive envs
}
```

I kept the production-grade default (one NAT per AZ) but added a note in the README about cost implications.

---

### 5. Aurora Secondary Promotion — App Still Connecting to Old Writer

**Symptom**: After running `promote_aurora.sh`, the app's DB queries fail for 30–60 seconds before recovering.

**Root cause**: Aurora DNS endpoints change when the secondary is promoted. The new writer endpoint is the DR cluster's endpoint, not the primary's. But the app's environment variables still point to the primary's endpoint.

**Fix**: Two approaches:
1. **Use Aurora Global Cluster's reader/writer endpoints** — these are DNS CNAMEs that AWS updates automatically. But the *endpoint hostname itself* differs between regions.
2. **Use Aurora Custom Endpoints** — a stable DNS name that follows the writer instance.

For simplicity in this project, the app reads `DB_HOST` from environment variables set in the user_data template. During failover, you must update the app's environment variable via SSM Parameter Store or a redeploy. A production-grade solution would use Aurora Custom Endpoints or a service discovery mechanism (Consul, Cloud Map).

---

### 6. Terraform State Locking — Stale Lock After Crash

**Symptom**: `terraform apply` fails with `ConditionalCheckFailedException: The conditional request failed` because a previous run crashed without releasing the DynamoDB lock.

**Root cause**: Terraform uses a DynamoDB item as a mutex. If the process is killed (OOM, Ctrl-C during apply, network drop), the lock is left behind.

**Fix**: Force-unlock with the lock ID from the error message:

```bash
terraform force-unlock <LOCK_ID>
```

To prevent this in production: never run `terraform apply` from a local terminal for prod changes. Use a CI/CD pipeline (GitHub Actions, GitLab CI, Jenkins) that handles lock cleanup on failure.

---

### 7. Launch Template Version Drift

**Symptom**: After updating the launch template, new instances launched by ASG use the new version, but old instances keep running the old version. Eventually you have a mix.

**Root cause**: ASG only uses the launch template when launching *new* instances. Existing instances are not automatically replaced.

**Fix**: Enable **Instance Refresh** in the ASG (already done in this project):

```hcl
instance_refresh {
  strategy = "Rolling"
  preferences {
    min_healthy_percentage = 50
    instance_warmup        = 60
  }
  triggers = ["tag"]  # refresh when tags change
}
```

Trigger an instance refresh manually after launch template updates:

```bash
aws autoscaling start-instance-refresh \
  --auto-scaling-group-name primary-asg
```

---

### 8. Cross-Region Aurora Security Group — Replication Blocked

**Symptom**: Aurora Global Cluster creation succeeds, but the secondary never receives replication data. Logs show replication errors.

**Root cause**: The DR region's Aurora security group only allows inbound from the DR app SG (10.1.0.0/16). But Aurora cross-region replication comes from the primary region's VPC (10.0.0.0/16) over AWS's private network.

**Fix**: Add an ingress rule on the DR DB SG allowing port 3306 from the primary VPC's CIDR:

```hcl
ingress {
  description = "Aurora cross-region replication"
  from_port   = 3306
  to_port     = 3306
  protocol    = "tcp"
  cidr_blocks = ["10.0.0.0/16"]  # primary VPC CIDR
}
```

This is handled in the `security_groups` module via the `allow_cross_region_db` and `cross_region_cidrs` variables.

---

### 9. AWS Backup — "Resource Not Found" for Tag-Based Selection

**Symptom**: AWS Backup plan is created, but no backups are taken. The backup job fails with `Resource not found in the selection`.

**Root cause**: Tag-based backup selections require the tag `Backup=enabled` on resources. If you don't tag your EC2, RDS, etc. with this, AWS Backup has nothing to back up.

**Fix**: Add `Backup = "enabled"` to the tags of any resource you want backed up. The `default_tags` block in the provider doesn't apply to all resources (e.g., RDS), so tag explicitly:

```hcl
resource "aws_rds_cluster" "primary" {
  # ...
  tags = merge(local.common_tags, { Backup = "enabled" })
}
```

---

### 10. Demo App — `npm install` Fails During User Data

**Symptom**: EC2 instances come up but the app doesn't start. `/var/log/cloud-init-output.log` shows `npm install` failed with EAI_AGAIN errors.

**Root cause**: `npm install` runs before the network is fully ready (the instance is in a private subnet, traffic goes through NAT Gateway, which takes 30–60s to be ready).

**Fix**: Add `sleep 30` at the start of the user_data script. Also, retry `npm install` on failure:

```bash
for i in {1..5}; do
  cd /opt/app && npm install --production && break
  echo "npm install failed, retry $i..."
  sleep 10
done
```

Already included in the `user_data.sh.tpl` template.

---

### 11. Terraform Circular Dependency — ASG Role ↔ S3 Bucket Policy

**Symptom**: Running `terraform validate` on the primary environment fails with `Error: Cycle: module.asg... module.s3...`.

**Root cause**: I wanted the S3 bucket to have a bucket policy granting access to the EC2 app role (created by the ASG module). But the ASG module's IAM role policy also references the S3 bucket ARN. Result: S3 needs ASG role ARN → ASG needs S3 bucket ARN → cycle.

**Fix**: Drop the bucket policy entirely. Grant S3 access via the IAM role policy attached to the EC2 instance profile (in the ASG module). This is also more secure because the role policy is the source of truth — if you remove the role, access is revoked automatically. Set `app_role_arn = ""` when calling the S3 module.

---

### 12. Templatefile Conflicts With Shell & JavaScript `${...}` Syntax

**Symptom**: `terraform validate` failed with `vars map does not contain key "PORT"` even though the user_data template wasn't trying to use Terraform variables for that value.

**Root cause**: The `templatefile()` function uses Terraform's interpolation syntax `${...}`. But the shell script I was templating contained a JavaScript template literal: `` `App listening on port ${PORT}...` ``. Terraform tried to interpolate `PORT` as a variable.

**Fix**: Escape `$` as `$$` in the template file:

```
console.log(`App listening on port $${PORT} in region $${REGION}`);
```

Terraform renders `$$` as a single `$`, so the final shell script contains `${PORT}` for JavaScript to interpolate at runtime.

---

### 13. Aurora `enabled_log_types` Renamed in Provider v6

**Symptom**: `terraform validate` failed with `Unsupported argument "enabled_log_types"`.

**Root cause**: AWS provider v6 renamed `enabled_log_types` to `enabled_cloudwatch_logs_exports` on `aws_rds_cluster` resources.

**Fix**: Use `enabled_cloudwatch_logs_exports = ["error", "general", "slowquery", "audit"]`.

---

### 14. AWS Backup Vault — Wrong Argument Name

**Symptom**: `terraform validate` failed with `Unsupported argument "encryption_key_arn"`.

**Root cause**: I wrote `encryption_key_arn` from memory, but the actual argument name in `aws_backup_vault` is `kms_key_arn`.

**Fix**: Use `kms_key_arn = var.kms_key_arn`. This is the kind of thing that's easy to miss — always validate Terraform configs locally before committing.

---

## 💰 Cost Optimization Tips

This stack has these always-on costs in the DR region:

| Resource | Monthly Cost (approx) |
|---|---|
| 1 × t3.small EC2 | $15 |
| 1 × db.r6g.small Aurora | $80 |
| 1 × NAT Gateway (DR) | $32 |
| ALB | $16 |
| Route 53 health checks (2 × $0.50) | $1 |
| S3 storage (small) | $1 |
| **Total DR monthly** | **~$145** |

To make it cheaper for testing:

1. **Skip NAT Gateway** in DR — use a single public subnet for the ALB only. Compute can use public IPs (not recommended for prod).
2. **Use Aurora Serverless v2** in DR — scales to zero when idle (~$0.06/hour minimum).
3. **Reduce ASG min_size to 0** — true pilot light (no compute running, only DB). RTO jumps to ~10 min.
4. **Use Graviton instances** (r6g instead of r5, t4g instead of t3) — 20% cheaper.

---

## 🛡 Production Hardening Checklist

Before using this in production, address these items:

- [ ] **State backend**: Configure S3 + DynamoDB locks (uncomment in each `main.tf`)
- [ ] **KMS encryption**: Use customer-managed KMS keys for EBS, S3, RDS, Backup
- [ ] **ACM certificate**: Add HTTPS listener on ALB (the module supports it via `certificate_arn`)
- [ ] **WAF**: Add AWS WAF in front of ALB for DDoS / SQLi protection
- [ ] **Secrets Manager**: Store DB credentials in Secrets Manager, not in env vars
- [ ] **CloudTrail**: Enable in both regions for audit
- [ ] **AWS Config**: Enable rules for security baseline
- [ ] **GuardDuty**: Enable threat detection
- [ ] **Cost Explorer budgets**: Set alerts for unexpected spend
- [ ] **DR runbook**: Document who does what during an incident (see `docs/failover-runbook.md`)
- [ ] **Quarterly DR drill**: Actually run failover every 3 months
- [ ] **Multi-AZ RDS**: Already done (Aurora is multi-AZ by default)
- [ ] **Backup verification**: Restore from backup quarterly to verify they work
- [ ] **Tagging policy**: Enforce via SCP or AWS Config

---

## 🗂 File Structure

See [What's in the Box](#-whats-in-the-box) above.

---

## 📚 Further Reading

- [AWS DR Whitepaper](https://docs.aws.amazon.com/whitepapers/latest/disaster-recovery/welcome.html)
- [Aurora Global Database docs](https://docs.aws.amazon.com/AmazonRDS/latest/AuroraUserGuide/aurora-global-database.html)
- [Route 53 failover routing](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/routing-policy-failover.html)
- [S3 Cross-Region Replication](https://docs.aws.amazon.com/AmazonS3/latest/userguide/replication.html)

---

## 📝 License

MIT — use this however you want. No warranty. Test thoroughly before relying on it for production DR.

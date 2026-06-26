# Architecture — AWS Disaster Recovery (Warm Standby)

This document provides a detailed, layer-by-layer explanation of the architecture implemented in this project.

## Strategy Choice: Warm Standby

We chose **Warm Standby** because it offers the best balance of cost and recovery speed for most production workloads:

| Strategy | RTO | RPO | Cost | Our Choice? |
|---|---|---|---|---|
| Backup & Restore | hours | hours | lowest | ❌ Too slow for production |
| Pilot Light | ~10 min | minutes | low | ❌ Data loss too high |
| **Warm Standby** | **minutes** | **seconds** | **moderate** | ✅ |
| Multi-Site Active/Active | seconds | ~0 | highest | ❌ Overkill for our workload |

In Warm Standby, the DR region runs a smaller copy of production continuously. On failover:
- Compute scales up from 1 → N instances
- Database is already replicating, just needs promotion
- DNS shifts traffic automatically

## Layer 1: DNS & Traffic (Route 53)

**Components**: Route 53 hosted zone, failover routing policy, health checks.

**How it works**:
1. Two A records are created for the same DNS name (e.g., `app.example.com`).
2. The PRIMARY record points to the primary ALB and has a health check.
3. The SECONDARY record points to the DR ALB and has its own health check.
4. Route 53 continuously pings `/health` on both endpoints (10s interval).
5. If the primary fails 3 consecutive checks (~30s), Route 53 automatically serves the DR record.

**Why this matters**: Without Route 53 failover, your DR region can be perfectly healthy and nobody's traffic reaches it. This is the layer most teams forget is part of DR.

**Files**: `modules/route53/`, `global/route53/`

## Layer 2: Compute (ALB + ASG + Launch Template)

**Components**: Application Load Balancer, Target Group, Launch Template, Auto Scaling Group, IAM role.

**Primary region**:
- ALB is internet-facing, listens on 80/443
- ASG runs 3 × t3.medium instances across 3 AZs
- Launch template uses pre-baked AMI (from Packer) or bootstraps via user_data
- Target tracking scales based on average CPU (60% target)
- Instance Refresh enabled for zero-downtime updates

**DR region** (warm standby):
- Same ALB + Target Group setup
- ASG runs 1 × t3.small (smaller, cheaper instance type)
- ASG min_size=1, max_size=6 — can scale up on failover
- Same launch template (AMI is copied to DR region by Packer)

**Why this matters**: For Warm Standby, this means ASGs are already running at minimal capacity in DR. On failover, you don't need to provision from scratch — you just scale up.

**Files**: `modules/alb/`, `modules/asg/`, `packer/app-ami.pkr.hcl`, `app/`

## Layer 3: Database (Aurora Global Database)

**Components**: Aurora Global Cluster, primary cluster (us-east-1), secondary cluster (eu-west-1), DB subnet group, parameter group, IAM role for enhanced monitoring.

**How it works**:
1. Aurora Global Cluster is a single logical cluster spanning two regions.
2. The primary cluster (in us-east-1) has 2 × db.r6g.large instances for HA.
3. The secondary cluster (in eu-west-1) has 1 × db.r6g.small instance (cost-saving).
4. AWS handles replication — typical lag is under 1 second.
5. The secondary is read-only. To make it writable, you "promote" it (detach from global cluster).

**Failover procedure**:
1. Run `aws rds delete-from-global-cluster` in DR region (detaches secondary).
2. The DR cluster becomes a standalone primary in 1–2 minutes.
3. Application's DB connection string must point to the new endpoint.

**Why this matters**: Database is usually the hardest DR layer. If your DR plan covers compute and DNS but your DB replication strategy is "we'll figure it out," that's the gap that turns a planned failover into an actual outage.

**Files**: `modules/aurora/`

## Layer 4: Storage & Backup (S3 CRR + AWS Backup)

**Components**: S3 buckets in both regions, Cross-Region Replication rule, AWS Backup vaults and plans.

**S3 CRR**:
- Primary bucket has `aws_s3_bucket_replication_configuration` with a rule to replicate to DR.
- Replication is automatic on every PUT — DR bucket stays continuously in sync.
- Delete markers are also replicated (so deletes propagate).
- 15-minute replication time control (RTC) for predictable SLA.

**AWS Backup**:
- Backup vault in each region.
- Daily backup rule: every day at 5 AM UTC, retain 30 days (7 in cold storage).
- Weekly backup rule: every Sunday at 6 AM UTC, with a cross-region copy to DR vault, retain 90 days.
- Tag-based selection: any resource tagged `Backup=enabled` is backed up.

**Why this matters**: S3 CRR keeps your DR region's data current without a separate backup job. AWS Backup centralizes scheduled backups across EBS, RDS, and DynamoDB under one policy.

**Files**: `modules/s3/`, `modules/backup/`

## Networking

- VPC per region with /16 CIDR (10.0.0.0/16 primary, 10.1.0.0/16 DR)
- 3 AZs per region for HA
- Public subnets (for ALB, NAT)
- Private app subnets (for EC2)
- Private data subnets (for Aurora)
- 1 NAT Gateway per AZ (HA, but expensive — see cost tips in README)
- VPC Flow Logs to CloudWatch

## Security

- ALB SG: HTTP/HTTPS from anywhere
- App SG: 8080 only from ALB SG, SSH from VPC
- DB SG: 3306 only from App SG (+ cross-region CIDR for Aurora Global DB)
- All S3 buckets: Block Public Access enabled
- SSE-S3 encryption on all buckets
- IAM roles follow least privilege
- EC2 instances use SSM Managed Instance role (no SSH keys needed)

## Monitoring

- CloudWatch dashboards in both regions (ALB requests, latency, ASG capacity, RDS connections)
- Alarms:
  - ALB 5xx errors > 10/min
  - ALB response time > 2s
  - Unhealthy hosts > 0
  - RDS CPU > 80%
  - RDS connections > 150
  - Route 53 health check failures
- SNS topic for alarm notifications (email subscription)
- CloudWatch Logs: VPC flow logs, app logs, Aurora logs (error/general/slow query)

## State Management

Terraform state is stored in S3 with DynamoDB locking. Each region has its own state file:

```
s3://your-tfstate-bucket-us-east-1/primary/terraform.tfstate
s3://your-tfstate-bucket-us-east-1/global/route53/terraform.tfstate
s3://your-tfstate-bucket-eu-west-1/dr/terraform.tfstate
```

This separation allows each region to be applied independently. Cross-region references (like the Aurora global cluster ID) are passed manually via variables.

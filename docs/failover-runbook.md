# Failover Runbook

This is the step-by-step procedure for failing over from primary (us-east-1) to DR (eu-west-1).

Use this runbook during:
- A real regional outage
- A planned failover (e.g., primary region maintenance)
- A DR drill (quarterly recommended)

## Roles

- **Incident Commander (IC)**: Makes go/no-go decisions, coordinates
- **DR Operator**: Runs the failover scripts, verifies each step
- **Comms Lead**: Notifies stakeholders, updates status page
- **App Owner**: Verifies application behavior post-failover

## Pre-Failover Checklist

Before starting, verify:

- [ ] The primary region is actually down (not just a single AZ or transient blip)
- [ ] The DR region is healthy: `./scripts/health_check.sh`
- [ ] On-call team is notified
- [ ] Stakeholders are notified (status page updated)
- [ ] Recent Aurora backups exist (in case promotion corrupts data — rare but possible)
- [ ] You have AWS Console access to both regions
- [ ] You have SSH or SSM access to DR EC2 instances for debugging

## Failover Procedure

### Step 1: Verify DR is ready

```bash
./scripts/failover.sh --verify-only
```

Expected output:
- DR ASG has 1+ healthy instances
- DR Aurora cluster is `available`
- DR ALB is reachable on `/health`

If any check fails, **stop**. Do not failover to a broken DR.

### Step 2: Promote Aurora secondary

```bash
./scripts/promote_aurora.sh
```

This will:
1. Detach the DR cluster from the global cluster
2. Wait for promotion (typically 1-2 minutes)
3. Verify the DR cluster is now a standalone primary

Expected output:
```
[OK] Aurora cluster promoted in 67s
[OK] Cluster is now a standalone primary
New primary endpoint: dr-aurora-secondary.cluster-xxx.eu-west-1.rds.amazonaws.com
```

**Note the new endpoint** — you'll need it if the app doesn't auto-detect.

### Step 3: Scale DR ASG up

```bash
./scripts/scale_asg.sh eu-west-1 dr-asg 3 3 6
```

This scales the ASG from 1 → 3 instances. Takes 3-5 minutes.

Expected output:
```
Scaling ASG: dr-asg in eu-west-1
  Desired: 3
  Min:     3
  Max:     6
Updated. Waiting for capacity to be reached...
  InService: 1 / 3
  InService: 2 / 3
  InService: 3 / 3
Done.
```

### Step 4: Verify Route 53 has shifted

Route 53 should automatically detect the primary failure (3 consecutive health check failures = 30 seconds) and shift traffic to DR.

```bash
# Check what DNS is returning
dig +short app.yourdomain.com

# Should return the DR ALB DNS name, something like:
# dr-alb-xxx.eu-west-1.elb.amazonaws.com
```

If DNS hasn't shifted, check the Route 53 console — health checks might be passing due to a cached healthy response.

### Step 5: Verify application is working

```bash
# Hit the app through the domain
curl https://app.yourdomain.com/health
# Should return 200 with "region":"eu-west-1"

curl https://app.yourdomain.com/metadata
# Should show eu-west-1 region, DR environment
```

### Step 6: Monitor for issues

Watch for 15-30 minutes:
- CloudWatch dashboard (DR region): CPU, latency, error rate
- Application logs (CloudWatch Logs `/aws/ec2/app`)
- Aurora connections, replication lag (should be 0 — no replication after promotion)
- SNS alarm notifications

## Post-Failover

- [ ] Notify stakeholders that DR is serving traffic
- [ ] Document the incident start time and failover completion time
- [ ] Calculate actual RTO and RPO
- [ ] Begin planning failback (see below)

## Failback Procedure

Once the primary region (us-east-1) is operational again, you can fail back. This is more complex than failing over because:
1. The DR region now has the "source of truth" data (since promotion).
2. You need to re-establish replication in the opposite direction.
3. Then fail back to primary.

### Step 1: Verify primary region is healthy

- AWS Console shows us-east-1 as operational
- VPC, subnets, SGs, ALBs still exist (they should — Terraform-managed)
- ALB target groups exist but have no instances (ASG was likely stopped)

### Step 2: Re-establish Aurora Global Cluster

This is a multi-step manual process. See the [AWS docs](https://docs.aws.amazon.com/AmazonRDS/latest/AuroraUserGuide/aurora-global-database-disaster-recovery.html#aurora-global-database-disaster-recovery.LeastDisruptive).

High-level steps:
1. From the DR region (current primary), create a new global cluster:
   ```bash
   aws rds create-global-cluster --region eu-west-1 \
     --global-cluster-identifier primary-aurora-global \
     --source-db-cluster-identifier dr-aurora-secondary
   ```
2. In the primary region, create a new secondary cluster that joins the global cluster:
   ```bash
   aws rds create-db-cluster --region us-east-1 \
     --db-cluster-identifier primary-aurora-primary \
     --global-cluster-identifier primary-aurora-global \
     --engine aurora-mysql \
     --db-subnet-group-name primary-db-subnet-group \
     --vpc-security-group-ids <primary-db-sg-id>
   ```
3. Wait for replication to catch up (check `AuroraReplicaLag` metric — should be < 1s).

### Step 3: Scale primary ASG back up

```bash
./scripts/scale_asg.sh us-east-1 primary-asg 3 3 10
```

### Step 4: Promote primary back to writer

```bash
# From the primary region, promote the new secondary to be the writer
aws rds delete-from-global-cluster --region us-east-1 \
  --global-cluster-identifier primary-aurora-global \
  --db-cluster-identifier primary-aurora-primary
```

### Step 5: Wait for Route 53 to shift back

Route 53 will detect that primary is now healthy (ALB has healthy targets) and shift traffic back automatically. This takes ~30 seconds.

### Step 6: Scale DR ASG back down (warm standby)

```bash
./scripts/scale_asg.sh eu-west-1 dr-asg 1 1 6
```

### Step 7: Re-establish Aurora global cluster (in original direction)

Now the primary is the writer again. To restore the original DR setup:

1. Create a new global cluster in us-east-1 with primary as source.
2. Join DR cluster to it as a secondary.
3. Verify replication lag is < 1s.

### Step 8: Update Terraform state

Because you've manually modified Aurora, your Terraform state is now out of sync. Run:

```bash
cd environments/primary
terraform refresh

cd ../dr
terraform refresh
```

Then run `terraform plan` — should show no changes (or minor diffs that you can ignore).

## Decision Tree: When to Failover

```
Is the primary region down?
├── No → Don't failover. Investigate the alert.
└── Yes → Is it a single AZ or the whole region?
    ├── Single AZ → AWS will auto-recover. Wait 5-10 minutes.
    └── Whole region → Is the outage expected to last > 15 minutes?
        ├── No → Wait. Failover takes ~5 min, failback takes hours.
        └── Yes → INITIATE FAILOVER
```

## Communication Templates

### Initial notification (to stakeholders)

```
[INCIDENT] Primary region (us-east-1) is down. Initiating failover to DR (eu-west-1).

Estimated RTO: 5 minutes
Estimated RPO: < 1 second (Aurora replication was healthy)

Next update in 5 minutes or when failover is complete.
```

### Failover complete

```
[RESOLVED] Failover to DR region complete. App is serving traffic from eu-west-1.

Actual RTO: X minutes
Actual RPO: X seconds

We will continue serving from DR until primary region is verified stable.
Failback will be scheduled and announced separately.
```

### Failback complete

```
[RESOLVED] Failback to primary region complete. App is serving traffic from us-east-1.

DR region has been restored to warm standby state.

Postmortem will be scheduled within 48 hours.
```

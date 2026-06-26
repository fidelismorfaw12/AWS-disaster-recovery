#!/usr/bin/env bash
########################################################################################################################
# failback.sh - Reverse failover to restore primary region
#
# After a failover, DR is now the primary. This script:
#   1. Re-establishes Aurora Global Cluster with the new primary in DR
#   2. Creates a new secondary in us-east-1
#   3. Scales primary (us-east-1) ASG back up
#   4. Once replication is healthy, scales DR back down and Route 53 shifts back
#
# WARNING: This is a complex operation. Test thoroughly in a non-prod env first.
########################################################################################################################

set -euo pipefail

PRIMARY_REGION="us-east-1"
DR_REGION="eu-west-1"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log()   { echo -e "${BLUE}[$(date +'%H:%M:%S')]${NC} $*"; }
ok()    { echo -e "${GREEN}[OK]${NC} $*"; }
warn()  { echo -e "${YELLOW}[WARN]${NC} $*"; }
err()   { echo -e "${RED}[ERR]${NC} $*" >&2; }

log "=== AWS DR Failback Procedure ==="
echo ""
warn "This script performs a failback from DR to the original primary region."
warn "Requirements:"
warn "  - Original primary region ($PRIMARY_REGION) must be operational"
warn "  - All VPC, subnets, SGs, ALBs must still exist in $PRIMARY_REGION"
warn "  - DR Aurora cluster must be healthy and serving traffic"
echo ""
read -p "Have you confirmed all requirements? (yes/no): " CONFIRM
[[ "$CONFIRM" != "yes" ]] && { log "Aborted"; exit 0; }

# Step 1: Scale primary region ASG back up
log "Step 1: Scaling primary ASG back up..."
aws autoscaling update-auto-scaling-group \
  --region "$PRIMARY_REGION" \
  --auto-scaling-group-name "primary-asg" \
  --min-size 3 \
  --desired-capacity 3 \
  --max-size 10
ok "Primary ASG scaling up. Waiting for InService instances..."

while true; do
  COUNT=$(aws autoscaling describe-auto-scaling-groups \
    --region "$PRIMARY_REGION" \
    --auto-scaling-group-names "primary-asg" \
    --output json \
    | jq -r '[.AutoScalingGroups[0].Instances[] | select(.LifecycleState == "InService")] | length')
  log "  Primary InService instances: $COUNT / 3"
  [[ "$COUNT" -ge 3 ]] && break
  sleep 30
done
ok "Primary region has 3 healthy instances"

# Step 2: Re-establish Aurora Global Cluster
# (This is a complex operation - refer to the AWS docs for full procedure)
echo ""
log "Step 2: Re-establishing Aurora Global Cluster..."
warn "This step requires manual intervention. Refer to the failback runbook."
warn "AWS CLI command (run from DR region):"
echo ""
echo "  aws rds create-global-cluster --region $DR_REGION \\"
echo "    --global-cluster-identifier primary-aurora-global \\"
echo "    --source-db-cluster-identifier dr-aurora-secondary"
echo ""
warn "Then create a new secondary in the primary region:"
echo ""
echo "  aws rds create-db-cluster --region $PRIMARY_REGION \\"
echo "    --db-cluster-identifier primary-aurora-primary \\"
echo "    --global-cluster-identifier primary-aurora-global \\"
echo "    --engine aurora-mysql \\"
echo "    --db-subnet-group-name primary-db-subnet-group \\"
echo "    --vpc-security-group-ids <primary-db-sg-id>"
echo ""

log "Step 3: Once replication is re-established and primary is healthy,"
log "        Route 53 will automatically shift traffic back to the primary region."
log "        Then scale DR ASG back down to 1 instance (warm standby)."

echo ""
ok "Failback setup initiated. Complete the manual Aurora steps above."

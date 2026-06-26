#!/usr/bin/env bash
########################################################################################################################
# failover.sh - Manual disaster recovery failover script
#
# This script performs a controlled failover from primary (us-east-1) to DR (eu-west-1).
# Use this when:
#   - Primary region is down (Route 53 should auto-fail, but you want to manually verify)
#   - You're doing a DR drill
#   - You need to do a planned failover for maintenance
#
# Steps:
#   1. Verify DR region is healthy
#   2. Promote Aurora secondary cluster to primary (breaks replication, ~1 minute)
#   3. Scale DR ASG from 1 to 3 instances
#   4. Verify DR ALB is serving traffic
#   5. Route 53 auto-detects primary failure and shifts traffic (or do it manually here)
#
# Usage: ./failover.sh [--verify-only]
########################################################################################################################

set -euo pipefail

# Configuration
PRIMARY_REGION="us-east-1"
DR_REGION="eu-west-1"
DR_ASG_NAME="${DR_ASG_NAME:-dr-asg}"
GLOBAL_CLUSTER_ID="${GLOBAL_CLUSTER_ID:-primary-aurora-global}"
DR_CLUSTER_ID="${DR_CLUSTER_ID:-dr-aurora-secondary}"
SCALE_TO="${SCALE_TO:-3}"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

log()   { echo -e "${BLUE}[$(date +'%H:%M:%S')]${NC} $*"; }
ok()    { echo -e "${GREEN}[OK]${NC} $*"; }
warn()  { echo -e "${YELLOW}[WARN]${NC} $*"; }
err()   { echo -e "${RED}[ERR]${NC} $*" >&2; }

VERIFY_ONLY=false
[[ "${1:-}" == "--verify-only" ]] && VERIFY_ONLY=true

log "=== AWS Disaster Recovery Failover ==="
log "Primary region: $PRIMARY_REGION"
log "DR region:      $DR_REGION"
log "Mode:           $([[ $VERIFY_ONLY == true ]] && echo 'VERIFY ONLY' || echo 'FAILOVER')"
echo ""

# Step 1: Verify DR region is healthy
log "Step 1: Verifying DR region health..."

DR_ASG_DESC=$(aws autoscaling describe-auto-scaling-groups \
  --region "$DR_REGION" \
  --auto-scaling-group-names "$DR_ASG_NAME" \
  --output json)

DR_INSTANCES=$(echo "$DR_ASG_DESC" | jq -r '.AutoScalingGroups[0].Instances | length')
DR_HEALTHY=$(echo "$DR_ASG_DESC" | jq -r '[.AutoScalingGroups[0].Instances[] | select(.HealthStatus == "Healthy")] | length')

log "DR ASG instances: $DR_INSTANCES total, $DR_HEALTHY healthy"

if [[ "$DR_HEALTHY" -lt 1 ]]; then
  err "DR region has no healthy instances - cannot failover"
  exit 1
fi
ok "DR region has $DR_HEALTHY healthy instance(s)"

# Verify DR Aurora cluster
DR_CLUSTER=$(aws rds describe-db-clusters \
  --region "$DR_REGION" \
  --db-cluster-identifier "$DR_CLUSTER_ID" \
  --output json)

DR_CLUSTER_STATUS=$(echo "$DR_CLUSTER" | jq -r '.DBClusters[0].Status')
log "DR Aurora cluster status: $DR_CLUSTER_STATUS"

if [[ "$DR_CLUSTER_STATUS" != "available" ]]; then
  err "DR Aurora cluster is not available (status: $DR_CLUSTER_STATUS)"
  exit 1
fi
ok "DR Aurora cluster is available"

if [[ "$VERIFY_ONLY" == true ]]; then
  log "Verify-only mode: skipping failover steps"
  ok "DR region is ready for failover"
  exit 0
fi

# Step 2: Promote Aurora secondary to primary
echo ""
log "Step 2: Promoting Aurora secondary cluster to primary..."
warn "This will disconnect the global cluster and make DR the new primary."
warn "This action cannot be undone. Re-establishing replication requires manual setup."
read -p "Continue? (yes/no): " CONFIRM
if [[ "$CONFIRM" != "yes" ]]; then
  log "Aborted by user"
  exit 0
fi

# Detach the secondary cluster from the global cluster (this promotes it to standalone primary)
log "Detaching $DR_CLUSTER_ID from global cluster $GLOBAL_CLUSTER_ID..."
aws rds delete-from-global-cluster \
  --region "$DR_REGION" \
  --global-cluster-identifier "$GLOBAL_CLUSTER_ID" \
  --db-cluster-identifier "$DR_CLUSTER_ID"

# Wait for promotion to complete
log "Waiting for cluster to be promoted (this usually takes 1-2 minutes)..."
aws rds wait db-cluster-available \
  --region "$DR_REGION" \
  --db-cluster-identifier "$DR_CLUSTER_ID"
ok "Aurora secondary cluster promoted to primary"

# Step 3: Scale DR ASG up
echo ""
log "Step 3: Scaling DR ASG from 1 to $SCALE_TO instances..."
aws autoscaling update-auto-scaling-group \
  --region "$DR_REGION" \
  --auto-scaling-group-name "$DR_ASG_NAME" \
  --min-size "$SCALE_TO" \
  --desired-capacity "$SCALE_TO" \
  --max-size 6

ok "DR ASG scaled up. Waiting for instances to come online..."
log "This will take 3-5 minutes for new instances to register with the ALB."

# Wait for instances to be InService
log "Waiting for ASG to reach desired capacity..."
while true; do
  DR_ASG_DESC=$(aws autoscaling describe-auto-scaling-groups \
    --region "$DR_REGION" \
    --auto-scaling-group-names "$DR_ASG_NAME" \
    --output json)
  IN_SERVICE=$(echo "$DR_ASG_DESC" | jq -r '[.AutoScalingGroups[0].Instances[] | select(.LifecycleState == "InService")] | length')
  log "  InService instances: $IN_SERVICE / $SCALE_TO"
  if [[ "$IN_SERVICE" -ge "$SCALE_TO" ]]; then
    break
  fi
  sleep 30
done
ok "All $SCALE_TO instances are InService"

# Step 4: Verify DR ALB is serving traffic
echo ""
log "Step 4: Verifying DR ALB is serving traffic..."

DR_ALB_DNS=$(aws elbv2 describe-load-balancers \
  --region "$DR_REGION" \
  --names "dr-alb" \
  --output json \
  | jq -r '.LoadBalancers[0].DNSName')

if [[ -z "$DR_ALB_DNS" || "$DR_ALB_DNS" == "null" ]]; then
  warn "Could not find DR ALB - skipping traffic test"
else
  log "Testing DR ALB at http://$DR_ALB_DNS/health"
  sleep 10
  HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" "http://$DR_ALB_DNS/health" || echo "000")
  if [[ "$HTTP_CODE" == "200" ]]; then
    ok "DR ALB is serving traffic (HTTP 200)"
  else
    warn "DR ALB returned HTTP $HTTP_CODE - may need more time to warm up"
  fi
fi

# Step 5: Route 53 should auto-detect primary failure and shift traffic
echo ""
log "Step 5: Route 53 failover status..."
log "Route 53 health checks should detect primary failure automatically."
log "Check the Route 53 console to verify traffic is being served from DR."
log "Manual DNS check:"
log "  dig app.yourdomain.com +short"
log "  Should resolve to the DR ALB ($DR_ALB_DNS)"

echo ""
ok "=== Failover complete ==="
warn "NEXT STEPS:"
warn "  1. Verify application is functioning in DR region"
warn "  2. Monitor CloudWatch dashboards for issues"
warn "  3. Plan failback procedure once primary region is restored"
warn "  4. Update your incident postmortem"

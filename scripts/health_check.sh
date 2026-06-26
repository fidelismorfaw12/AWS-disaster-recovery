#!/usr/bin/env bash
########################################################################################################################
# health_check.sh - Continuous health monitoring of both regions
# Use during a DR incident or daily operations check.
########################################################################################################################

set -euo pipefail

PRIMARY_REGION="${PRIMARY_REGION:-us-east-1}"
DR_REGION="${DR_REGION:-eu-west-1}"
PRIMARY_ASG="${PRIMARY_ASG:-primary-asg}"
DR_ASG="${DR_ASG:-dr-asg}"
PRIMARY_CLUSTER="${PRIMARY_CLUSTER:-primary-aurora-primary}"
DR_CLUSTER="${DR_CLUSTER:-dr-aurora-secondary}"

GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
NC='\033[0m'

check_asg() {
  local region=$1
  local asg_name=$2
  local label=$3

  local desc
  desc=$(aws autoscaling describe-auto-scaling-groups \
    --region "$region" \
    --auto-scaling-group-names "$asg_name" \
    --output json 2>/dev/null || echo "{}")

  if [[ "$desc" == "{}" ]]; then
    echo -e "  ${RED}✗${NC} $label ASG: not found"
    return
  fi

  local total healthy
  total=$(echo "$desc" | jq -r '.AutoScalingGroups[0].Instances | length')
  healthy=$(echo "$desc" | jq -r '[.AutoScalingGroups[0].Instances[] | select(.HealthStatus == "Healthy")] | length')
  local color=$GREEN
  [[ "$healthy" -lt "$total" ]] && color=$YELLOW
  [[ "$healthy" -eq 0 ]] && color=$RED
  echo -e "  ${color}●${NC} $label ASG: $healthy/$total healthy"
}

check_aurora() {
  local region=$1
  local cluster_id=$2
  local label=$3

  local desc
  desc=$(aws rds describe-db-clusters \
    --region "$region" \
    --db-cluster-identifier "$cluster_id" \
    --output json 2>/dev/null || echo "{}")

  if [[ "$desc" == "{}" || "$(echo "$desc" | jq -r '.DBClusters | length')" -eq 0 ]]; then
    echo -e "  ${RED}✗${NC} $label Aurora: not found"
    return
  fi

  local status
  status=$(echo "$desc" | jq -r '.DBClusters[0].Status')
  local color=$GREEN
  [[ "$status" != "available" ]] && color=$RED
  echo -e "  ${color}●${NC} $label Aurora: $status"

  # Show replication lag if it's a global cluster
  local lag
  lag=$(echo "$desc" | jq -r '.DBClusters[0].ReadReplicaIdentifiers // [] | length')
  if [[ "$lag" -gt 0 ]]; then
    echo -e "     ↳ Has $lag read replica(s)"
  fi
}

check_alb() {
  local region=$1
  local alb_name=$2
  local label=$3

  local desc
  desc=$(aws elbv2 describe-load-balancers \
    --region "$region" \
    --names "$alb_name" \
    --output json 2>/dev/null || echo "{}")

  if [[ "$desc" == "{}" || "$(echo "$desc" | jq -r '.LoadBalancers | length')" -eq 0 ]]; then
    echo -e "  ${RED}✗${NC} $label ALB: not found"
    return
  fi

  local state dns
  state=$(echo "$desc" | jq -r '.LoadBalancers[0].State.Code')
  dns=$(echo "$desc" | jq -r '.LoadBalancers[0].DNSName')
  local color=$GREEN
  [[ "$state" != "active" ]] && color=$RED
  echo -e "  ${color}●${NC} $label ALB: $state ($dns)"

  # Quick HTTP health check
  local http_code
  http_code=$(curl -s -o /dev/null -w "%{http_code}" --max-time 5 "http://$dns/health" || echo "000")
  if [[ "$http_code" == "200" ]]; then
    echo -e "     ↳ /health: ${GREEN}200 OK${NC}"
  else
    echo -e "     ↳ /health: ${RED}HTTP $http_code${NC}"
  fi
}

check_route53() {
  local record_name="${1:-app.yourdomain.com}"
  echo -e "  ${YELLOW}●${NC} Route 53 record: $record_name"
  echo -e "     ↳ resolves to: $(dig +short "$record_name" | head -1 || echo 'unresolved')"
}

echo "============================================================"
echo " AWS Disaster Recovery Health Check"
echo " $(date)"
echo "============================================================"
echo ""

echo "PRIMARY REGION ($PRIMARY_REGION):"
check_asg "$PRIMARY_REGION" "$PRIMARY_ASG" "Primary"
check_aurora "$PRIMARY_REGION" "$PRIMARY_CLUSTER" "Primary"
check_alb "$PRIMARY_REGION" "primary-alb" "Primary"
echo ""

echo "DR REGION ($DR_REGION):"
check_asg "$DR_REGION" "$DR_ASG" "DR"
check_aurora "$DR_REGION" "$DR_CLUSTER" "DR"
check_alb "$DR_REGION" "dr-alb" "DR"
echo ""

echo "DNS:"
check_route53 "${1:-app.yourdomain.com}"
echo ""

echo "============================================================"
echo " Health check complete"
echo "============================================================"

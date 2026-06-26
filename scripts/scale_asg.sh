#!/usr/bin/env bash
########################################################################################################################
# scale_asg.sh - Scale ASG up or down
# Used during failover to scale up DR, or during failback to scale back down.
########################################################################################################################

set -euo pipefail

if [[ $# -lt 3 ]]; then
  echo "Usage: $0 <region> <asg-name> <desired-capacity> [min-size] [max-size]"
  echo ""
  echo "Example: $0 eu-west-1 dr-asg 3 3 6"
  exit 1
fi

REGION=$1
ASG_NAME=$2
DESIRED=$3
MIN_SIZE=${4:-$DESIRED}
MAX_SIZE=${5:-$((DESIRED * 2))}

echo "Scaling ASG: $ASG_NAME in $REGION"
echo "  Desired: $DESIRED"
echo "  Min:     $MIN_SIZE"
echo "  Max:     $MAX_SIZE"
echo ""

aws autoscaling update-auto-scaling-group \
  --region "$REGION" \
  --auto-scaling-group-name "$ASG_NAME" \
  --min-size "$MIN_SIZE" \
  --desired-capacity "$DESIRED" \
  --max-size "$MAX_SIZE"

echo "Updated. Waiting for capacity to be reached..."

while true; do
  COUNT=$(aws autoscaling describe-auto-scaling-groups \
    --region "$REGION" \
    --auto-scaling-group-names "$ASG_NAME" \
    --output json \
    | jq -r '[.AutoScalingGroups[0].Instances[] | select(.LifecycleState == "InService")] | length')
  echo "  InService: $COUNT / $DESIRED"
  [[ "$COUNT" -ge "$DESIRED" ]] && break
  sleep 15
done

echo "Done."

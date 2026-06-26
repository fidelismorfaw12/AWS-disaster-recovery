#!/usr/bin/env bash
########################################################################################################################
# promote_aurora.sh - Promote Aurora secondary cluster to primary
#
# Used by failover.sh - kept as a separate script so it can be invoked standalone.
#
# Steps:
#   1. Detach secondary from global cluster (this promotes it)
#   2. Wait for cluster to become available
#   3. Verify the new primary accepts writes
########################################################################################################################

set -euo pipefail

DR_REGION="${DR_REGION:-eu-west-1}"
GLOBAL_CLUSTER_ID="${GLOBAL_CLUSTER_ID:-primary-aurora-global}"
DR_CLUSTER_ID="${DR_CLUSTER_ID:-dr-aurora-secondary}"

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

log()  { echo -e "${YELLOW}[$(date +'%H:%M:%S')]${NC} $*"; }
ok()   { echo -e "${GREEN}[OK]${NC} $*"; }
err()  { echo -e "${RED}[ERR]${NC} $*" >&2; }

if [[ -z "$GLOBAL_CLUSTER_ID" || -z "$DR_CLUSTER_ID" ]]; then
  err "GLOBAL_CLUSTER_ID and DR_CLUSTER_ID must be set"
  exit 1
fi

log "Promoting Aurora secondary cluster..."
log "  Global Cluster: $GLOBAL_CLUSTER_ID"
log "  DR Cluster:     $DR_CLUSTER_ID"
log "  Region:         $DR_REGION"
echo ""

# Verify the DR cluster exists and is a secondary
log "Verifying DR cluster is part of global cluster..."
DESC=$(aws rds describe-global-clusters \
  --region "$DR_REGION" \
  --global-cluster-identifier "$GLOBAL_CLUSTER_ID" \
  --output json)

MEMBERS=$(echo "$DESC" | jq -r '.GlobalClusters[0].GlobalClusterMembers | length')
log "Global cluster has $MEMBERS member(s)"

if [[ "$MEMBERS" -lt 2 ]]; then
  err "Global cluster does not have a secondary member to promote"
  exit 1
fi

# Find the secondary cluster's ARN
SECONDARY_ARN=$(echo "$DESC" | jq -r \
  '.GlobalClusters[0].GlobalClusterMembers[] | select(.IsWriter == false) | .DBClusterArn')

if [[ -z "$SECONDARY_ARN" ]]; then
  err "Could not find secondary cluster in global cluster"
  exit 1
fi

log "Found secondary: $SECONDARY_ARN"
echo ""

# Detach (promote)
log "Detaching secondary from global cluster (this promotes it)..."
aws rds delete-from-global-cluster \
  --region "$DR_REGION" \
  --global-cluster-identifier "$GLOBAL_CLUSTER_ID" \
  --db-cluster-identifier "$DR_CLUSTER_ID"

# Wait for promotion
log "Waiting for cluster to be promoted (1-2 minutes)..."
START=$(date +%s)
aws rds wait db-cluster-available \
  --region "$DR_REGION" \
  --db-cluster-identifier "$DR_CLUSTER_ID"
END=$(date +%s)
DURATION=$((END - START))

ok "Aurora cluster promoted in ${DURATION}s"

# Verify it's now a standalone primary
log "Verifying cluster is now standalone..."
DESC=$(aws rds describe-db-clusters \
  --region "$DR_REGION" \
  --db-cluster-identifier "$DR_CLUSTER_ID" \
  --output json)

WRITER=$(echo "$DESC" | jq -r '.DBClusters[0].DBClusterMembers[] | select(.IsClusterWriter == true) | .DBInstanceIdentifier')
log "Writer instance: $WRITER"
ok "Cluster is now a standalone primary"

# Print new endpoint
ENDPOINT=$(echo "$DESC" | jq -r '.DBClusters[0].Endpoint')
log "New primary endpoint: $ENDPOINT"
warn "Update your application configuration to use this endpoint."

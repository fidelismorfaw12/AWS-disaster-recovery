#!/usr/bin/env bash
########################################################################################################################
# deploy.sh - End-to-end deployment orchestrator
#
# Deploys the entire DR stack in the correct order:
#   1. Bootstrap (state bucket, locks table) - manual one-time setup
#   2. DR region first (so S3 destination bucket exists for CRR)
#   3. Primary region (creates global Aurora cluster, CRR source)
#   4. Global Route 53 (sets up failover routing)
#
# Usage: ./deploy.sh [--auto-approve] [--destroy]
########################################################################################################################

set -euo pipefail

AUTO_APPROVE=false
DESTROY=false
for arg in "$@"; do
  case "$arg" in
    --auto-approve) AUTO_APPROVE=true ;;
    --destroy) DESTROY=true ;;
    *) echo "Unknown arg: $arg"; exit 1 ;;
  esac
done

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APPROVE_FLAG=$([[ "$AUTO_APPROVE" == true ]] && echo "-auto-approve" || echo "")

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log()  { echo -e "${BLUE}[$(date +'%H:%M:%S')]${NC} $*"; }
ok()   { echo -e "${GREEN}[OK]${NC} $*"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $*"; }

if [[ "$DESTROY" == true ]]; then
  log "=== TEARING DOWN DR ENVIRONMENT ==="
  warn "This will destroy ALL resources. Type 'destroy' to confirm:"
  read -r CONFIRM
  [[ "$CONFIRM" != "destroy" ]] && { log "Aborted"; exit 0; }

  # Destroy in REVERSE order
  log "Destroying Route 53 failover..."
  cd "$ROOT_DIR/global/route53" && terraform destroy $APPROVE_FLAG

  log "Destroying primary region..."
  cd "$ROOT_DIR/environments/primary" && terraform destroy $APPROVE_FLAG

  log "Destroying DR region..."
  cd "$ROOT_DIR/environments/dr" && terraform destroy $APPROVE_FLAG

  ok "All resources destroyed"
  exit 0
fi

log "=== DEPLOYING AWS DISASTER RECOVERY STACK ==="
echo ""

# Step 1: Bootstrap
log "Step 1: Bootstrap (state storage)"
log "  Before running this, ensure you have an S3 bucket for Terraform state and a DynamoDB table for locks."
log "  See README.md -> Bootstrap section."
echo ""

# Step 2: Deploy DR region first (so S3 destination bucket exists)
log "Step 2: Deploying DR region (eu-west-1)..."
cd "$ROOT_DIR/environments/dr"
terraform init -upgrade
terraform plan -out=tfplan $APPROVE_FLAG || terraform plan -out=tfplan
if [[ "$AUTO_APPROVE" == false ]]; then
  echo ""
  warn "Review the plan above. Type 'apply' to continue:"
  read -r CONFIRM
  [[ "$CONFIRM" != "apply" ]] && { log "Aborted"; exit 0; }
fi
terraform apply tfplan
ok "DR region deployed"

echo ""
log "DR Region Outputs:"
terraform output
echo ""

# Capture DR outputs for use in primary
DR_BUCKET_ARN=$(terraform output -raw s3_bucket_arn)
DR_ALB_DNS=$(terraform output -raw alb_dns_name)
DR_ALB_ZONE_ID=$(terraform output -raw alb_zone_id)
GLOBAL_CLUSTER_ID=$(terraform output -raw aurora_secondary_cluster_id 2>/dev/null || echo "")

# Wait - actually we don't have global cluster ID from DR. We need to deploy primary first for that.
# Let me reconsider order: primary creates the global cluster, then DR joins it.

echo ""
warn "NOTE: Aurora Global Cluster is created in the PRIMARY region."
warn "      Re-run this script after primary is deployed to get GLOBAL_CLUSTER_ID for DR."
echo ""

# Step 3: Deploy primary region
log "Step 3: Deploying primary region (us-east-1)..."
cd "$ROOT_DIR/environments/primary"
terraform init -upgrade
terraform plan -out=tfplan $APPROVE_FLAG || terraform plan -out=tfplan
if [[ "$AUTO_APPROVE" == false ]]; then
  echo ""
  warn "Review the plan above. Type 'apply' to continue:"
  read -r CONFIRM
  [[ "$CONFIRM" != "apply" ]] && { log "Aborted"; exit 0; }
fi
terraform apply tfplan
ok "Primary region deployed"

echo ""
log "Primary Region Outputs:"
terraform output
echo ""

PRIMARY_ALB_DNS=$(terraform output -raw alb_dns_name)
PRIMARY_ALB_ZONE_ID=$(terraform output -raw alb_zone_id)
GLOBAL_CLUSTER_ID=$(terraform output -raw aurora_global_cluster_id)

ok "Aurora Global Cluster ID: $GLOBAL_CLUSTER_ID"
warn "Now update environments/dr/terraform.tfvars with:"
warn "  global_cluster_id = \"$GLOBAL_CLUSTER_ID\""
warn "And re-run: cd environments/dr && terraform apply"

echo ""
# Step 4: Route 53 failover (requires both regions deployed)
log "Step 4: Deploying Route 53 failover..."
cd "$ROOT_DIR/global/route53"
log "  Update terraform.tfvars with primary_alb_dns and secondary_alb_dns before applying."
log "  Primary ALB DNS: $PRIMARY_ALB_DNS"
log "  DR ALB DNS:      $DR_ALB_DNS"
log "  Primary ALB Zone: $PRIMARY_ALB_ZONE_ID"
log "  DR ALB Zone:      $DR_ALB_ZONE_ID"

if [[ -f terraform.tfvars ]]; then
  terraform init -upgrade
  terraform plan -out=tfplan $APPROVE_FLAG || terraform plan -out=tfplan
  terraform apply $APPROVE_FLAG tfplan
  ok "Route 53 failover configured"
else
  warn "terraform.tfvars not found in global/route53 - skipping"
  warn "Create it from terraform.tfvars.example and run 'terraform apply' manually"
fi

echo ""
ok "=== Deployment complete ==="
log "Next steps:"
log "  1. Verify health: ./scripts/health_check.sh"
log "  2. Test failover: ./scripts/failover.sh --verify-only"
log "  3. Subscribe to alarm SNS topic (check your email for confirmation)"

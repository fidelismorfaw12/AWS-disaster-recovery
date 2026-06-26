#######################################################################################################################
# GLOBAL S3 REPLICATION SETUP HELPER
# Cross-region replication between the primary and DR buckets is configured
# inside the primary environment's S3 module (enable_crr = true).
# This file is documentation only - it does NOT create resources.
#
# The actual CRR configuration happens in:
#   environments/primary/main.tf -> module "s3"
#     -> ../../modules/s3/main.tf -> aws_s3_bucket_replication_configuration
#
# For CRR to work, BOTH buckets must:
#   1. Have versioning enabled (handled in s3 module)
#   2. Have a replication IAM role (handled in s3 module)
#   3. The destination bucket must have a bucket policy allowing the source account
#      to replicate objects (this is the only manual step)
#
# Apply the DR region FIRST so the destination bucket exists, then apply primary.
#######################################################################################################################

# This file intentionally has no resources - it's documentation.
# The actual replication is configured in the primary environment's S3 module.

terraform {
  required_version = ">= 1.5.0"
}

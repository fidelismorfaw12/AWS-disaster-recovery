# AWS Disaster Recovery — Project Tree

```
aws-disaster-recovery/
│
├── README.md                          # Project overview, quick start, problems faced
├── .gitignore
│
├── modules/                           # Reusable Terraform modules (one per AWS resource type)
│   ├── vpc/
│   │   ├── main.tf                    # VPC, subnets, IGW, NAT GW, route tables, flow logs
│   │   ├── variables.tf
│   │   └── outputs.tf
│   │
│   ├── security_groups/
│   │   ├── main.tf                    # ALB, app, DB security groups
│   │   ├── variables.tf
│   │   └── outputs.tf
│   │
│   ├── alb/
│   │   ├── main.tf                    # Application Load Balancer, target group, listeners
│   │   ├── variables.tf
│   │   └── outputs.tf
│   │
│   ├── asg/
│   │   ├── main.tf                    # Launch Template, ASG, scaling policies, IAM role
│   │   ├── variables.tf
│   │   └── outputs.tf
│   │
│   ├── aurora/
│   │   ├── main.tf                    # Aurora Global Cluster, primary/secondary, param group
│   │   ├── variables.tf
│   │   └── outputs.tf
│   │
│   ├── s3/
│   │   ├── main.tf                    # S3 bucket, versioning, CRR, lifecycle, CORS
│   │   ├── variables.tf
│   │   └── outputs.tf
│   │
│   ├── route53/
│   │   ├── main.tf                    # Failover routing, health checks, alarms
│   │   ├── variables.tf
│   │   └── outputs.tf
│   │
│   ├── cloudwatch/
│   │   ├── main.tf                    # SNS topic, alarms, dashboard
│   │   ├── variables.tf
│   │   └── outputs.tf
│   │
│   └── backup/
│       ├── main.tf                    # AWS Backup vault, plan, selection, IAM role
│       ├── variables.tf
│       └── outputs.tf
│
├── environments/                      # Per-region Terraform roots
│   ├── primary/                       # us-east-1 — full production
│   │   ├── main.tf                    # Composes all modules for primary
│   │   ├── variables.tf
│   │   ├── outputs.tf
│   │   ├── terraform.tfvars.example   # Copy to terraform.tfvars and edit
│   │   └── templates/
│   │       └── user_data.sh.tpl       # EC2 bootstrap script (installs Node app)
│   │
│   └── dr/                            # eu-west-1 — warm standby (scaled down)
│       ├── main.tf
│       ├── variables.tf
│       ├── outputs.tf
│       ├── terraform.tfvars.example
│       └── templates/
│           └── user_data.sh.tpl
│
├── global/                            # Cross-region resources (single state, applied last)
│   ├── route53/                       # DNS failover records (PRIMARY + SECONDARY)
│   │   ├── main.tf
│   │   ├── variables.tf
│   │   ├── outputs.tf
│   │   └── terraform.tfvars.example
│   │
│   ├── iam/                           # Failover automation role (for Lambda)
│   │   ├── main.tf
│   │   └── outputs.tf
│   │
│   └── s3_replication/                # Documentation of CRR (actual config in modules/s3)
│       └── main.tf
│
├── scripts/                           # Operational shell scripts
│   ├── deploy.sh                      # End-to-end deployment orchestrator
│   ├── failover.sh                    # Manual failover (verify → promote Aurora → scale ASG)
│   ├── failback.sh                    # Reverse failover (restore primary)
│   ├── promote_aurora.sh              # Promote DR Aurora secondary → primary
│   ├── scale_asg.sh                   # Scale ASG up/down
│   └── health_check.sh                # Multi-region health status
│
├── packer/                            # AMI build templates
│   └── app-ami.pkr.hcl                # Pre-bake app AMI in both regions
│
├── app/                               # Sample web application
│   ├── server.js                      # Node.js HTTP server with /health, /, /metadata
│   └── package.json
│
└── docs/
    ├── architecture.md                # Layer-by-layer architecture writeup
    └── failover-runbook.md            # Step-by-step failover procedure
```

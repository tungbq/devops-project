# AWS web application with Terraform

A repeatable AWS environment for a containerised web app, with staging and production from the same code.

## The problem

Infrastructure clicked together in the console cannot be reviewed or rebuilt, and staging slowly stops resembling production.

## What this delivers

- A network in two availability zones with public, private and database tiers
- ECS Fargate behind a load balancer, autoscaling, with automatic rollback of failed releases
- Encrypted PostgreSQL on RDS, with the password generated during apply, held in Secrets Manager and never written to state
- Security groups that only allow load balancer to app to database
- Alarms for server errors, unhealthy tasks and database load
- Production settings by one variable: a NAT gateway per zone, a standby database, longer backups, deletion protection, and HTTPS required

```mermaid
flowchart LR
  U[Users] --> L[Load balancer: public subnets]
  L --> T[Fargate tasks: private subnets]
  T --> D[(RDS PostgreSQL: database subnets)]
  S[Secrets Manager] -.-> T
  M[CloudWatch alarms] --> N[SNS email]
```

## Check it without an AWS account

```bash
terraform init -backend=false
terraform test      # mocked provider: checks the plan for both environments
```

## Deploy it

```bash
cp terraform.tfvars.example terraform.tfvars
terraform init && terraform plan -out=tfplan
terraform apply tfplan
```

This creates billable resources (NAT gateway, load balancer, database). Run `terraform destroy` when you finish trying it.

## Status and limits

Validated, tested with a mocked provider and scanned in CI. It has **not** been applied to a live AWS account. Before production: use the S3 backend in `versions.tf`, deploy from CI with OIDC, add a web application firewall, and review the accepted scanner findings marked in the code.

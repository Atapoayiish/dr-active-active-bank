# DR Active-Active for a Bank

## What This Project Does - Mama Style
One bank, two shops open at the same time.
Shop 1 in Ireland, Shop 2 in London. Both have the same bank book.
If Ireland shop closes, London shop is already open and customers don't lose money.

## What This Project Does - Tech Style
Active-Active Disaster Recovery pattern using cross-region database replication.
Primary DB in eu-west-1 replicates asynchronously to Secondary in eu-west-2.
On failure, secondary is promoted to standalone primary and Route 53 fails traffic over.
RPO: near-zero (replication lag < 1 sec in production).
RTO: minutes (promote + DNS failover).

## Architecture - Production (Real World)
Route 53 (Health Checks)
   |                |
eu-west-1         eu-west-2
ALB               ALB
EKS / EC2         EKS / EC2
Aurora Global     Aurora Global
Primary Cluster   Secondary Cluster

- Aurora Global Database: 1 Primary + 1 Secondary, continuous replication
- KMS Multi-Region Keys for encrypted replication
- Route 53 health-based routing
- Application tier deployed in both regions

## Architecture - Lab (This Repo)
eu-west-1 (Primary)          eu-west-2 (Secondary)
VPC 10.1.0.0/16              VPC 10.2.0.0/16
2 Subnets                    2 Subnets
RDS MySQL Primary            RDS MySQL Read Replica
db.t3.micro                  db.t3.micro

Lab uses RDS Cross-Region Read Replica to prove the SAME DR pattern without Aurora cost.
Same logic: replicate -> verify -> promote -> failover.

## Files
- main.tf - Providers for eu-west-1 + eu-west-2, 2 VPCs, 4 Subnets, 2 DB Subnet Groups, 2 Security Groups, Primary RDS + Cross-Region Replica

## How To Run It - Step By Step

### 1. Create folder and file
mkdir dr-active-active-bank; cd dr-active-active-bank; New-Item main.tf -ItemType File

### 2. Init
terraform init
Expected: Terraform has been successfully initialized!

### 3. Validate
terraform fmt; terraform validate
Expected: Success! The configuration is valid.

### 4. Plan
terraform plan
Expected: Plan: 12 to add, 0 to change, 0 to destroy.
If you see more than 12, STOP. You have extra resources.

### 5. Apply
terraform apply -auto-approve
Takes 10-15 mins. RDS Primary builds first, Replica builds second.
Expected: Apply complete! Resources: 12 added

### 6. Prove Replication Is Working
aws rds describe-db-instances --region eu-west-2 --db-instance-identifier dr-secondary-replica --query "DBInstances[0].[DBInstanceIdentifier,DBInstanceStatus,ReadReplicaSourceDBInstanceIdentifier]" --output text

Expected:
dr-secondary-replica    available       arn:aws:rds:eu-west-1:...:db:dr-primary-db

If you see the ARN, replication is working. If 3rd column is empty before you promote, replication is broken.

### 7. Failover Test - Promote
1. Console -> RDS -> Databases -> eu-west-2
2. Select dr-secondary-replica -> Actions -> Promote
3. Confirm Promote again
4. Wait for available

Verify promotion:
aws rds describe-db-instances --region eu-west-2 --db-instance-identifier dr-secondary-replica --query "DBInstances[0].[DBInstanceIdentifier,DBInstanceStatus,ReadReplicaSourceDBInstanceIdentifier]" --output text

Expected after promote:
dr-secondary-replica    available       None
None = Promoted. London is now independent. DR test PASSED.

### 8. Destroy - Do This Immediately After Test
terraform destroy -auto-approve
Expected: Destroy complete! Resources: 12 destroyed

## DO's and DON'Ts

### Real World - Production Bank - DO
- DO use Aurora Global Database, not RDS Read Replica, for <1 sec RPO
- DO use KMS Multi-Region Keys, not single-region keys, so replica can decrypt
- DO test failover every quarter, not only once
- DO use Route 53 health checks + automatic failover, not manual DNS change
- DO keep app tier in BOTH regions active, not standby, for true active-active
- DO monitor replication lag with CloudWatch alarm
- DO have a runbook: who promotes, who switches DNS, who notifies customers
- DO use Multi-AZ in each region + Global Database across regions
- DO encrypt backups and test restore from backup, not just replication

### Real World - Production Bank - DON'T
- DON'T promote replica without confirming primary is really down, or you get split-brain (two primaries writing different data)
- DON'T use same VPC CIDR in both regions, you will not be able to peer them later
- DON'T skip backup_retention, set it to 7-35 days in production, not 1
- DON'T make DB publicly accessible
- DON'T use weak password in production, use Secrets Manager
- DON'T assume replication = backup. Replication copies corruption too. Keep separate backups.
- DON'T failover without checking replication lag first

### Lab - Free Tier - DO
- DO use db.t3.micro, 20GB gp2, backup_retention_period = 1
- DO use terraform plan and check 12 to add before apply
- DO destroy immediately after promote test, 2 RDS running = double cost
- DO use different CIDRs: 10.1.0.0/16 primary, 10.2.0.0/16 secondary
- DO verify with CLI command, not just console green tick

### Lab - Free Tier - DON'T
- DON'T try Aurora Global Database on free tier, it is not free and will bill you
- DON'T leave replica running overnight to "test later"
- DON'T add NAT Gateway, ALB, EKS in lab unless you accept cost, they are not needed to prove DR pattern
- DON'T run terraform destroy with 0 destroyed and think it is clean, check console for leftover RDS
- DON'T use backup_retention_period = 7 in lab, it is not free-tier safe

## Cost
- Lab: 2 x db.t3.micro for ~30 mins = minimal, destroy immediately
- Production: Aurora Global Database = 2 clusters + storage + cross-region transfer, priced per hour. Not for free tier.

## Errors We Hit And What They Mean
- Promote vs Promote Read Replica: Same button. AWS renamed it in new console.
- After Promote you see backing-up then available: Normal. It takes a backup after promotion.
- terraform destroy shows 0 destroyed: Means terraform.tfstate was lost or you are in wrong folder. Check console manually.
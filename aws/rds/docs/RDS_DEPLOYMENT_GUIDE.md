# ZebraMart — AWS RDS PostgreSQL Deployment Guide

**Version:** 1.0  
**Environment:** Development  
**Deployment status:** Prepared — Not deployed  
**Project:** ZebraMart Data Engineering Pipeline

## 1. Purpose

This document defines the infrastructure, security, database deployment and verification requirements for migrating the ZebraMart PostgreSQL source system to Amazon RDS PostgreSQL.

The existing PostgreSQL CDC pipeline has been tested locally with Snowflake internal-stage ingestion. AWS deployment requires company approval, infrastructure access and additional integration testing.

## 2. Existing implementation

The current implementation includes:

- Five PostgreSQL business entity tables.
- Automatic source record versioning.
- Transactional trigger-based CDC.
- Extraction batch registration and tracking.
- Dependency-aware event extraction.
- Deterministic CSV generation.
- Snowflake Snowpipe ingestion through REST submission.
- Batch reconciliation and event acknowledgement.
- Duplicate processing prevention and manual restart recovery.
- Least-privilege database roles.

### Local test results

| Metric | Result |
|---|---:|
| Business entities | 5 |
| Initial INSERT events | 500 |
| UPDATE events | 25 |
| Total CDC events | 525 |
| Acknowledged events | 525 |
| Pending events | 0 |
| Registered deployment DDL files | 12 |
| Total DDL file size | 24,383 bytes |

## 3. Proposed AWS architecture

AWS RDS PostgreSQL → Transactional CDC → Python ETL runtime → Amazon S3 → Snowpipe auto-ingest → Snowflake RAW → STAGING → CURATED → Reconciliation and acknowledgement.

The AWS-hosted ETL runtime and S3-based processing integration require implementation and live testing.

## 4. Infrastructure requirements

| Component | Proposed configuration |
|---|---|
| AWS region | us-west-2 |
| Database engine | PostgreSQL |
| Engine version | Company approval required |
| Instance class | db.t4g.micro — development proposal |
| Storage | 20 GB GP3 |
| Storage encryption | Enabled |
| Public accessibility | Disabled |
| Multi-AZ | Disabled for proposed development environment |
| Backup retention | 7 days |
| Deletion protection | Enabled |
| Database port | 5432 |

These settings are provisional and must be reviewed against workload, availability and cost requirements.

## 5. Network requirements

- Company-approved VPC.
- Private database subnets.
- DB subnet group covering at least two Availability Zones.
- RDS security group permitting PostgreSQL traffic from the authorized ETL security group.
- Approved private developer access.
- HTTPS connectivity to required AWS and Snowflake services.
- No unrestricted public PostgreSQL access.

## 6. Database security

The implementation separates database ownership, application access and ETL access.

| Role | Responsibility |
|---|---|
| zebramart_owner | Database object ownership; NOLOGIN |
| zebramart_app | Authorized source data operations |
| zebramart_etl | Source reads, CDC extraction and batch control |

Application and ETL roles must not receive unnecessary administrative privileges.

Database credentials must not be stored in source code, Git repositories or shared logs.

AWS Secrets Manager is the proposed credential provider. Runtime secret retrieval remains to be implemented.

## 7. TLS configuration

AWS RDS connections must use:

- POSTGRES_DEPLOYMENT_TARGET=AWS_RDS
- POSTGRES_SSLMODE=verify-full
- Official AWS RDS CA certificate bundle.
- Approved RDS endpoint.
- Securely provisioned database credentials.

The PostgreSQL connection module rejects insecure SSL configurations when the deployment target is AWS_RDS.

Actual RDS certificate and hostname verification must be tested after infrastructure access is provided.

## 8. Database deployment sequence

| Order | Script |
|---:|---|
| 1 | 01_roles.sql |
| 2 | 02_database.sql |
| 3 | 03_schemas.sql |
| 4 | 04_business_tables.sql |
| 5 | 05_source_versioning.sql |
| 6 | 06_cdc_tables.sql |
| 7 | 07_cdc_triggers.sql |
| 8 | 08_extraction_control.sql |
| 9 | 09_extraction_views.sql |
| 10 | 10_permissions.sql |
| 11 | 11_extraction_candidates.sql |
| 12 | 12_extraction_integrity.sql |

All scripts are located in postgresql/ddl/.

The first two scripts use the maintenance database context. The remaining scripts use the ZebraMart target database.

Before execution:

- Review existing roles and database objects.
- Verify PostgreSQL version compatibility.
- Confirm authorized administrator permissions.
- Confirm ownership role membership and SET ROLE privileges.
- Provision application and ETL credentials securely.
- Establish backup and rollback procedures.
- Review all SQL scripts for RDS compatibility.

CREATE DATABASE must execute outside a transaction block.

The bootstrap scripts are intended for approved fresh deployments and must not be blindly executed against an existing database.

## 9. Deployment safety

The deployment manifest is configured in plan-only mode.

Automatic database creation, role creation, schema deployment, seed loading and pipeline execution remain disabled.

The deployment validator checks file availability, ordering, database context and selected safety requirements. It calculates SHA-256 checksums for the current SQL files.

Successful validation does not establish SQL correctness or successful deployment against a fresh database.

## 10. Verification commands

### Validate network security templates

`python aws/rds/scripts/validate_rds_security.py`

### Validate deployment plan

`python aws/rds/scripts/validate_deployment_plan.py`

### Verify PostgreSQL connectivity

`python aws/rds/scripts/verify_postgres_connection.py`

### Verify local CDC status

`python scripts/test_postgres_connection.py`

### Execute existing PostgreSQL pipeline

`python scripts/run_postgres_pipeline.py --all`

The pipeline execution command must not be used for the AWS S3 deployment until the AWS ingestion integration is implemented, configured and tested.

## 11. AWS deployment checklist

- [ ] Confirm RDS or alternative PostgreSQL hosting service.
- [ ] Obtain authorized AWS access.
- [ ] Confirm AWS account, region and environment.
- [ ] Review VPC and subnet architecture.
- [ ] Configure security groups.
- [ ] Provision or identify the approved database.
- [ ] Configure database roles and credentials.
- [ ] Obtain the official AWS RDS CA bundle.
- [ ] Configure runtime environment variables.
- [ ] Review and execute approved database deployment scripts.
- [ ] Verify TLS connectivity and database permissions.
- [ ] Configure S3 and Snowflake storage integration.
- [ ] Configure Snowpipe auto-ingest.
- [ ] Implement AWS S3 upload and monitoring integration.
- [ ] Execute controlled synthetic-data tests.
- [ ] Validate reconciliation and duplicate prevention.
- [ ] Verify failure recovery and monitoring.
- [ ] Obtain deployment approval.

## 12. Monitoring requirements

Monitor the following operational indicators:

- RDS CPU utilization.
- Database connections.
- Available storage.
- Available memory.
- CDC pending event count.
- Unfinished extraction batches.
- Batch processing duration.
- Snowpipe ingestion failures.
- Snowflake quarantine and rejection counts.
- Reconciliation failures.

CloudWatch and application-level alerting require configuration during deployment.

## 13. Known limitations

- No AWS resources have been created.
- Live RDS connectivity has not been tested.
- AWS Secrets Manager runtime integration is pending.
- AWS S3-based end-to-end pipeline execution is pending.
- Fresh database deployment using the complete DDL package has not been tested.
- PostgreSQL engine compatibility requires confirmation.
- Production workload sizing has not been established.
- Automatic retry and unattended authentication improvements remain pending.
- SCD Type 2 history is currently implemented for customers; the remaining four entities require implementation.

## 14. Deployment acceptance criteria

AWS deployment is considered complete only when:

1. Infrastructure and security controls are approved.
2. RDS TLS connectivity succeeds.
3. Database schemas, tables, triggers and permissions are verified.
4. Controlled source changes generate the expected CDC events.
5. Files are uploaded to S3 and automatically ingested through Snowpipe.
6. Snowflake processing completes successfully.
7. Source events reconcile with Snowflake records.
8. Event acknowledgements are recorded correctly.
9. Duplicate processing and restart recovery are tested.
10. Monitoring and operational documentation are approved.

## 15. Conclusion

ZebraMart has a locally tested PostgreSQL-to-Snowflake CDC pipeline and a prepared AWS deployment configuration.

The current AWS deliverables provide a foundation for controlled cloud deployment. They do not represent a completed or production-certified AWS implementation.
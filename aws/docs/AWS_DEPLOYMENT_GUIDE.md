# ZebraMart — AWS S3 and Snowpipe Deployment Guide

## 1. Overview

ZebraMart supports a tested internal Snowpipe ingestion channel and a planned AWS S3 event-driven ingestion channel.

Both channels are designed to reuse the existing Snowflake RAW delta, data quality, quarantine, orchestration, CURATED and ANALYTICS frameworks.

## 2. Deployment Status

- Internal Snowpipe ingestion: Tested.
- AWS infrastructure templates: Prepared.
- AWS channel configuration: Registered and inactive.
- Generic promotion V2: Candidate deployed; rejection and duplicate regression tests passed.
- Live AWS integration: Pending credentials and integration testing.

## 3. Architecture

PostgreSQL → Python Extraction → AWS S3 → S3 Event Notification → Snowflake-managed SQS → Snowpipe → AWS Landing → Controlled Promotion → RAW Delta → Orchestration → CURATED → ANALYTICS.

Invalid business records are routed to quarantine through the existing processing framework.

## 4. Prerequisites

- Company-approved AWS account access.
- AWS CLI or approved infrastructure deployment mechanism.
- AWS IAM administrative permissions.
- Approved S3 bucket name and region.
- Snowflake storage integration creation privileges.
- Existing ZebraMart Snowflake infrastructure.
- Approved encryption and retention policies.
- Python runtime with Boto3 and Snowflake Connector.

## 5. AWS Resource Configuration

| Resource | Name |
|---|---|
| Proposed region | us-west-2 |
| S3 bucket | zebramart-dev-ingestion-unique-suffix |
| IAM role | ZebraMartSnowflakeStorageRole |
| IAM policy | ZebraMartSnowflakeS3ReadPolicy |
| Storage integration | ZEBRAMART_S3_INTEGRATION |
| External stage | ZEBRAMART_S3_STAGE |
| Ingestion channel | AWS_S3 |

## 6. Deployment Sequence

1. Obtain approved AWS credentials.
2. Create the private S3 bucket.
3. Configure public access protection, encryption, versioning and object ownership.
4. Create the IAM role and attach the Snowflake read policy.
5. Configure separate Python uploader permissions.
6. Replace storage integration template placeholders.
7. Create the disabled Snowflake storage integration.
8. Retrieve the Snowflake IAM identity and external ID.
9. Configure the IAM trust relationship.
10. Enable the storage integration.
11. Create the external stage.
12. Verify stage accessibility.
13. Create five AWS landing tables.
14. Create five auto-ingest Snowpipes.
15. Retrieve actual SQS notification channel ARNs.
16. Configure S3 event notifications while preserving existing rules.
17. Upload controlled test CSV files.
18. Verify Snowpipe status, COPY_HISTORY and landing metadata.
19. Finalize AWS promotion metadata and duplicate detection rules.
20. Complete fresh-ingestion and failure-recovery regression tests.
21. Remove the AWS promotion safety gate only after approval.
22. Activate the AWS ingestion configuration.
23. Verify end-to-end processing.

## 7. Supported Entities

- CUSTOMERS
- RESTAURANTS
- FOOD_CATEGORIES
- MENU_ITEMS
- MENU_ITEM_PRICES

Each entity has a dedicated S3 prefix, Snowpipe and landing table.

## 8. Security Controls

- Block all public S3 access.
- Enable server-side encryption.
- Enable bucket versioning.
- Enforce bucket ownership.
- Apply least-privilege IAM policies.
- Separate uploader and Snowflake reader permissions.
- Do not commit credentials, private keys or populated environment files.
- Restrict access to customer personally identifiable information.

## 9. Validation Requirements

- Verify IAM role assumption.
- Verify external stage accessibility.
- Verify event notification delivery.
- Verify Snowpipe file loading.
- Reconcile expected and actual record counts.
- Verify file names and content keys.
- Verify checksum handling.
- Test duplicate files and renamed duplicate content.
- Test cross-channel duplicate detection.
- Verify quarantine handling.
- Verify batch auditing.
- Verify dependency-aware orchestration.
- Verify customer SCD Type 2 history.
- Verify failure recovery and rerun behavior.

## 10. Rollback Strategy

If AWS integration fails:

1. Stop new AWS uploads.
2. Pause affected AWS Snowpipes.
3. Disable AWS ingestion configuration.
4. Preserve landing data, manifests and audit records.
5. Reconcile outstanding batches before retrying.
6. Continue using the tested INTERNAL_REST channel.

Do not truncate or delete existing pipeline data during rollback.

## 11. Known Limitations

- AWS credentials have not yet been provided.
- AWS resources have not been deployed.
- S3 ETags are not universally equivalent to MD5 checksums.
- AWS file metadata conventions require live verification.
- AWS promotion remains safety-blocked.
- Fresh V2 ingestion tests remain outstanding.
- Unattended authentication and concurrency-safe processing require additional work.
- SCD Type 2 is currently implemented for customers only.

## 12. Completion Criteria

AWS integration is considered complete only after successful cloud deployment, live ingestion, promotion, downstream processing, security validation and regression testing.

Template preparation alone does not constitute completed cloud integration.
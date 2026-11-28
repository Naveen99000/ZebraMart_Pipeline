# ZebraMart — Project Checkpoint

**Date:** 28 November 2026  
**Submission deadline:** Monday, 30 November 2026  
**Last completed step:** 392.4 — Analytics layer assessment completed  
**Next step:** 392.5 — Curated data reconciliation  
**Project status:** Development in progress

## 1. Environment

- Project name: ZebraMart
- Local folder: ZebraCart
- Snowflake database: ZEBRA_DB
- Snowflake warehouse: ZEBRA_WH
- PostgreSQL database: zebramart_db
- PostgreSQL version: 18.1
- Development tools: VS Code, Snowflake Workspaces, Python, PostgreSQL and Git

## 2. Completed implementation

- Snowflake infrastructure and database schemas
- RAW data ingestion
- STAGING validation and quarantine
- Master data standardization
- CURATED business entities
- Incremental delta processing
- Source version management
- Duplicate and replay prevention
- Soft invalidation and reactivation
- Circuit breaker
- Batch auditing and ingestion registry
- Dependency-aware orchestration
- Customer SCD Type 2
- Snowpipe for all five entities
- Python pipeline automation
- PostgreSQL source database
- Transactional CDC
- Extraction batch management
- PostgreSQL-to-Snowflake reconciliation
- Event acknowledgement
- AWS S3 deployment preparation
- AWS RDS deployment preparation
- PostgreSQL deployment packaging
- Analytics layer assessment

## 3. Latest verified curated counts

| Entity | Total | Valid | Invalid |
|---|---:|---:|---:|
| CUSTOMERS | 1083 | 1083 | 0 |
| RESTAURANTS | 1076 | 1075 | 1 |
| FOOD_CATEGORIES | 1096 | 1095 | 1 |
| MENU_ITEMS | 1018 | 1017 | 1 |
| MENU_ITEM_PRICES | 964 | 963 | 1 |
| Total | 5237 | 5233 | 4 |

Current curated record validity rate: 99.92%.

Customer history table: 1095 records.

Expected current history records: 1083.

Expected expired history records: 12.

Detailed history integrity verification remains pending.

## 4. PostgreSQL CDC checkpoint

- Total events: 525
- INSERT events: 500
- UPDATE events: 25
- Acknowledged events: 525
- Pending events: 0
- Events per entity: 105
- Local PostgreSQL connectivity: PASS
- Selected ETL permission checks: PASS

## 5. AWS preparation checkpoint

- AWS S3 preparation: Completed
- AWS RDS preparation: Completed
- RDS preparation files: 8
- PostgreSQL deployment DDL files: 12
- Total PostgreSQL DDL size: 24,383 bytes
- Network security template validation: PASS
- Deployment plan validation: PASS
- Local database verification: PASS
- AWS resources created: 0
- Live AWS deployment: Not performed
- Fresh database deployment test: Pending
- AWS Secrets Manager integration: Pending
- AWS S3 end-to-end integration: Pending

AWS access is required from the company before live deployment.

## 6. Analytics assessment

The ANALYTICS schema currently contains five empty RAW-style tables.

These are cleanup candidates:

- CUSTOMERS_RAW
- RESTAURANTS_RAW
- FOOD_CATEGORIES_RAW
- MENU_ITEMS_RAW
- MENU_ITEM_PRICES_RAW

Dependency verification is pending. Do not drop these tables before completing the required checks.

## 7. Remaining implementation

### Step 392 — Analytics layer

- [x] 392.4 Existing analytics assessment
- [ ] 392.5 Curated data reconciliation
- [ ] 392.6 Business KPI summary
- [ ] 392.7 Customer analytics
- [ ] 392.8 Restaurant analytics
- [ ] 392.9 Food category analytics
- [ ] 392.10 Menu item analytics
- [ ] 392.11 Pricing analytics
- [ ] 392.12 Combined restaurant-menu analytics
- [ ] 392.13 Data quality analytics
- [ ] 392.14 Pipeline operational analytics
- [ ] 392.15 Historical analytics integration
- [ ] 392.16 Analytics regression

### Step 393 — Remaining SCD Type 2

- [ ] Restaurants
- [ ] Food categories
- [ ] Menu items
- [ ] Menu item prices
- [ ] Historical integrity verification
- [ ] Pipeline integration testing

### Step 394 — Regression and cleanup

- [ ] End-to-end regression
- [ ] Referential integrity verification
- [ ] Duplicate and replay verification
- [ ] Authentication improvements
- [ ] Timeout and retry improvements
- [ ] Obsolete object dependency checks
- [ ] Final SQL packaging

### Step 395 — Project delivery

- [ ] Final README
- [ ] Architecture diagram
- [ ] Data dictionary
- [ ] Test evidence
- [ ] Deployment documentation review
- [ ] Project demonstration preparation
- [ ] Final submission

## 8. Known limitations

- Live AWS deployment is pending infrastructure access.
- SCD Type 2 is implemented only for customers.
- Automatic retry and unattended authentication require improvement.
- Four curated records are invalidated and require identification.
- Analytics dependencies have not been fully verified.
- Revenue and order-related metrics cannot be calculated because transaction data is unavailable.

## 9. Closing verification

- [ ] Snowflake tasks suspended
- [ ] No pending Snowflake batches
- [ ] No running pipeline batches
- [ ] Local files saved
- [ ] Git status reviewed
- [ ] Notebook compute stopped
- [ ] Snowflake warehouse suspended
- [ ] Local development environment closed

## 10. Resume instructions

Resume from Step 392.5 — Curated data reconciliation.

Do not recreate infrastructure, reload baseline data, reset CDC events or repeat completed AWS preparation steps.

Explain the purpose, basic concept, implementation, expected output and failure scenarios before every new implementation step.
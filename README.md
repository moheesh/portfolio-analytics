# Portfolio Analytics Platform

A production-grade fixed income portfolio analytics system built on Azure, designed for a boutique RIA managing municipal bond portfolios.

End-to-end data pipeline using **medallion architecture** (Bronze → Silver → Gold), automated daily refresh via **Azure Data Factory**, and a live **Power BI** dashboard — all running in the cloud.

---

## Architecture

![Architecture Diagram](powerbi/screenshots/architecture.png)

```
┌──────────────────┐       ┌─────────────────────────────────────┐
│  Treasury.gov    │──────►│                                     │
│  FRED API        │       │     Azure Data Factory               │
└──────────────────┘       │     Daily 6:00 AM CT                 │
                           │                                     │
                           │  1. Ingest → Bronze (raw)           │
                           │  2. Transform → Silver (cleansed)   │
                           │  3. Validate → ETL quality checks   │
                           └──────────────┬──────────────────────┘
                                          │
                                          ▼
┌─────────────────────────────────────────────────────────────────┐
│                    Azure SQL Database                            │
│                                                                 │
│  ┌──────────┐    ┌───────────┐    ┌──────────────────────────┐ │
│  │  BRONZE   │    │  SILVER    │    │  GOLD                    │ │
│  │  Raw data │──►│  Cleansed  │──►│  8 Views                 │ │
│  │  7 tables │    │  14 tables │    │  4 Stored Procedures     │ │
│  │           │    │  Validated │    │  4 Functions              │ │
│  └──────────┘    └───────────┘    └──────────────────────────┘ │
│                                                                 │
│  ┌──────────────────────────────────────────────────────────┐  │
│  │  ETL: Pipeline logging, data quality checks, freshness   │  │
│  └──────────────────────────────────────────────────────────┘  │
└──────────────────────┬──────────────────────────────────────────┘
                       │
                       ▼
┌─────────────────────────────────────────────────────────────────┐
│              Power BI Service (app.powerbi.com)                  │
│              Auto-refresh daily at 7:00 AM CT                    │
│              1 dashboard, 4 charts, account slicer               │
└─────────────────────────────────────────────────────────────────┘
```

---

## Tech Stack

| Component | Technology |
|-----------|-----------|
| Database | Azure SQL Database (Serverless) |
| ETL Orchestration | Azure Data Factory V2 |
| Data Architecture | Medallion (Bronze / Silver / Gold) |
| Analytics | T-SQL Views, Stored Procedures, Functions |
| Visualization | Power BI Service (DirectQuery) |
| Pipeline Language | T-SQL (transforms), Python (one-time seed) |
| Version Control | Git / GitHub |
| IDE | VS Code |

---

## Medallion Architecture

### Bronze — Raw Ingestion
- Data lands exactly as received, no transformation
- All columns stored as `NVARCHAR` — parsed in Silver
- Append-only with `LoadDate` and `SourceFile` for audit trail
- 7 raw tables: yield curves, fed funds, securities, trades, holdings, coupons, performance

### Silver — Cleansed & Conformed
- Proper data types (`DECIMAL`, `DATE`, `INT`)
- MERGE/UPSERT patterns — idempotent, safe to re-run
- CUSIP validation, null handling, deduplication
- Foreign key enforcement, CHECK constraints
- 14 tables: 4 reference + 10 entity/fact tables

### Gold — Analytics & Consumption
- Read-only layer — Power BI connects here exclusively
- 8 views: portfolio summary, yield curve, maturity ladder, sector exposure, unrealized G/L, income schedule, performance, current holdings
- 4 stored procedures: portfolio risk (DV01/duration), income projection, yield curve analysis, performance attribution
- 4 functions: modified duration, DV01, accrued interest, tax-equivalent yield

### ETL — Observability
- `etl.PipelineRun` — logs every pipeline execution with status, row counts, duration
- `etl.DataQualityLog` — records results of automated quality checks
- `etl.DataFreshness` — tracks last load timestamp per source
- 6 automated quality checks: completeness, validity, uniqueness, consistency, freshness

---

## Daily Pipeline (Automated)

Azure Data Factory runs at 6:00 AM CT daily:

1. **`silver.sp_Transform_YieldCurves`** — Unpivots raw Treasury CSV into normalized tenor rows
2. **`silver.sp_Transform_FedFunds`** — Cleanses Fed Funds rate data
3. **`silver.sp_Transform_Securities`** — Maps ratings, validates CUSIPs
4. **`silver.sp_Transform_Trades`** — Aggregates to daily prices per security
5. **`silver.sp_Transform_Holdings`** — Maps CUSIP to SecurityID, type enforcement
6. **`etl.sp_RunAllQualityChecks`** — Validates all Silver tables

All transforms are MERGE-based — if data hasn't changed, no writes occur.

---

## Dashboard

![Portfolio Overview Dashboard](powerbi/screenshots/charts.png)

**1 page, 4 charts, 1 account slicer:**

| Chart | Type | Source View | Purpose |
|-------|------|------------|---------|
| Portfolio Summary | KPI Cards | `gold.vw_PortfolioSummary` | AUM, duration, YTM, position count |
| Treasury Yield Curve | Line Chart | `gold.vw_YieldCurveLatest` | Curve shape by tenor |
| Maturity Ladder | Bar Chart | `gold.vw_MaturityLadder` | Reinvestment risk profile |
| Unrealized P&L | Bar Chart | `gold.vw_UnrealizedGainLoss` | Gain/loss by position (green/red) |

Account slicer filters all charts simultaneously.

---

## Repository Structure

```
portfolio-analytics/
├── README.md
├── .gitignore
├── .env.template
├── requirements.txt
│
├── docs/
│   ├── architecture.md
│   ├── data-dictionary.md
│   └── interview-walkthrough.md
│
├── sql/
│   ├── 01_create_schema.sql            # Bronze, Silver, Gold, ETL tables
│   ├── 02_reference_data.sql           # MERGE-based lookup data
│   ├── 03_views.sql                    # 8 Gold analytical views
│   ├── 04_stored_procedures.sql        # 4 Gold stored procedures
│   ├── 05_functions.sql                # 4 Gold functions (bond math)
│   ├── 06_etl_framework.sql            # ETL logging + quality checks
│   └── 07_transform_procedures.sql     # 6 Silver transform SPs
│
├── adf/
│   └── pipeline_daily_refresh.json
│
├── python/
│   ├── config.py                       # Environment-based DB config
│   ├── deploy_schema.py                # Deploy SQL scripts to Azure
│   ├── 01_generate_data.py             # One-time data generation
│   ├── 02_load_all.py                  # One-time Bronze + Silver load
│   ├── verify_load.py                  # Row count verification
│   ├── test_connection.py              # Connection test
│   └── utils/
│       ├── db.py                       # Connection manager, retry, batch ops
│       └── validators.py               # CUSIP validation, data checks
│
├── data/                               # Generated CSVs (gitignored)
│
└── powerbi/
    ├── dax_measures.md                 # DAX formulas documented
    └── screenshots/
```

---

## Setup Instructions

### Prerequisites
- Azure subscription
- Python 3.9+
- Power BI Desktop
- Git

### 1. Clone & Configure
```bash
git clone https://github.com/<your-username>/portfolio-analytics.git
cd portfolio-analytics
python -m venv venv
venv\Scripts\activate
pip install -r requirements.txt
copy .env.template .env
# Edit .env with your Azure SQL credentials
```

### 2. Deploy Azure Resources
- Resource Group: `rg-portfolio-analytics`
- Azure SQL Server + Database (Serverless)
- Azure Data Factory V2
- Configure firewall rules (allow your IP + Azure services)

### 3. Deploy Schema
```bash
python python/deploy_schema.py
```

### 4. Generate & Load Data
```bash
python python/01_generate_data.py
python python/02_load_all.py
python python/verify_load.py
```

### 5. Configure ADF Pipeline
- Create linked service to Azure SQL
- Create pipeline with stored procedure activities
- Add daily schedule trigger (6:00 AM)

### 6. Build Power BI Dashboard
- Connect to Azure SQL → import Gold views
- Create DAX measures
- Build 4 charts + account slicer
- Publish to Power BI Service
- Configure scheduled refresh (7:00 AM)

---

## SQL Techniques Demonstrated

| Technique | Where Used |
|-----------|-----------|
| CTEs (multi-step) | All stored procedures, transform SPs |
| Window Functions | ROW_NUMBER, RANK, LAG, running totals in views and SPs |
| MERGE (UPSERT) | All transform procedures, reference data loads |
| Stored Procedures | 10 SPs with TRY/CATCH, parameterized, logged |
| Scalar Functions | Modified duration, DV01, accrued interest, tax-equiv yield |
| Computed Columns | YearsToMaturity, UnrealizedGL |
| Covering Indexes | 8 indexes with INCLUDE columns tuned for Gold views |
| CHECK Constraints | Business rules on every Silver table |
| Schema Separation | bronze.*, silver.*, gold.*, etl.* |
| CROSS APPLY | Yield curve unpivot (wide → narrow) |

---

## Data Sources

| Source | Type | Frequency |
|--------|------|-----------|
| US Treasury (treasury.gov) | Yield curve rates CSV | Daily (via ADF) |
| FRED (fred.stlouisfed.org) | Fed Funds rate CSV | Monthly (via ADF) |
| Portfolio data | Simulated (realistic MN munis) | One-time seed |

Portfolio data uses real Minnesota municipal bond issuer names, proper CUSIP formatting, and market-realistic pricing. The architecture supports plugging in real data feeds (Schwab custodian files, MSRB/EMMA trade data, Bloomberg) with zero schema changes — add a Bronze landing table and a Silver transform SP.

---

## Cost

| Resource | Monthly Cost |
|----------|-------------|
| Azure SQL Database (Serverless) | ~$5–15 |
| Azure Data Factory (free tier) | $0 |
| Power BI Service (free) | $0 |
| **Total** | **~$5–15/month** |

---

## License

MIT
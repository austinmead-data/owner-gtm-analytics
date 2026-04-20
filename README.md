# Owner.com GTM Analytics — Data Product Project

## Overview
This dbt project provides the analytical foundation for Owner.com's Go-To-Market (GTM) function.
It consolidates raw CRM, lead, and spend data into a clean, documented, and scalable data model
that supports two core GTM objectives:

1. **Scale 2-3x within the next year** — by surfacing lead leakage and prioritizing high-value prospects
2. **Improve CAC:LTV ratio** — by providing channel-level visibility into acquisition costs and predicted revenue

---

## Project Structure

```
models/
├── staging/          # Clean and standardize raw source data
├── intermediate/     # Business logic, scoring, and channel attribution
└── dimensions/       # Aggregated, analysis-ready tables for downstream consumption
```

---

## Data Sources

All raw data is sourced from `demo_db.gtm_case` in Snowflake:

| Source Table | Description |
|---|---|
| `leads` | Inbound and outbound leads generated through paid ads and BDR outreach |
| `opportunities` | CRM opportunity records created when a demo is booked |
| `expenses_advertising` | Monthly paid advertising spend (Facebook, Google) |
| `expenses_salary_and_commissions` | Monthly sales team compensation by channel |

> **Note:** Date fields in the source tables contain a known data quality issue — dates are offset
> by 2000 years and are corrected via `DATEADD(year, 2000, date_field)` in all staging models.

---

## Staging Models

Staging models clean and standardize raw source data. They serve as the single source of truth
for all downstream models and should be the only layer that references raw source tables directly.

| Model | Source | Description |
|---|---|---|
| `stg_leads` | `gtm_case.leads` | Cleans lead data, derives channel classification (inbound/outbound), parses predicted sales, and counts marketplace and online ordering platform usage |
| `stg_opportunities` | `gtm_case.opportunities` | Cleans opportunity data, renames Salesforce fields, corrects date offsets, and pre-computes date spines (week, month) for all key dates |
| `stg_expenses_advertising` | `gtm_case.expenses_advertising` | Parses monthly advertising spend from raw string format |
| `stg_expenses_salary` | `gtm_case.expenses_salary_and_commissions` | Parses monthly inbound and outbound sales team compensation from raw string format |

---

## Intermediate Models

Intermediate models contain business logic that is too complex for staging but not yet ready
for direct consumption. They are building blocks for dimension and mart models downstream.

| Model | Depends On | Description |
|---|---|---|
| `int_lead_scoring_model` | `stg_leads` | Generates a composite lead priority score using percent rank normalization across four LTV-correlated dimensions: predicted sales, marketplace count, online ordering count, and location count |
| `int_inbound_outbound_opportunities` | `stg_leads`, `stg_opportunities` | Classifies each opportunity as Inbound or Outbound by bridging lead channel attribution to the opportunity table |
| `int_predicted_sales` | `stg_leads` | Calculates expected monthly take rate revenue (predicted_sales * 5%) for each converted opportunity |

---

## Dimension Models

Dimension models are aggregated, analysis-ready tables built for direct consumption by
dashboards and stakeholders.

| Model | Depends On | Description |
|---|---|---|
| `dim_cac_inbound_outbound` | `stg_opportunities`, `stg_expenses_advertising`, `stg_expenses_salary`, `int_inbound_outbound_opportunities`, `int_predicted_sales` | Monthly grain table consolidating closed won opportunities, predicted revenue, and GTM spend by channel. Core model for CAC and CAC:LTV analysis |
| `dim_new_lead_prioritization` | `stg_leads`, `int_lead_scoring_model` | Lead priority queue surfacing unworked new leads ranked by composite score. Represents immediate, low-effort revenue opportunity — these leads have never been contacted |
| `dim_nurturing_lead_prioritization` | `stg_leads`, `int_lead_scoring_model` | Lead priority queue surfacing previously engaged nurture leads ranked by composite score. Used to identify stale nurture leads and prioritize re-engagement outreach |
| `dim_follow_up_lead_prioritization` | `stg_leads`, `int_lead_scoring_model` | Lead priority queue surfacing leads where a demo was scheduled but did not occur (no-show or postponed), ranked by composite score. Highest intent recovery bucket |

---

## Downstream Data Products

The models in this project power two GTM data products presented as part of the Owner.com
analytics engineering assessment:

### 1. Cohort Retention & CAC:LTV Model
Built on `dim_cac_inbound_outbound`. Calculates fully-loaded CAC and expected LTV by
acquisition channel and cohort close month.

**Key findings:**
- Overall unit economics are strong — payback periods sub-6 months across all cohorts
- Inbound outperforms outbound — all inbound cohorts show payback under 5 months
- **Recommendation:** prioritize inbound investment; validate Facebook vs. Google split
to optimize within the inbound channel

### 2. Lead Prioritization Dashboard
Built on `stg_leads` and `int_lead_scoring_model`. Surfaces unworked, high-value leads
across three action-based buckets, ranked by composite score.

| Model | Status Filter | Description |
|---|---|---|
| `int_new_leads` | `New` | Never contacted — immediate first outreach opportunity |
| `int_nurture_leads` | `Sales Nurture`, `Marketing Nurture`, `Nurturing` | Previously engaged but not ready — re-engagement queue |
| `int_follow_up_leads` | `No Show`, `Postpone` | Demo scheduled but missed — highest intent recovery bucket |

**Key findings:**
- Uncontacted high-value leads represent immediate recoverable pipeline
- High-value leads going cold after 50+ days suggest prioritization gaps
- Stale nurture leads may reflect slippage rather than intentional re-engagement timing
- **Recommendation:** embed lead priority queue into daily rep workflows as primary work queue

---

## Data Quality Notes

Several data quality issues were identified in the source tables during this project:

| Issue | Field | Resolution |
|---|---|---|
| Date offset | All date fields in `leads` and `opportunities` | Corrected via `DATEADD(year, 2000, ...)` in staging |
| Corrupted location data | `location_count` in `leads` | Values outside 1–1000 range filtered in staging |
| Mixed type string fields | `predicted_sales_with_owner`, `advertising`, `outbound_sales_team`, `inbound_sales_team` | Parsed via `REGEXP_REPLACE` + `TRY_TO_NUMBER` in staging |
| Python-style list strings | `marketplaces_used`, `online_ordering_used`, `cuisine_types` | Parsed via `PARSE_JSON` after quote normalization |

---

## Key Assumptions

- **Inbound CAC methodology:** ad spend is attributed entirely to inbound since paid ads are the sole inbound demand driver
- **Lead channel classification:** presence of `form_submission_date` = inbound; null = outbound
- **Lead scoring weights:** equal weighting across all four dimensions is a baseline assumption — regression analysis against closed-won outcomes should be used to validate and adjust weights
- **Revenue modeling:** only the 5% take rate component is modeled in the dbt project; the $500 monthly subscription fee is included in the CAC / LTV spreadsheet model
- **Churn patterns:** Assuming similar churn behavior between outbound and inbound customers; churn more aggressive in first few months then steady churn rate
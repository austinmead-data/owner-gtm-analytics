{{ config(materialized = 'view') }} 

-- Nurture Lead Priority Queue
-- Purpose: Surfaces previously engaged leads that are not yet ready to convert,
-- ranked by composite lead score to help reps prioritize re-engagement outreach.
-- Nurture leads have had prior contact but were not ready to book a demo at time of outreach.
-- Key risk: unclear whether gaps in last_sales_activity_date reflect intentional re-engagement
-- timing or broader prioritization slippage — both patterns exist in this bucket.
-- This is one of three lead buckets in the lead prioritization dashboard:
--   1. New                     → never contacted, needs first outreach
--   2. Nurture (this model)    → previously engaged, not ready to convert
--   3. Follow-up Required      → demo was scheduled but did not occur (no-show/postponed)
-- Leads already converted to an opportunity are excluded.
-- Depends on: stg_leads, int_lead_scoring_model

with nurtured_leads as (
    select
        -- Lead identifiers and channel classification
        leads.lead_id
        , leads.inbound_outbound      -- Inbound (paid ad form submission) or Outbound (BDR cold outreach)
        , leads.status                -- Expected values: 'Sales Nurture', 'Marketing Nurture', 'Nurturing'

        -- Activity recency — key signal for identifying stale nurture leads
        -- Long gaps since last activity may indicate slippage vs. intentional re-engagement timing
        , leads.last_sales_activity_date

        -- Total touches to date — context for how much effort has already been invested in this lead
        , leads.total_sales_activities

        -- Raw scoring dimensions for transparency alongside the normalized percentiles
        , leads.predicted_sales
        , leads.marketplaces_used_count
        , leads.online_ordering_used_count
        , leads.location_count

        -- Normalized percentile scores per dimension (0-1, from int_lead_scoring_model)
        , score.predicted_sales_percentile
        , score.marketplaces_percentile
        , score.online_ordering_percentile
        , score.location_percentile

        -- Composite priority score: equal-weighted average of all 4 percentiles
        -- Range: 0-1, where 1 = highest priority lead for re-engagement
        , score.score

    from
        {{ ref('stg_leads') }} as leads

        -- Left join to preserve leads that may not have a score (e.g. missing all 4 dimensions)
        left join {{ ref('int_lead_scoring_model') }} as score on leads.lead_id = score.lead_id

    where
        -- Include all nurture statuses — three variants exist in source data
        leads.status in ('Sales Nurture', 'Marketing Nurture', 'Nurturing')

        -- Exclude leads that have already converted to an opportunity
        and leads.converted_opportunity_id is null
)

select
    *
from
    nurtured_leads

-- Highest priority leads surfaced first for re-engagement workflows
order by
    score desc
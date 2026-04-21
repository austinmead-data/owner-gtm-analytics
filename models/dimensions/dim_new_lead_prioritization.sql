{{ config(materialized = 'view') }} 

-- New Lead Priority Queue
-- Purpose: Surfaces unworked leads (status = 'New') that have never been contacted,
-- ranked by composite lead score to help reps prioritize outreach.
-- This is one of three lead buckets in the lead prioritization dashboard:
--   1. New (this model)        → never contacted, needs first outreach
--   2. Nurture                 → previously engaged, not ready to convert
--   3. Follow-up Required      → demo was scheduled but did not occur (no-show/postponed)
-- Leads already converted to an opportunity are excluded.
-- Depends on: stg_leads, int_lead_scoring_model

with new_leads as (
    select
        -- Lead identifiers and channel classification
        leads.lead_id
        , leads.inbound_outbound      -- Inbound (paid ad form submission) or Outbound (BDR cold outreach)
        , leads.status                -- Expected value: 'New'

        -- Activity recency — used to identify leads that have gone cold
        , leads.last_sales_activity_date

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
        -- Range: 0-1, where 1 = highest priority lead
        , score.score

    from
        {{ ref('stg_leads') }} as leads

        -- Left join to preserve leads that may not have a score (e.g. missing all 4 dimensions)
        left join {{ ref('int_lead_scoring_model') }} as score on leads.lead_id = score.lead_id

    where
        -- Only include new, uncontacted leads
        leads.status = 'New'

        -- Exclude leads that have already converted to an opportunity
        and leads.converted_opportunity_id is null
)

select
    *
from
    new_leads

-- Highest priority leads surfaced first for rep workflows
order by
    score desc
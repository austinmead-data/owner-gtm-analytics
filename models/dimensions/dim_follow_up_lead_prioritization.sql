{{ config(materialized = 'view') }} 

-- Follow-up Required Lead Priority Queue
-- Purpose: Surfaces leads where a demo was scheduled but did not occur,
-- ranked by composite lead score to help reps prioritize intervention outreach.
-- These leads have already shown buying intent (agreed to a demo) making them
-- higher-intent than nurture leads — a no-show or postpone is not a rejection.
-- This is one of three lead buckets in the lead prioritization dashboard:
--   1. New                          → never contacted, needs first outreach
--   2. Nurture                      → previously engaged, not ready to convert
--   3. Follow-up Required (this model) → demo was scheduled but did not occur (no-show/postponed)
-- Leads already converted to an opportunity are excluded.
-- Depends on: stg_leads, int_lead_scoring_model

with follow_up_leads as (
    select
        -- Lead identifiers and channel classification
        leads.lead_id
        , leads.inbound_outbound      -- Inbound (paid ad form submission) or Outbound (BDR cold outreach)
        , leads.status                -- Expected values: 'No Show', 'Postpone'

        -- Activity recency — key signal for identifying how long ago the missed demo occurred
        -- Longer gaps since last activity = higher urgency to re-engage before lead goes cold
        , leads.last_sales_activity_date

        -- Total touches to date — these leads have already received meaningful outreach
        -- (at minimum enough to book a demo), so total_sales_activities provides context
        -- on how much effort has been invested before the no-show/postpone occurred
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
        -- Range: 0-1, where 1 = highest priority lead for follow-up
        , score.score

    from
        {{ ref('stg_leads') }} as leads

        -- Left join to preserve leads that may not have a score (e.g. missing all 4 dimensions)
        left join {{ ref('int_lead_scoring_model') }} as score on leads.lead_id = score.lead_id

    where
        -- No Show: lead booked a demo but did not attend
        -- Postpone: lead requested to reschedule — highest intent bucket, explicit future interest
        leads.status in ('No Show', 'Postpone')

        -- Exclude leads that have already converted to an opportunity
        and leads.converted_opportunity_id is null
)

select
    *
from
    follow_up_leads

-- Highest priority leads surfaced first for follow-up workflows
order by
    score desc
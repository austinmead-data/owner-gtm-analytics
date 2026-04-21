{{ config(materialized = 'view') }} 

-- Lead Scoring Model
-- Purpose: Generates a composite priority score for each lead to help reps focus on
-- the highest-value prospects. Each dimension is normalized via percent rank (0-1)
-- so that differences in scale across variables don't bias the composite score.
-- Composite score is equal-weighted across all 4 dimensions — weights should be
-- revisited once regression analysis against closed-won outcomes is available.
-- Depends on: stg_leads

with normalized_leads as (
    select
        lead_id

        -- Scoring dimension 1: Predicted sales volume through Owner.com
        -- Higher predicted sales = higher take rate revenue potential
        , percent_rank() over(order by predicted_sales nulls first) as predicted_sales_percentile

        -- Scoring dimension 2: Number of third-party marketplaces used (e.g. DoorDash, Uber Eats)
        -- Higher count = greater fee pain and stronger motivation to migrate to direct ordering
        , percent_rank() over(order by marketplaces_used_count nulls first) as marketplaces_percentile

        -- Scoring dimension 3: Number of direct online ordering platforms used (e.g. ChowNow, Square)
        -- Higher count = existing familiarity with direct ordering, stronger displacement opportunity
        , percent_rank() over(order by online_ordering_used_count nulls first) as online_ordering_percentile

        -- Scoring dimension 4: Number of physical locations
        -- Multi-location operators compound LTV across locations
        -- Note: location_count has known data quality issues — outliers filtered upstream in stg_leads
        , percent_rank() over(order by location_count nulls first) as location_percentile

    from
        {{ ref('stg_leads') }}
)

select
    lead_id
    , predicted_sales_percentile
    , marketplaces_percentile
    , online_ordering_percentile
    , location_percentile

    -- Composite score: equal-weighted average of all 4 percentile dimensions
    -- Range: 0-1, where 1 = highest priority lead
    -- Nulls in any dimension are treated as lowest rank (0) via nulls first in percent_rank
    , (predicted_sales_percentile + marketplaces_percentile + online_ordering_percentile + location_percentile) / 4 as score

from normalized_leads
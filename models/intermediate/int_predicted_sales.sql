{{ config(materialized = 'view') }} 

-- Predicted Revenue Model
-- Purpose: Calculates expected monthly revenue for each converted opportunity
-- based on the predicted sales volume captured at the lead stage.
-- Owner.com collects revenue in two ways:
--   1. Monthly subscription fee ($500/month, not modeled here)
--   2. 5% take rate on online sales processed through the platform (modeled here)
-- This model isolates the take rate component, which is the scalable revenue lever
-- and scales directly with restaurant online order volume.
-- Used downstream for LTV modeling, CAC:LTV analysis, and cohort revenue calculations.
-- Depends on: stg_leads

with predicted_sales as (
    select
        -- Foreign key to opportunity — only converted leads are included
        converted_opportunity_id

        -- Predicted monthly online sales volume through Owner.com
        -- Sourced from lead enrichment data captured during the sales process
        , predicted_sales

        -- Expected monthly take rate revenue: predicted_sales * 5%
        -- This is Owner.com's variable revenue component and the primary LTV driver
        -- Higher online order volume = higher revenue per customer per month
        , predicted_sales * 0.05 as predicted_owner_sales_revenue

    from
        {{ ref('stg_leads') }}

    where
        -- Only include leads that have converted to an opportunity
        -- Null converted_opportunity_id = lead has not yet converted
        converted_opportunity_id is not null
)

select
    *
from
    predicted_sales
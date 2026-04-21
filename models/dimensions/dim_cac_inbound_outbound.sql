{{ config(materialized = 'view') }} 

-- Monthly GTM Performance Model
-- Purpose: Consolidates closed won opportunities, predicted revenue, and GTM spend
-- into a single monthly grain table for CAC and LTV analysis by channel.
-- This is the core model for answering: "How much did we spend to acquire customers
-- this month, and what is the expected revenue return on that spend?"
-- Owner.com CAC methodology:
--   Inbound CAC  = (advertising spend + inbound sales team spend) / inbound closed won opportunities
--   Outbound CAC = outbound sales team spend / outbound closed won opportunities
-- Revenue is based on the 5% take rate component only (see int_predicted_sales)
-- The $500 monthly subscription fee is not included in revenue figures here.
-- Depends on: stg_expenses_advertising, stg_expenses_salary,
--             stg_opportunities, int_inbound_outbound_opportunities, int_predicted_sales

with monthly_ad_spend as (
    -- Aggregate advertising spend to monthly grain
    -- Ad spend is attributed entirely to inbound CAC since inbound demand
    -- is driven exclusively through paid ads (Facebook/Google)
    select
        month
        , sum(advertising_spend) as total_monthly_advertising_spend
    from
        {{ ref('stg_expenses_advertising') }}
    group by
        month
),

monthly_sales_spend as (
    -- Aggregate sales team compensation to monthly grain by channel
    -- Inbound sales spend: SDRs handling marketing-generated leads
    -- Outbound sales spend: BDRs handling cold outreach prospecting
    select
        month
        , sum(outbound_sales_team) as total_monthly_outbound_spend
        , sum(inbound_sales_team) as total_monthly_inbound_spend
    from
        {{ ref('stg_expenses_salary') }}
    group by
        month
),

closed_won_opportunities as (
    -- Aggregate closed won opportunities and predicted revenue to monthly grain by channel
    -- Close date month is used as the reference period for spend matching
    select
        opportunities.close_date_month

        -- Count of closed won opportunities by channel
        -- Used as the denominator in CAC calculations
        , count(
            distinct case
                when inbound_outbound.inbound_outbound_channel = 'Inbound' then opportunity_id
            end
        ) as inbound_closed_won_opportunities

        , count(
            distinct case
                when inbound_outbound.inbound_outbound_channel = 'Outbound' then opportunity_id
            end
        ) as outbound_closed_won_opportunities

        , count(distinct opportunity_id) as total_closed_won_opportunities

        -- Predicted monthly take rate revenue (predicted_sales * 5%) by channel
        -- Used as the numerator in LTV and CAC:LTV calculations
        -- Inbound revenue attribution
        , sum(
            case
                when inbound_outbound.inbound_outbound_channel = 'Inbound' 
                then predicted_sales.predicted_owner_sales_revenue
                else 0
            end
        ) as inbound_predicted_owner_sales_revenue

        -- Outbound revenue attribution
        , sum(
            case
                when inbound_outbound.inbound_outbound_channel = 'Outbound' 
                then predicted_sales.predicted_owner_sales_revenue
                else 0
            end
        ) as outbound_predicted_owner_sales_revenue

        -- Total predicted revenue across both channels
        , sum(predicted_sales.predicted_owner_sales_revenue) as total_predicted_owner_sales_revenue

    from
        {{ ref('stg_opportunities') }} as opportunities

        -- Join channel attribution — classifies each opportunity as Inbound or Outbound
        left join {{ ref('int_inbound_outbound_opportunities') }} as inbound_outbound 
            on opportunities.opportunity_id = inbound_outbound.opportunity_id

        -- Join predicted revenue — brings in 5% take rate revenue per opportunity
        left join {{ ref('int_predicted_sales') }} as predicted_sales 
            on opportunities.opportunity_id = predicted_sales.converted_opportunity_id

    where
        -- Only include closed won opportunities — lost deals do not generate revenue
        opportunities.stage_name = 'Closed Won'

    group by
        opportunities.close_date_month
)

select
    -- Monthly grain identifier
    closed_won_opportunities.close_date_month

    -- Closed won opportunity counts by channel and total
    , closed_won_opportunities.inbound_closed_won_opportunities
    , closed_won_opportunities.outbound_closed_won_opportunities
    , closed_won_opportunities.total_closed_won_opportunities

    -- Predicted monthly take rate revenue by channel and total
    , closed_won_opportunities.inbound_predicted_owner_sales_revenue
    , closed_won_opportunities.outbound_predicted_owner_sales_revenue
    , closed_won_opportunities.total_predicted_owner_sales_revenue

    -- GTM spend inputs for CAC calculation
    -- Inbound CAC  = (total_monthly_advertising_spend + total_monthly_inbound_spend) / inbound_closed_won_opportunities
    -- Outbound CAC = total_monthly_outbound_spend / outbound_closed_won_opportunities
    , monthly_ad_spend.total_monthly_advertising_spend
    , monthly_sales_spend.total_monthly_outbound_spend
    , monthly_sales_spend.total_monthly_inbound_spend

from
    closed_won_opportunities

    -- Left joins preserve all closed won months even if spend data is missing for that month
    left join monthly_ad_spend 
        on closed_won_opportunities.close_date_month = monthly_ad_spend.month

    -- Left joins preserve all closed won months even if spend data is missing for that month
    left join monthly_sales_spend 
        on closed_won_opportunities.close_date_month = monthly_sales_spend.month
-- Data Product #1: CAC / LTV by Channel (Inbound vs. Outbound)
-- Purpose: Quantifies unit economics by acquisition channel, giving the GTM team
-- a foundation for capital allocation decisions as Owner scales.
-- CAC methodology:
--   Inbound CAC  = (total_monthly_ad_spend + total_monthly_inbound_spend) / inbound_closed_won_opportunities
--   Outbound CAC = total_monthly_outbound_spend / outbound_closed_won_opportunities
-- Revenue methodology:
--   Based on 5% take rate on predicted online sales volume
--   $500 monthly subscription fee is included in spreadsheet model
-- Grain: one row per cohort month

with cleaned_inbound_outbound_spend as (
    -- Reformat raw sales compensation strings to numeric values
    -- TRY_TO_NUMBER returns null rather than throwing an error on unparseable values
    -- Steps: strip non-numeric characters → convert commas to decimals → cast to number
    select 
        to_date(month, 'Mon-YY') as month
        , TRY_TO_NUMBER(
            REPLACE(REGEXP_REPLACE(outbound_sales_team, '[^0-9,]', ''), ',', '.'),
        10, 2) as outbound_sales_team
        , TRY_TO_NUMBER(
            REPLACE(REGEXP_REPLACE(inbound_sales_team, '[^0-9,]', ''), ',', '.'),
        10, 2) as inbound_sales_team
    from demo_db.gtm_case.expenses_salary_and_commissions
),

inbound_outbound_spend_agg as (
    -- Aggregate to monthly grain
    -- Group by is a safeguard in case of duplicate month rows in the source table
    select 
        month
        , sum(outbound_sales_team) as total_monthly_outbound_spend
        , sum(inbound_sales_team) as total_monthly_inbound_spend
    from cleaned_inbound_outbound_spend
    group by 1
),

cleaned_advertising_spend as (
    -- Reformat raw advertising spend strings to numeric values
    -- Ad spend is attributed entirely to inbound CAC since inbound demand
    -- is driven exclusively through paid ads (Facebook/Google)
    select  
        to_date(month, 'Mon-YY') as month
        , TRY_TO_NUMBER(
            REPLACE(REGEXP_REPLACE(advertising, '[^0-9,]', ''), ',', '.'),
            10, 2) as advertising_spend
    from demo_db.gtm_case.expenses_advertising
),

ad_spend_agg as (
    -- Aggregate to monthly grain
    -- Group by is a safeguard in case of duplicate month rows in the source table
    select 
        month 
        , sum(advertising_spend) as total_monthly_ad_spend
    from cleaned_advertising_spend
    group by 1
),

total_monthly_cost as (
    -- Join all cost components into a single monthly cost table
    -- Assumption: months present in sales spend will match months in ad spend
    -- Left join preserves all sales spend months even if ad spend data is missing
    select 
        io.month
        , io.total_monthly_outbound_spend
        , io.total_monthly_inbound_spend
        , ad.total_monthly_ad_spend
    from inbound_outbound_spend_agg io 
    left join ad_spend_agg ad on io.month = ad.month
),

inbound_opportunities as (
    -- Identify opportunity IDs that originated from inbound leads
    -- Inbound = lead has a form_submission_date (prospect submitted form via paid ad)
    -- Distinct to handle cases where multiple leads map to the same opportunity
    select 
        distinct case 
            when form_submission_date is not null then converted_opportunity_id 
        end as inbound_opportunity_id
    from demo_db.gtm_case.leads
),

outbound_opportunities as (
    -- Identify opportunity IDs that originated from outbound leads
    -- Outbound = lead has no form_submission_date (prospect sourced via BDR cold outreach)
    -- Distinct to handle cases where multiple leads map to the same opportunity
    select 
        distinct case 
            when form_submission_date is null then converted_opportunity_id 
        end as outbound_opportunity_id
    from demo_db.gtm_case.leads
),

predicted_sales as (
    -- Calculate expected monthly take rate revenue per converted opportunity
    -- predicted_sales = predicted monthly online sales volume through Owner.com
    -- predicted_owner_sales_revenue = predicted_sales * 5% (Owner.com's take rate)
    -- Only includes leads that have converted to an opportunity
    select 
        converted_opportunity_id as opportunity_id
        , TRY_TO_NUMBER(
            REPLACE(REGEXP_REPLACE(predicted_sales_with_owner, '[^0-9,]', ''), ',', '.'),
            10, 2) as predicted_sales
    from demo_db.gtm_case.leads 
    where converted_opportunity_id is not null
),

closed_won_opportunities as (
    -- Join channel attribution and predicted revenue to each closed won opportunity
    -- Assumption: one lead is associated to one opportunity
    -- Unclassified = opportunity exists in CRM but has no matching lead record
    -- Null predicted sales coalesced to 0 to avoid null revenue in aggregations
    select 
        o.opportunity_id
        , case 
            when io.inbound_opportunity_id is not null then 'Inbound'
            when oo.outbound_opportunity_id is not null then 'Outbound'
            else 'Unclassified' 
          end as inbound_outbound_channel

        -- Correct date offset — close_date in source is off by 2000 years
        , DATEADD(year, 2000, o.close_date) as close_date

        -- Cohort month used as the grain for cost matching and LTV calculations
        , date_trunc('month', DATEADD(year, 2000, o.close_date)) as cohort_month

        , coalesce(ps.predicted_sales, 0) as predicted_sales

        -- Expected monthly take rate revenue: predicted_sales * 5%
        , coalesce(ps.predicted_sales, 0) * 0.05 as predicted_owner_sales_revenue

    from demo_db.gtm_case.opportunities o 

        -- Join channel attribution
        left join inbound_opportunities io on o.opportunity_id = io.inbound_opportunity_id
        left join outbound_opportunities oo on o.opportunity_id = oo.outbound_opportunity_id

        -- Join predicted revenue
        left join predicted_sales ps on o.opportunity_id = ps.opportunity_id

    -- Only closed won opportunities generate revenue and factor into CAC calculations
    where o.stage_name = 'Closed Won'
),

cohort_counts as (
    -- Aggregate closed won opportunities and predicted revenue to cohort month grain by channel
    -- These figures feed directly into CAC and LTV calculations in the final select
    select 
        cohort_month

        -- Opportunity counts by channel — used as CAC denominators
        , count(distinct case when inbound_outbound_channel = 'Inbound' then opportunity_id end) as inbound_closed_won_opportunities
        , count(distinct case when inbound_outbound_channel = 'Outbound' then opportunity_id end) as outbound_closed_won_opportunities
        , count(distinct opportunity_id) as total_closed_won_opportunities

        -- Predicted take rate revenue by channel — used as LTV numerators
        , sum(case when inbound_outbound_channel = 'Inbound' then predicted_owner_sales_revenue else 0 end) as inbound_predicted_owner_sales_revenue
        , sum(case when inbound_outbound_channel = 'Outbound' then predicted_owner_sales_revenue else 0 end) as outbound_predicted_owner_sales_revenue
        , sum(predicted_owner_sales_revenue) as total_predicted_owner_sales_revenue

    from closed_won_opportunities
    group by 1
)

select 
    -- Cohort month grain
    cc.*

    -- GTM spend inputs for CAC calculation
    -- Inbound CAC  = (total_monthly_ad_spend + total_monthly_inbound_spend) / inbound_closed_won_opportunities
    -- Outbound CAC = total_monthly_outbound_spend / outbound_closed_won_opportunities
    , mc.total_monthly_outbound_spend
    , mc.total_monthly_inbound_spend
    , mc.total_monthly_ad_spend

    -- Fully-loaded inbound cost = ad spend + inbound sales team compensation
    , mc.total_monthly_inbound_spend + mc.total_monthly_ad_spend as total_combined_monthly_inbound_spend

from cohort_counts cc

    -- Left join preserves all cohort months even if spend data is missing for that month
    left join total_monthly_cost mc on cc.cohort_month = mc.month

order by 1
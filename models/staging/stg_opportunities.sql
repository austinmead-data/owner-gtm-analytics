{{ config(materialized='view') }}

-- Staging model for opportunities data
-- Purpose: Cleans and standardizes raw opportunity data from the GTM source.
-- Opportunities are created when a lead books a demo with an AE.
-- This model serves as the foundation for funnel conversion, win/loss, and revenue analytics.
-- Note: demo_set_date and close_date are adjusted by 2000 years to correct for known data issue in source.
--       created_date does not require adjustment.
-- Depends on: gtm_case.opportunities

with opportunity_source_data as (
    select
        -- Primary key
        opportunity_id

        -- Foreign key to account
        , account_id

        -- Current stage of the deal (e.g. Closed Won, Closed Lost, In Progress)
        , stage_name

        -- Loss attribution fields — used for win/loss analysis and identifying
        -- addressable reasons for churn or deal failure
        , lost_reason_c as closed_lost_reason           -- renamed: removes Salesforce _c suffix
        , closed_lost_reason_notes_c as closed_lost_reason_notes  -- renamed: removes Salesforce _c suffix
        , business_issue_c as business_issue            -- renamed: removes Salesforce _c suffix

        -- Acquisition source attribution
        , how_did_you_hear_about_us_c as how_did_you_hear_about_us

        -- Demo outcome fields
        , demo_held   -- boolean: whether demo was completed
        , demo_time   -- scheduled datetime of the demo

        -- Demo set date adjusted by 2000 years to correct for known data issue in source
        -- Date spine (week, month) pre-truncated for aggregation performance
        , dateadd(year,2000,demo_set_date) as demo_set_date
        , date_trunc('week',DATEADD(year,2000,demo_set_date)) as demo_set_date_week
        , date_trunc('month',DATEADD(year,2000,demo_set_date)) as demo_set_date_month

        -- Opportunity created date — no year adjustment required
        -- Date spine (week, month) pre-truncated for aggregation performance
        , created_date
        , date_trunc('week',created_date) as created_date_week
        , date_trunc('month',created_date) as created_date_month

        -- Close date adjusted by 2000 years to correct for known data issue in source
        -- Date spine (week, month) pre-truncated for aggregation performance
        , DATEADD(year, 2000, close_date) as close_date
        , date_trunc('week',DATEADD(year,2000,close_date)) as close_date_week
        , date_trunc('month', DATEADD(year, 2000, close_date)) as close_date_month

    from
        {{ source('gtm_case', 'opportunities') }}
)

select
    *
from
    opportunity_source_data
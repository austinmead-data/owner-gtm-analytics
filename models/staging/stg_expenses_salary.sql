{{ config(materialized = 'view') }} 

-- Staging model for sales team salary and commissions data
-- Purpose: Cleans and standardizes raw compensation expense data from the GTM source.
-- Sales team compensation is used for fully-loaded CAC calculation by channel:
--   Inbound CAC  = advertising spend + inbound_sales_team
--   Outbound CAC = outbound_sales_team only (no ad spend attribution)
-- Depends on: gtm_case.expenses_salary_and_commissions

with expenses_salary_commissions_source_data as (
    select
        -- Convert month string (e.g. 'Jan-24') to a proper date for time-series analysis
        to_date(month, 'Mon-YY') as month

        -- Parse outbound sales team compensation from raw string format
        -- Covers SDR/BDR salaries + commissions for cold outreach motion
        -- Steps: strip non-numeric characters → convert commas to decimals → cast to number
        -- TRY_TO_NUMBER returns null rather than throwing an error on unparseable values
        , TRY_TO_NUMBER(
            REPLACE(
                REGEXP_REPLACE(outbound_sales_team, '[^0-9,]', ''),
                ',',
                '.'
            ),
            10,
            2
        ) as outbound_sales_team

        -- Parse inbound sales team compensation from raw string format
        -- Covers SDR salaries + commissions for handling marketing-generated leads
        -- Steps: strip non-numeric characters → convert commas to decimals → cast to number
        , TRY_TO_NUMBER(
            REPLACE(
                REGEXP_REPLACE(inbound_sales_team, '[^0-9,]', ''),
                ',',
                '.'
            ),
            10,
            2
        ) as inbound_sales_team

    from
        {{ source('gtm_case', 'expenses_salary_and_commissions') }}
)

select
    *
from
    expenses_salary_commissions_source_data
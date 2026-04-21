{{ config(materialized = 'view') }} 

-- Staging model for advertising spend data
-- Purpose: Cleans and standardizes raw advertising expense data from the GTM source.
-- Advertising spend is used for CAC calculation, channel efficiency, and ROI modeling.
-- Inbound CAC = advertising spend + inbound sales team compensation (see stg_salary_and_commissions)
-- Depends on: gtm_case.expenses_advertising

with expenses_advertising_source_data as (
    select
        -- Convert month string (e.g. 'Jan-24') to a proper date for time-series analysis
        to_date(month, 'Mon-YY') as month

        -- Parse advertising spend from raw string format
        -- Steps: strip non-numeric characters → convert commas to decimals → cast to number
        -- TRY_TO_NUMBER returns null rather than throwing an error on unparseable values
        , TRY_TO_NUMBER(
            REPLACE(
                REGEXP_REPLACE(advertising, '[^0-9,]', ''),
                ',',
                '.'
            ),
            10,
            2
        ) as advertising_spend

    from
        {{ source('gtm_case', 'expenses_advertising') }}
)

select
    *
from
    expenses_advertising_source_data
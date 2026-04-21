{{ config(materialized='view') }}

-- Staging model for leads data
-- Purpose: Cleans and standardizes raw lead data from the GTM source.
-- Covers both inbound leads (form submissions via paid ads) and outbound leads (BDR cold outreach).
-- This model serves as the foundation for lead funnel analysis, lead scoring, and CAC attribution.
-- Depends on: gtm_case.leads

with lead_source_data as (
    select
        lead_id

        -- Adjust form submission date by 2000 years to correct for known data issue in source
        -- Null form_submission_date indicates an outbound lead (no form submitted)
        , DATEADD(year, 2000, form_submission_date) as form_submission_date

        -- Classify lead channel based on presence of form submission date
        -- Inbound: generated through paid ads (Facebook/Google) → prospect fills out form on owner.com
        -- Outbound: generated through BDR cold outreach → no form submission
        , case when form_submission_date is not null 
            then 'Inbound Lead' 
            else 'Outbound Lead' 
          end as inbound_outbound

        -- Raw sales activity counts per channel
        , sales_call_count
        , sales_text_count
        , sales_email_count

        -- Total sales touches across all channels combined
        -- Coalesce to 0 to treat null activity as no activity rather than unknown
        , coalesce(sales_call_count,0) 
            + coalesce(sales_text_count,0) 
            + coalesce(sales_email_count,0) as total_sales_activities

        -- Sales activity timestamps for funnel timing and speed-to-lead analysis
        , first_sales_call_date
        , first_text_sent_date
        , first_meeting_booked_date
        , last_sales_call_date
        , last_sales_activity_date
        , last_sales_email_date

        -- Parse predicted sales volume from raw string format
        -- Used as primary LTV signal in lead scoring model
        -- Steps: strip non-numeric characters → convert commas to decimals → cast to number
        -- TRY_TO_NUMBER returns null rather than throwing an error on unparseable values
        , TRY_TO_NUMBER(
            REPLACE(REGEXP_REPLACE(predicted_sales_with_owner, '[^0-9,]', ''), ',', '.'),
            10, 2) as predicted_sales

        -- Raw marketplace array and derived count
        -- Marketplaces = third-party delivery apps (e.g. DoorDash, Uber Eats, Grubhub)
        -- Higher count = greater fee pain, stronger motivation to migrate to direct ordering
        -- Parse steps: replace single quotes with double quotes → replace None with null → parse JSON array
        , marketplaces_used
        , ARRAY_SIZE(PARSE_JSON(REPLACE(REPLACE(marketplaces_used, '''', '"'), 'None', 'null'))) as marketplaces_used_count

        -- Raw online ordering array and derived count
        -- Online ordering = direct ordering platforms (e.g. ChowNow, Square, Menufy, Shopify)
        -- Higher count = existing familiarity with direct ordering, stronger displacement opportunity
        , online_ordering_used
        , ARRAY_SIZE(PARSE_JSON(REPLACE(REPLACE(online_ordering_used, '''', '"'), 'None', 'null'))) as online_ordering_used_count

        -- Number of physical locations
        -- Multi-location operators compound LTV across locations
        -- Note: contains known data quality issues in source — outlier values should be treated with caution
        , location_count

        -- Cuisine type(s) associated with the business
        -- Stored as Python-style list string in source (e.g. ['Italian', 'American'])
        , cuisine_types

        -- Whether sales has connected with the decision maker (owner/operator)
        -- Key qualification signal — demos with decision makers have higher close rates
        , connected_with_decision_maker

        -- Current lead disposition status (e.g. New, Working, Sales Nurture, Disqualified)
        -- Used for lead bucketing in the prioritization dashboard
        , status 

        -- Foreign key to opportunity if lead has converted
        -- Null indicates lead has not yet converted to an opportunity
        , converted_opportunity_id
        
    from
        {{ source('gtm_case', 'leads') }}
)

select
    *
from
    lead_source_data
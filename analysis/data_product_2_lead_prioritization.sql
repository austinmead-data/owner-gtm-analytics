-- Data Product #2: Lead Prioritization Dashboard
-- Purpose: Surfaces unworked leads with high potential to convert to an Owner.com customer,
-- ranked by composite lead score to help reps focus outreach on the highest-value prospects.
-- With 27k+ leads in the database, without prioritization reps are effectively working blind.
-- Leads are bucketed into three action-based queues:
--   1. New (new_leads_prioritized)            → never contacted, needs first outreach
--   2. Nurture (nurtured_leads_prioritized)   → previously engaged, not ready to convert
--   3. Follow-up Required (follow_up_required_leads) → demo scheduled but did not occur
-- Scoring methodology:
--   Each lead is scored across 4 LTV-correlated dimensions using percent rank (0-1):
--     - Predicted sales volume
--     - Number of third-party marketplaces used (e.g. DoorDash, Uber Eats)
--     - Number of direct online ordering platforms used (e.g. ChowNow, Square)
--     - Number of locations
--   Composite score = equal-weighted average of all 4 percentiles
--   Equal weighting is a baseline assumption — regression against closed-won outcomes
--   should be used to validate and adjust weights over time
-- Leads already converted to an opportunity are excluded from all buckets

with cleaned_leads_in_scope as (
    -- Scope and clean all leads eligible for prioritization
    -- Excludes: converted leads, disqualified leads (incorrect info, not interested, etc.)
    -- Includes: all actionable statuses across new, nurture, and follow-up buckets
    select 
        lead_id

        -- Correct date offset — form_submission_date in source is off by 2000 years
        -- Null form_submission_date indicates an outbound lead (no form submitted)
        , DATEADD(year, 2000, form_submission_date) as form_submission_date

        -- Raw sales activity counts per channel
        , sales_call_count
        , sales_text_count
        , sales_email_count

        -- Total touches across all channels — coalesce to 0 to treat null as no activity
        , coalesce(sales_call_count, 0) + coalesce(sales_text_count, 0) + coalesce(sales_email_count, 0) as total_sales_activities

        -- Sales activity timestamps for funnel timing and recency analysis
        , first_sales_call_date
        , first_text_sent_date
        , first_meeting_booked_date
        , last_sales_call_date
        , last_sales_activity_date
        , last_sales_email_date

        -- Parse predicted sales volume from raw string format
        -- Steps: strip non-numeric characters → convert commas to decimals → cast to number
        -- TRY_TO_NUMBER returns null rather than throwing an error on unparseable values
        , TRY_TO_NUMBER(
            REPLACE(REGEXP_REPLACE(predicted_sales_with_owner, '[^0-9,]', ''), ',', '.'),
            10, 2) as predicted_sales

        -- Count of third-party marketplaces used (e.g. DoorDash, Uber Eats, Grubhub)
        -- Higher count = greater fee pain, stronger motivation to migrate to direct ordering
        -- Parse steps: replace single quotes → replace None with null → parse JSON array
        , ARRAY_SIZE(PARSE_JSON(REPLACE(REPLACE(marketplaces_used, '''', '"'), 'None', 'null'))) as marketplaces_used_count

        -- Count of direct online ordering platforms used (e.g. ChowNow, Square, Menufy)
        -- Higher count = existing familiarity with direct ordering, stronger displacement opportunity
        , ARRAY_SIZE(PARSE_JSON(REPLACE(REPLACE(online_ordering_used, '''', '"'), 'None', 'null'))) as online_ordering_used_count

        -- Number of physical locations — multi-location operators compound LTV across locations
        , location_count

        , cuisine_types
        , connected_with_decision_maker
        , status 
        , converted_opportunity_id

    from demo_db.gtm_case.leads

    where 
        -- Include all actionable lead statuses across the three priority buckets
        status in ('New', 'Restaurant Confirmed', 'Working', 'No Show', 'Sales Nurture', 'Marketing Nurture', 'Nurturing', 'Postpone')

        -- Exclude leads already converted to an opportunity
        and converted_opportunity_id is null
),

normalized_leads as (
    -- Normalize each scoring dimension to a 0-1 percentile rank
    -- PERCENT_RANK() = proportion of leads with a lower value than the current row
    -- nulls first = null values receive a score of 0 (treated as lowest priority)
    -- Percentile rank is preferred over min-max normalization because it is robust
    -- to outliers and ensures 0.5 always represents the median lead
    select 
        *
        , PERCENT_RANK() over (order by predicted_sales nulls first) as predicted_sales_percentile
        , PERCENT_RANK() over (order by marketplaces_used_count nulls first) as marketplaces_percentile
        , PERCENT_RANK() over (order by online_ordering_used_count nulls first) as online_ordering_percentile
        , PERCENT_RANK() over (order by location_count nulls first) as location_percentile
    from cleaned_leads_in_scope
),

new_leads_prioritized as (
    -- Bucket 1: New leads — never contacted, needs first outreach
    -- These represent immediate, low-effort revenue opportunity
    -- Sorted by composite score so highest priority leads surface first for reps
    select 
        lead_id
        -- Derive channel from form_submission_date presence
        , case when form_submission_date is not null then 'Inbound Lead' else 'Outbound Lead' end as inbound_outbound
        , status
        , last_sales_activity_date  -- typically null for new leads; non-null may indicate data quality issue
        , predicted_sales
        , marketplaces_used_count
        , online_ordering_used_count
        , location_count
        -- Normalized percentile scores per dimension (0-1)
        , predicted_sales_percentile
        , marketplaces_percentile
        , online_ordering_percentile
        , location_percentile
        -- Composite score: equal-weighted average of all 4 percentiles
        -- TODO: run regression against closed-won outcomes to validate and adjust weights
        , ((predicted_sales_percentile + marketplaces_percentile + online_ordering_percentile + location_percentile) / 4) as score
        , form_submission_date
    from normalized_leads 
    where status = 'New'
),

nurtured_leads_prioritized as (
    -- Bucket 2: Nurture leads — previously engaged but not ready to convert
    -- Key risk: unclear whether gaps in last_sales_activity_date reflect intentional
    -- re-engagement timing or broader prioritization slippage
    -- total_sales_activities included to show how much effort has already been invested
    select 
        lead_id
        , case when form_submission_date is not null then 'Inbound Lead' else 'Outbound Lead' end as inbound_outbound
        , status  -- expected values: 'Sales Nurture', 'Marketing Nurture', 'Nurturing'
        , last_sales_activity_date  -- long gaps may indicate slippage vs. intentional re-engagement
        , total_sales_activities    -- context for prior investment in this lead
        , predicted_sales
        , marketplaces_used_count
        , online_ordering_used_count
        , location_count
        , predicted_sales_percentile
        , marketplaces_percentile
        , online_ordering_percentile
        , location_percentile
        -- Composite score: equal-weighted average of all 4 percentiles
        -- TODO: run regression against closed-won outcomes to validate and adjust weights
        , ((predicted_sales_percentile + marketplaces_percentile + online_ordering_percentile + location_percentile) / 4) as score
        , form_submission_date
    from normalized_leads 
    where status in ('Sales Nurture', 'Marketing Nurture', 'Nurturing')
),

follow_up_required_leads as (
    -- Bucket 3: Follow-up required — demo was scheduled but did not occur
    -- These leads have already demonstrated buying intent by agreeing to a demo
    -- A no-show or postpone is not a rejection — treat as recoverable high-intent pipeline
    --   No Show  → lead booked a demo but did not attend
    --   Postpone → lead explicitly requested to reschedule; highest intent sub-bucket
    select 
        lead_id 
        , case when form_submission_date is not null then 'Inbound Lead' else 'Outbound Lead' end as inbound_outbound
        , status  -- expected values: 'No Show', 'Postpone'
        , last_sales_activity_date  -- signals how long ago the missed demo occurred
        , total_sales_activities    -- context for prior investment before no-show/postpone
        , predicted_sales 
        , marketplaces_used_count 
        , online_ordering_used_count 
        , location_count
        , predicted_sales_percentile 
        , marketplaces_percentile 
        , online_ordering_percentile 
        , location_percentile 
        -- Composite score: equal-weighted average of all 4 percentiles
        -- TODO: run regression against closed-won outcomes to validate and adjust weights
        , ((predicted_sales_percentile + marketplaces_percentile + online_ordering_percentile + location_percentile) / 4) as score
        , form_submission_date
    from normalized_leads
    where status in ('No Show', 'Postpone')
)

-- Final output: follow-up required leads ranked by composite score
-- Switch the final select to new_leads_prioritized or nurtured_leads_prioritized
-- to surface the other lead buckets
select * from follow_up_required_leads order by score desc
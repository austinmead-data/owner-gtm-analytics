{{ config(materialized = 'view') }} 

-- Opportunity Channel Attribution Model
-- Purpose: Classifies each opportunity as Inbound or Outbound based on the lead that generated it.
-- Opportunities do not natively carry channel attribution in the source — this model
-- bridges stg_leads and stg_opportunities to tag each opportunity with its originating channel.
-- Channel classification:
--   Inbound  → lead had a form_submission_date (prospect submitted form via paid ad)
--   Outbound → lead had no form_submission_date (prospect was sourced via BDR cold outreach)
-- Used downstream for channel-level funnel analysis, win rates, and CAC:LTV by channel.
-- Depends on: stg_leads, stg_opportunities

with inbound_opportunities as (
    -- Identify opportunity IDs that originated from inbound leads
    -- Inbound leads have a form_submission_date (generated via Facebook/Google paid ads)
    select
        distinct case
            when form_submission_date is not null then converted_opportunity_id
        end as inbound_opportunity_id
    from
        {{ ref('stg_leads') }}
),

outbound_opportunities as (
    -- Identify opportunity IDs that originated from outbound leads
    -- Outbound leads have no form_submission_date (generated via BDR cold outreach)
    select
        distinct case
            when form_submission_date is null then converted_opportunity_id
        end as outbound_opportunity_id
    from
        {{ ref('stg_leads') }}
),

select
    opportunities.opportunity_id

    -- Tag each opportunity with its originating channel
    -- Unclassified = opportunity exists in CRM but has no matching lead record
    , case
        when inbound_opportunities.inbound_opportunity_id is not null then 'Inbound'
        when outbound_opportunities.outbound_opportunity_id is not null then 'Outbound'
        else 'Unclassified'
    end as inbound_outbound_channel

from
    {{ ref('stg_opportunities') }} as opportunities

    -- Left joins preserve all opportunities, including those without a matching lead
    left join inbound_opportunities 
        on opportunities.opportunity_id = inbound_opportunities.inbound_opportunity_id
    
    -- Left joins preserve all opportunities, including those without a matching lead
    left join outbound_opportunities 
        on opportunities.opportunity_id = outbound_opportunities.outbound_opportunity_id


--  GT 30 dpd
with arrears_status_base as (
    select
        nr_lnng as loan_number,
        kd_stat_achtrstnd_oms as arrears_status,
        dtm_ing_stat_achtrstnd as arrears_status_entry_date,
        etl_updated
    from bo_arrears_status_arrears
    where 1=1
    qualify max(etl_updated) over (partition by loan_number, arrears_status_entry_date) = etl_updated
),
account_status_filter as (
    select
        loan_identifier_number as loan_number,
        account_status in ('REOT', 'RDMD') as is_reot_or_rmdb
    from residential_real_estate_loan_nl
    where etl_updated = (select max(etl_updated) from residential_real_estate_loan_nl)
        and account_status in ('REOT', 'RDMD')
    group by 1, 2
),
arrears_flags as (
    select
        loan_number,
        arrears_status,
        arrears_status_entry_date,
        row_number() over (partition by loan_number order by arrears_status_entry_date desc) as rn,
        max(case when arrears_status = 'Achterstand gesignaleerd' then 1 else 0 end) over (partition by loan_number) as has_signaled
    from arrears_status_base
    where arrears_status in ('Achterstand ingelopen', 'Achterstand gesignaleerd')
),
loan_management_part as (
    select distinct
        nr_lnng as loan_number,
        nr_lnngdl as loan_part_number,
        kd_lnngdl_stat_aktl as loan_part_status
    from bo_loan_management_loan_part
    where lower(kd_lnngdl_stat_aktl) = 'b'
    qualify max(etl_updated) over (partition by nr_lnng, nr_lnngdl) = etl_updated
),
arrears_loan as (
    select distinct
        nr_lnng as loan_number,
        kd_catgor_debtr_oms as debtor_category,
        per_bkng_ing_achtrstnd as arrears_booking_period_start,
        per_bkng_eind_achtrstnd as arrears_booking_period_end,
        etl_updated
    from bo_loan_arrears as a
    qualify max(etl_updated) over (partition by nr_lnng, kd_catgor_debtr_oms, per_bkng_ing_achtrstnd) = etl_updated
),
last_arrears as (
    select
        lmp.loan_number,
        af.arrears_status = 'Achterstand ingelopen' as is_backlog_check,
        af.arrears_status_entry_date as last_arrears_status_entry_date,
        max(arrears_booking_period_start) as last_arrears_booking_period_start
    from (select distinct loan_number from loan_management_part where lower(loan_part_status) ='b') as lmp
    inner join arrears_loan as al
        on lmp.loan_number = al.loan_number
        and arrears_booking_period_end is null
    left join arrears_flags as af
        on lmp.loan_number = af.loan_number
        -- needs to have backlog signaled
        and has_signaled = 1
        -- get last row to use in is_backlog_check column
        and rn = 1
    group by 1, 2, 3
),
account_management_booking as (
    select distinct
        nr_lnng as loan_number,
        nr_lnngdl as loan_part_number,
        per_bkng as booking_month,
        bedr_bkng as booking_amount,
        kd_srt_bkng as booking_type,
        kd_bkng_kmbntie as booking_combination,
        kd_tpe_rek as account_type,
        kd_srt_rek as financial_account_type,
        ind_deb_cred as credit_debit_entry,
        dtm_verwrk_bkng as booking_entry_ts,
        etl_updated
    from bo_account_management_booking as b
    qualify max(etl_updated) over (partition by nr_lnng, nr_lnngdl, per_bkng, kd_srt_bkng, kd_tpe_rek, kd_srt_rek, ind_deb_cred, dtm_verwrk_bkng, bedr_bkng) = etl_updated
),
booked_amounts as (
select
    loan_number,
    booking_month,
    sum(case
        when amb.credit_debit_entry = 'D' then amb.booking_amount
        else amb.booking_amount * -1.0
    end) as arrears_balance
from account_management_booking as amb
where lower(financial_account_type) = 'dbh'
    and booking_combination not in ('247','642', '242') --removing DDRs and odd 'Bestemmen ontvangst COE naar DBH'
group by 1, 2
)
select
    ba.loan_number,
    ba.booking_month::date,
    la.last_arrears_booking_period_start::date,
    la.last_arrears_status_entry_date::date,
    -- we take either the latest arrears date from stg_mortgage__arrears_loan or latest timestamp of arrears_flag when it exists
    greatest (la.last_arrears_booking_period_start::date, la.last_arrears_status_entry_date::date) as latest_arrears_date,
    ba.arrears_balance,
    ba.arrears_balance <= 100 as is_below_100_arrers_balance,
    la.is_backlog_check,
    coalesce(asf.is_reot_or_rmdb, false) as is_reot_or_rmdb_exclusion,
    is_below_100_arrers_balance or la.is_backlog_check or is_reot_or_rmdb_exclusion as is_arrears_exclusion,
    date_diff('day',latest_arrears_date, current_date) as data_days_past_due,
    case
        when data_days_past_due <= 30 then '<=30DPD'
        when data_days_past_due <= 60 then '>30DPD'
        when data_days_past_due <= 90 then '>60DPD'
        when data_days_past_due <= 180 then '>90DPD'
        else '>180DPD'
    end as data_days_past_due_bucket,
    getdate() as last_query_run_timestamp
from booked_amounts as ba
inner join last_arrears as la
    on ba.loan_number = la.loan_number
    and ba.booking_month >= la.last_arrears_booking_period_start
left join account_status_filter as asf
    on ba.loan_number = asf.loan_number
where not is_arrears_exclusion
qualify row_number() over(partition by ba.loan_number order by ba.booking_month desc) = 1
order by 1;


--- Behavioral abnormalities
--- bad behaviour, may only care about cases where arrears are greater than 100 but not sure yet
--- also Mark unsure if he wanted a UPPER(TRIM(reason_for_arrears)) = 'SLECHT BUDGETBEHEER' to be a condition
--- ^ sometimes people miss the first payment by accident, if they completed their payment plan, not risky
SELECT
    contract_number,
    reason_for_arrears,
    payment_behavior,
    payment_arrangement_status,
    date_determination_rent_out_financed_property,
    date_determination_payment_holiday,
    replace(arrears_amount, ',', '.')::float AS arrears_amount,
    ewa.etl_updated etl_updated_early_warning_arrear,
    loan.etl_updated etl_updated_residential_real_estate_loan_nl,
    max(reporting_date) latest_reporting_date
FROM public.early_warning_arrear ewa
JOIN residential_real_estate_loan_nl loan
ON ewa.contract_number = loan.loan_identifier_number
and loan.etl_updated = (SELECT max(etl_updated) FROM public.residential_real_estate_loan_nl)
WHERE
    date_trunc('month', reporting_date) between
            date_trunc('month', current_date - interval '2 month')
            and current_date
  AND UPPER(TRIM(account_status)) ='PERF'
  and  REPLACE(arrears_amount, ',','.')::NUMERIC(10,2) > 100
    AND ( ---  early = below 30, late = above 60+
        -- 1. Reason: Convert to UPPER to catch 'SLECHT BUDGETBEHEER'
     UPPER(TRIM(reason_for_arrears)) = 'SLECHT BUDGETBEHEER'
       OR
        -- 2. Behavior: Convert to UPPER to catch 'SLEPER'
        UPPER(TRIM(payment_behavior)) = 'SLEPER'
       OR
        -- Use partial match with UPPER for the long string
       UPPER(payment_behavior) LIKE 'R%'
      OR
        -- 3. Arrangement: Convert to UPPER
     UPPER(TRIM(payment_arrangement_status)) = 'BROKEN'
    and ewa.etl_updated = (SELECT max(etl_updated) FROM public.early_warning_arrear)
    ) group by 1,2,3,4,5,6,7,8,9
    
    
 -- SDDR
    
with account_status_filter as (
    select
        loan_identifier_number as loan_number,
        listaggdistinct (account_status, ', ') as account_status_flag_list,
        max(to_date(regexp_substr(etl_source_file, 'datavelden_\\d{3}_(\\d{4}_\\d{2})', 1, 1, 'e'), 'YYYY_MM')) as last_reporting_date
    from residential_real_estate_loan_nl
    where etl_updated = (select max(etl_updated) from residential_real_estate_loan_nl)
    group by 1
),
loan_management_part as (
    select
        nr_lnng as loan_number,
        bedr_hfdsm_lnngdl as original_loan_amount
    from bo_loan_management_loan_part
    where kd_lnngdl_stat_aktl = 'B'  -- loan_part_status = 'B' (management status)
    qualify max(etl_updated) over (partition by md5(nr_lnng || nr_lnngdl)) = etl_updated
),

loan_management as (
    select
        nr_lnng as loan_number,
        nr_klnt as customer_id
    from bo_loan_management_loan as l
    qualify max(etl_updated) over (partition by md5(nr_lnng || nr_klnt)) = etl_updated
),

account_bookings as (
    select
        nr_lnng as loan_number,
        kd_bkng_kmbntie as booking_combination,
        dtm_verwrk_bkng as booking_entry_ts
    from bo_account_management_booking
    where kd_srt_rek = 'DBH'  -- financial_account_type = 'DBH' (Debtor)
        and kd_bkng_kmbntie in ('247', '642')
        and bedr_bkng < 0  -- booking_amount < 0
        and dtm_verwrk_bkng >= date_trunc('month', getdate() - interval '3 month')
    qualify max(etl_updated) over (partition by md5(nr_lnng || nr_lnngdl || per_bkng || kd_srt_bkng || kd_tpe_rek || kd_srt_rek || ind_deb_cred || dtm_verwrk_bkng || bedr_bkng)) = etl_updated
),

-- Identify arrears period starts using source table logic
arrears_status_change as (
    select
        nr_lnng as loan_number,
        kd_stat_achtrstnd_oms as arrears_status,
        dtm_ing_stat_achtrstnd as arrears_status_entry_date,
        case
            when kd_stat_achtrstnd_oms = 'Achterstand gesignaleerd' then 1
            when lag(kd_stat_achtrstnd_oms, 1) over (partition by nr_lnng order by dtm_ing_stat_achtrstnd) = 'Achterstand ingelopen'
                and kd_stat_achtrstnd_oms = 'Achterstand gesignaleerd' then 1
            else 0
        end as is_period_start
    from bo_arrears_status_arrears as a
    qualify max(etl_updated) over (partition by nr_lnng, dtm_ing_stat_achtrstnd) = etl_updated
),

arrears_period_identification as (
    select
        loan_number,
        arrears_status,
        arrears_status_entry_date,
        sum(is_period_start) over (partition by loan_number order by arrears_status_entry_date rows unbounded preceding) as arrears_period_number
    from arrears_status_change
),

arrears_periods as (
    select
        loan_number,
        arrears_period_number,
        min(case when arrears_status = 'Achterstand gesignaleerd' then arrears_status_entry_date end)
            over (partition by loan_number, arrears_period_number) as arrears_period_start
    from arrears_period_identification
),

-- Exclude loans with >= 2 arrears periods in past 12 months
arrears_loans as (
    select
        loan_number,
        count(distinct arrears_period_start) as arrears_count
    from arrears_periods
    where arrears_period_start >= dateadd(month, -12, getdate())
    group by 1
    having count(distinct arrears_period_start) >= 2
),

cancellations as (
    select distinct
        l.loan_number,
        ab.booking_entry_ts,
        ab.booking_combination as cancellations
    from account_bookings ab
    inner join loan_management l
        on ab.loan_number = l.loan_number
    left join arrears_loans ar
        on l.loan_number = ar.loan_number
    where ar.loan_number is null
),

final as (
    select
        lmp.loan_number,
        case when account_status_flag_list like '%REOT%' or account_status_flag_list like '%RDMD%' or account_status_flag_list like '%DFLT%'
            then true else false end as is_reot_or_rmdb_or_dflt_exclusion,
        asf.account_status_flag_list,
        asf.last_reporting_date,
        max(c.booking_entry_ts) as last_direct_debit_ts,
        sum(lmp.original_loan_amount) as total_loan_amount
    from loan_management_part lmp
    inner join cancellations c
        on lmp.loan_number = c.loan_number
    left join account_status_filter asf
        on lmp.loan_number = asf.loan_number
    group by 1, 2, 3, 4
)

select
    loan_number,
    total_loan_amount,
    last_direct_debit_ts::date as last_direct_debit_date,
    last_reporting_date,
    last_direct_debit_date < last_reporting_date as is_direct_debit_before_last_reporting_date,
    account_status_flag_list,
    is_reot_or_rmdb_or_dflt_exclusion,
    is_direct_debit_before_last_reporting_date or is_reot_or_rmdb_or_dflt_exclusion as is_row_to_be_excluded,
    getdate() as last_query_run_timestamp
from final
where not is_row_to_be_excluded
order by 1;




-- Temporary Debt service disruption
--- Potential / temporary debt service disruption
--- a lot of customers have 0 in arrears, still display them because they now have adverse conditions
SELECT
    contract_number,
    reason_for_arrears,
    start_date_of_wage_garnishment,
    date_request_budget_plan_income_and_expenses,
    date_detection_wsnp,
    replace(arrears_amount, ',', '.')::float AS arrears_amount,
       ewa.etl_updated etl_updated_early_warning_arrear,
    loan.etl_updated etl_updated_residential_real_estate_loan_nl,
    max(reporting_date) latest_reporting_date
FROM public.early_warning_arrear ewa
JOIN residential_real_estate_loan_nl loan
ON ewa.contract_number = loan.loan_identifier_number
and loan.etl_updated = (SELECT max(etl_updated) FROM public.residential_real_estate_loan_nl)
WHERE
    -- 1. Ensure we look at the latest snapshot
    ewa.etl_updated = (SELECT MAX(etl_updated) FROM public.early_warning_arrear)
    and date_trunc('month', reporting_date) between
            date_trunc('month', current_date - interval '2 month')
            and current_date
  AND UPPER(TRIM(account_status)) = 'PERF'
    AND (
        -- CRITERIA 1: Reason is NOT 'SLECHT BUDGETBEHEER' (and not empty)
        (
            UPPER(TRIM(reason_for_arrears)) <> 'SLECHT BUDGETBEHEER'
            AND reason_for_arrears IS NOT NULL
            AND TRIM(reason_for_arrears) <> ''
        )

        OR --- no customers fall under this
        -- CRITERIA 2: Wage Garnishment Date is filled
        (start_date_of_wage_garnishment IS NOT NULL)

        OR --- the dates for this and the condition below are Jan 19 0001, are they reliable?
        -- CRITERIA 3: Budget Plan Date is filled
        (date_request_budget_plan_income_and_expenses IS NOT NULL)

        OR
        -- CRITERIA 4: WSNP Date is filled
        (date_detection_wsnp IS NOT NULL)
    ) group by 1,2,3,4,5,6,7,8;


-- Collateral related
with loan_increase_filter as (
    select
        loannumber::varchar as loan_identifier_number,
        oldofkaapplicationtype IN ('Raise', 'ConversionRaise') as is_loan_increase_flag,
        listagg(oldofkaapplicationtype, ', ') as offer_application_flag_list
    from mo_mortgage_application_and_offer_application
    where etl_updated = (select max(etl_updated) from mo_mortgage_application_and_offer_application)
        and oldofkaapplicationtype IN ('Raise', 'ConversionRaise')
    group by 1, 2
),
account_status_filter as (
    select
        loan_identifier_number,
        account_status in ('REOT', 'RDMD') as is_account_status_filter,
        listagg(account_status, ', ') as account_status_flag_list
    from residential_real_estate_loan_nl
    where etl_updated = (select max(etl_updated) from residential_real_estate_loan_nl)
        and account_status in ('REOT', 'RDMD')
    group by 1, 2
),
dedup as (
    select
        property_identifier,
        loan_identifier_number,
        loan_identifier_part, -- only take first valuation amount from 101?
        loan_identifier,
        round(valuation_amount) as valuation_amount,
        current_valuation_amount,
        to_date(regexp_substr(etl_source_file, 'datavelden_\\d{3}_(\\d{4}_\\d{2})', 1, 1, 'e'), 'YYYY_MM') as reporting_date
    from residential_real_estate_customer_nl
    group by 1, 2, 3, 4, 5, 6, 7
),
last_valuation as (
    select
        property_identifier,
        loan_identifier_number,
        reporting_date as last_valuation_date,
        sum(current_valuation_amount) as last_valuation_amount
    from dedup
    group by 1, 2, 3
    qualify row_number() over(partition by loan_identifier_number order by last_valuation_date desc) = 1
),
prev_12_month_valuation as (
    select
        d.property_identifier,
        d.loan_identifier_number,
        d.reporting_date as first_valuation_date,
        sum(d.current_valuation_amount) as prev_12_month_valuation_amount
    from dedup as d
    inner join last_valuation as lv using (property_identifier)
    where d.reporting_date = date_add('month', -12, lv.last_valuation_date)
    group by 1, 2, 3
)
select
        fv.property_identifier,
        fv.loan_identifier_number,
        fv.first_valuation_date,
        fv.prev_12_month_valuation_amount,
        lv.last_valuation_date,
        lv.last_valuation_amount,
        coalesce(lif.is_loan_increase_flag, false) as is_loan_increase_flag,
        lif.offer_application_flag_list,
        coalesce(asf.is_account_status_filter, false) as is_account_status_filter,
        asf.account_status_flag_list,
        -- Calculate percentage change
        round(
            ((lv.last_valuation_amount::numeric - fv.prev_12_month_valuation_amount::numeric)
             / nullif(fv.prev_12_month_valuation_amount::numeric, 0)) * 100,
            2
        ) as pct_change,
        -- Calculate absolute change
        lv.last_valuation_amount::numeric - fv.prev_12_month_valuation_amount::numeric as value_change,
        -- Flag for 10% or more decline
        pct_change <= -10 as decline_10pct_or_more,
        is_loan_increase_flag or is_account_status_filter or last_valuation_amount = 0 as is_to_be_excluded,
        getdate() as last_query_run_timestamp
from prev_12_month_valuation as fv
left join last_valuation as lv using (property_identifier, loan_identifier_number)
left join account_status_filter as asf using (loan_identifier_number)
left join loan_increase_filter as lif using (loan_identifier_number)
-- Filter for declines of 10% or more
where 1=1
and decline_10pct_or_more
and not is_to_be_excluded



-- LTV
--- LTV --- added Alfred's totals
WITH  loan_sum as (
    SELECT loan_identifier_number,
           rrel.etl_updated etl_updated_residential_real_estate_loan_nl,
           account_status,
           sum(current_balance) current_balance,
    sum(original_balance) original_balance
        FROM  residential_real_estate_loan_nl rrel
WHERE rrel.etl_updated = (SELECT max(etl_updated) from residential_real_estate_loan_nl)
     and UPPER(TRIM(rrel.account_status)) not in ('REOT', 'RDMD')
group by 1,2,3
), CalculatedLoans AS (
    SELECT
    rrec.loan_identifier_number,
    current_balance,
    original_balance,
    etl_updated_residential_real_estate_loan_nl,
    rrec.etl_updated etl_updated_residential_real_estate_customer_nl,
    MAX(TRY_CAST(current_loan_to_value AS NUMERIC(10,2))) AS cltv,
    MAX(TRY_CAST(original_loan_to_value AS NUMERIC(10,2))) AS oltv,
    sum(current_valuation_amount) current_valuation_amount,
    sum(valuation_amount) valuation_amount
    from residential_real_estate_customer_nl rrec
              LEFT JOIN loan_sum ls
                   ON CAST(rrec.loan_identifier_number AS VARCHAR) = CAST(ls.loan_identifier_number AS VARCHAR)
    WHERE rrec.etl_updated = (SELECT max(etl_updated) from residential_real_estate_customer_nl)
group by 1,2,3,4,5
    )
SELECT DISTINCT
    loan_identifier_number,
    current_balance,
    original_balance,
    current_valuation_amount,
    valuation_amount,
    cltv AS current_ltv,
    oltv AS original_ltv,
    (cltv - oltv) AS ltv_increase,
    etl_updated_residential_real_estate_customer_nl,
    etl_updated_residential_real_estate_loan_nl
FROM CalculatedLoans
WHERE current_valuation_amount IS NOT NULL
    AND valuation_amount > 0
    AND oltv IS NOT NULL
    AND oltv > 0
    -- THE LOGIC
    AND (
        -- OPTION A: Deterioration (Risk of Value Drop)
        (
            (cltv - oltv) >= 10  -- Increase is 10% or more
            AND cltv >= 80       -- Ends up in danger zone
        )
        OR
        -- OPTION B: Underwater (Risk of Negative Equity)
        (
            cltv > 100 -- It is currently underwater
            AND (
                -- SUB-RULE: When do we flag >100 cases?
                -- 1. Flag if it started safe (it drifted underwater)
                oltv <= 100
                OR
                -- 2. Flag if it is EXTREMELY high (above the 106% sustainability cap)
                cltv > 106
            )
        )
    );


-- High risk bullet loans
with all_data as (SELECT distinct rrec.loan_identifier_number,
                              rrec.loan_identifier_part,
                              payment_type,
                              account_status,
                              loan.dtm_rnteaftrk date_interest_rate_deductibility,
                               ---- loan_identifier_number, count(distinct current_loan_to_value)
                              rrel.date_of_loan_maturity::DATE as   date_of_loan_maturity,
                              -- METRIC: Balloon Amount
                              rrel.balloon_amount,
                              round(current_loan_to_value, 2) current_loan_to_value,
              DATEDIFF(day, CURRENT_DATE, CAST(rrel.date_of_loan_maturity AS DATE)) / 365.0 AS years_until_loan_maturity,
    dmg.type retirement,
    DATEDIFF(day, CURRENT_DATE, CAST(loan.dtm_rnteaftrk AS DATE)) / 365.0 AS years_until_interest_rate_deductibility,
    rrec.etl_updated etl_updated_residential_real_estate_customer_nl,
    rrel.etl_updated etl_updated_residential_real_estate_loan_nl,
    loan.etl_updated etl_updated_bo_loan_management_loan_part
              from residential_real_estate_customer_nl rrec
              LEFT JOIN residential_real_estate_loan_nl rrel
                   ON CAST(rrec.loan_identifier_number AS VARCHAR) = CAST(rrel.loan_identifier_number AS VARCHAR)
                       AND rrel.etl_updated = (SELECT MAX(etl_updated) FROM residential_real_estate_loan_nl)
                       and CAST(rrel.loan_identifier_part AS VARCHAR) = CAST(rrec.loan_identifier_part AS VARCHAR)
              LEFT JOIN dbt.dutch_mortgage_governance dmg
                    ON CAST(rrec.loan_identifier_number AS VARCHAR) = CAST(dmg.loan_number AS VARCHAR)
                        and dmg.type like 'Retirement%'
              LEFT JOIN bo_loan_management_loan_part loan
                  ON CAST(rrec.loan_identifier_number AS VARCHAR) = CAST(loan.nr_lnng AS VARCHAR)
                     and CAST(rrec.loan_identifier_part AS VARCHAR) = CAST(loan.nr_lnngdl AS VARCHAR)
                     and loan.etl_updated = (SELECT MAX(etl_updated) FROM bo_loan_management_loan_part)
              where rrec.etl_updated = (SELECT MAX(etl_updated) FROM residential_real_estate_customer_nl)
                and current_loan_to_value::DECIMAL(10, 5) > 50
                AND UPPER(TRIM(rrel.payment_type)) = 'BLLT' --- only take bullet loans
                -- FIXED COLUMN NAME BELOW:
                AND UPPER(TRIM(rrel.account_status)) NOT IN ('REOT', 'RDMD')
               and loan_term <> 30
              and kd_bel_box <> 3
              ),
extremes as (SELECT loan_identifier_number,
       payment_type,
       account_status,
       retirement,
       etl_updated_residential_real_estate_customer_nl,
   etl_updated_residential_real_estate_loan_nl,
    etl_updated_bo_loan_management_loan_part,
       min(date_interest_rate_deductibility) earliest_date_interest_rate_deductibility,
       min(date_of_loan_maturity) earliest_date_of_loan_maturity,
       max(current_loan_to_value) cltv,
       min(years_until_loan_maturity) min_years_until_loan_maturity,
       min(years_until_interest_rate_deductibility) min_years_until_interest_rate_deductibility
       FROM all_data
       group by 1,2,3,4,5,6,7),
risk_categorizations as (
SELECT *,
       CASE WHEN cltv > 100 OR ( --- A13 to A16 (see gsheet below)
           cltv > 80 and (min_years_until_loan_maturity <= 10 --- A9 to A10
               or
               retirement is not null
               or
               min_years_until_interest_rate_deductibility <= 10)
           ) OR ( --- A5
           cltv > 5 and (min_years_until_loan_maturity <= 5
               or
               retirement ilike '%5%'
               or
               min_years_until_interest_rate_deductibility <= 5)
           ) then 'Very High'
           WHEN cltv > 80 then 'High'
           WHEN cltv > 50 and (
               min_years_until_loan_maturity <= 10
               or
               retirement is not null
               or
               min_years_until_interest_rate_deductibility <= 10
               ) THEN 'High' ELSE 'Medium' END as bullet_loan_risk,
    CASE
when min_years_until_loan_maturity <= 10 then 'Yrs to Loan Maturity'
WHEN min_years_until_interest_rate_deductibility <= 10 then 'Yrs to Interest Rate Deductibility'
WHEN retirement is not null then 'Retirement within 10y' ELSE 'CLTV' END one_reason_for_risk
FROM extremes
where
    cltv > 50)
SELECT
    sum(case when bullet_loan_risk = 'High' then balloon_amount END) high_risk_bullet_loans_eur,
    sum(balloon_amount) total_bullet_loans_eur,
    sum(case when bullet_loan_risk = 'High' then balloon_amount END) / sum(balloon_amount) share_high_risk_bullet_loans_eur,
    (SELECT max(etl_updated_residential_real_estate_customer_nl) FROM risk_categorizations) etl_updated_residential_real_estate_customer_nl,
    (SELECT max(etl_updated_residential_real_estate_loan_nl) FROM risk_categorizations) etl_updated_residential_real_estate_loan_nl,
    (SELECT max(etl_updated_bo_loan_management_loan_part) FROM risk_categorizations) etl_updated_bo_loan_management_loan_part
FROM residential_real_estate_loan_nl rrel
LEFT JOIN risk_categorizations risk ON rrel.loan_identifier_number = risk.loan_identifier_number
 where
     UPPER(TRIM(rrel.payment_type)) = 'BLLT' --- only take bullet loans
    -- FIXED COLUMN NAME BELOW:
    AND UPPER(TRIM(rrel.account_status)) NOT IN ('REOT', 'RDMD') -- Mark requested this
    and rrel.loan_term <> 30 --- Remove bridge loans at request of Mark
    and rrel.etl_updated = (SELECT MAX(etl_updated) FROM residential_real_estate_loan_nl)
group by 4,5,6


-- Housing bubble
--- Housing Bubble (statuses: https://github.com/n26/zurich/blob/0adef6771b09f16ffeb86349087b7bd2b4fa84f4/src/models/fra/live/models/marts/financial_empowerment/mortgages/dutch_mortgages/dutch_mortgage_pipeline.sql#L41)
with last_loan_index AS ( --- only take the most recent loan's application
    SELECT
        loannumber,
        max(applicationindexnumber) last_index
    FROM mo_loan_application_in_process
    WHERE etl_updated = (SELECT MAX(etl_updated) FROM mo_loan_application_in_process)
    group by 1
), loan_values as ( --- gets LTV and creditamount from mo_loan_application_in_process
SELECT
    m.loannumber,
    guaranteetype,
    loantomarketvalue,
    etl_updated etl_updated_mo_loan_application_in_process,
    SUM(COALESCE(TRY_CAST(loansum AS NUMERIC(18,2)), 0)) AS loansum
FROM mo_loan_application_in_process m
JOIN last_loan_index lli
    ON m.loannumber = lli.loannumber
           and applicationindexnumber = lli.last_index
WHERE etl_updated = (SELECT MAX(etl_updated) FROM mo_loan_application_in_process)
AND UPPER(TRIM(guaranteetype)) = 'NA'
AND TRY_CAST(loantomarketvalue AS NUMERIC(10,2)) > 90
AND etl_updated = (SELECT MAX(etl_updated) FROM mo_loan_application_in_process)
group by 1,2,3,4),
    last_status_change_in_loans as ( --- checks last app/offer status changedate from mo_mortgage_application_and_offer_status
    SELECT
        loannumber,
        max(changedate) last_change
    FROM mo_mortgage_application_and_offer_status
    WHERE etl_updated = (SELECT MAX(etl_updated) FROM mo_mortgage_application_and_offer_status)
    and loannumber in (SELECT loannumber FROM loan_values)
    group by 1),
    loan_values_with_status AS (
    SELECT
        mmaaos.loannumber,
        internal,
        last_change,
        guaranteetype,
        loantomarketvalue,
        etl_updated_mo_loan_application_in_process,
        etL_updated etl_updated_mo_mortgage_application_and_offer_status,
        loansum
    FROM mo_mortgage_application_and_offer_status mmaaos
    JOIN last_status_change_in_loans lcl
        ON mmaaos.loannumber = lcl.loannumber
               AND mmaaos.changedate = lcl.last_change
    JOIN loan_values lv
        ON mmaaos.loannumber = lv.loannumber
    WHERE etl_updated = (SELECT MAX(etl_updated) FROM mo_mortgage_application_and_offer_status)
    AND internal IN ('OfferMade', 'OfferBeingAltered', 'OfferDetailsCompleted',
     'AssessmentIncompleteAfterChange',
'AssessmentPositiveAfterChange',
'AssessmentNegativeAfterChange', --- statuses preceding are ""proposal_made""
'OfferSigned', 'ReceivingDocuments', 'DocumentsReceived',
'AdditionalDocsRequested', 'FirstApprovalToBeComfirmed',
'RiskAssessmentRequired', 'ReservationsLifted',
'AssessmentIncompleteAfterOffer',
'AssessmentNegativeAfterOffer',
'AssessmentPositiveAfterOffer', --- statuses preceding are ""proposal_received""
'AgreementMade', --- status is ""agreement_made""
'AgreementReceived', 'AdministrativeDocumentsReceived',
'CreditApproved', 'PaymentForPassingDeedPrepared',
'FinalNotaryDocumentsSent') --- statuses preceding are ""credit_accepted""
    ),
     PortfolioVolume AS (
         --  Current Portfolio Amount (Current Balance Only)
         -- -- account status is only PERF or ARRE
         SELECT loan_identifier_number,
                etl_updated etl_updated_residential_real_estate_loan_nl,
                SUM(COALESCE(TRY_CAST(current_balance AS NUMERIC(18,2)), 0)) AS portfolio_sum
         FROM residential_real_estate_loan_nl
         WHERE
           -- Alleen de laatste snapshot
             etl_updated = (SELECT MAX(etl_updated) FROM residential_real_estate_loan_nl)
           -- Alleen actieve leningen (Performing & Arrears)
           AND UPPER(TRIM(account_status)) NOT IN ('RDMD', 'REOT') --- previously PERF and ARRE but changed by Mark, should include all on books
         group by 1,2)
-- STAP 3: De finale berekening
SELECT COALESCE((SELECT SUM(loansum) FROM loan_values_with_status),0) AS ">Non-NHG 90% LTV total application volume",
       (SELECT SUM(portfolio_sum) from PortfolioVolume) AS "Total current balance Neo portfolio",
       -- De deling
       COALESCE((SELECT SUM(loansum) FROM loan_values_with_status)
           / (SELECT SUM(portfolio_sum) from PortfolioVolume),0)  AS "Exposure Ratio (%)",
    (SELECT MAX(etl_updated_mo_loan_application_in_process) from loan_values_with_status) etl_updated_mo_loan_application_in_process,
    (SELECT MAX(etl_updated_mo_mortgage_application_and_offer_status) from loan_values_with_status) etl_updated_mo_mortgage_application_and_offer_status,
    (SELECT MAX(etl_updated_residential_real_estate_loan_nl) from PortfolioVolume) etl_updated_residential_real_estate_loan_nl
    
    
-- Decline in housing prices
--- Decline in Housing Prices
WITH HighLTV_IDs AS (
    -- STAP 1: De lijst met leningen > 90% LTV (uit de customer tabel)
    SELECT DISTINCT
        loan_identifier_number,
    etl_updated etl_updated_residential_real_estate_customer_nl
    FROM
        residential_real_estate_customer_nl
    WHERE
        etl_updated = (SELECT MAX(etl_updated) FROM residential_real_estate_customer_nl)
        AND TRY_CAST(current_loan_to_value AS NUMERIC(10,2)) > 90
),

ActiveLoans AS (
    -- STAP 2: Alle actieve leningen ophalen met hun data
    SELECT
        loan_identifier_number,
        etl_updated etl_updated_residential_real_estate_loan_nl,
        COALESCE(TRY_CAST(current_balance AS NUMERIC(18,2)), 0) AS balance,
        TRIM(subsidy_received) AS subsidy_code -- We trimmen spaties weg voor de zekerheid
    FROM
        residential_real_estate_loan_nl
    WHERE
        etl_updated = (SELECT MAX(etl_updated) FROM residential_real_estate_loan_nl)
        AND UPPER(TRIM(account_status)) NOT IN ('RDMD', 'REOT')
)

-- STAP 3: De segmentatie
 SELECT
    -- TOTAAL 1: De complete portefeuille (Blijft ~1,361 Miljard)
    SUM(loans.balance) AS total_oustanding_neo_portfolio,

    -- TOTAAL 2: Totaal NHG (Ongeacht LTV)
    SUM(CASE
        WHEN loans.subsidy_code = 'Nationale Hypotheek Garantie' THEN loans.balance
        ELSE 0
    END) AS total_oustanding_balance_nhg,

    -- SPLIT A: NHG met > 90% LTV (Laag Risico ondanks hoge LTV)
    SUM(CASE
        WHEN loans.subsidy_code = 'Nationale Hypotheek Garantie'
             AND h.loan_identifier_number IS NOT NULL -- Matcht met de >90 lijst
        THEN loans.balance
        ELSE 0
    END) AS nhg_greater_90_cltv_balance,

    -- SPLIT B: Non-NHG (ND5) met > 90% LTV (Het echte Risico segment)
    SUM(CASE
        WHEN loans.subsidy_code = 'ND5'
             AND h.loan_identifier_number IS NOT NULL -- Matcht met de >90 lijst
        THEN loans.balance
        ELSE 0
    END) AS non_nhg_greater_90_cltv_balance,

    -- RATIO: Het aandeel van de risicogroep (Split B) t.o.v. de totale portefeuille
    (
        SUM(CASE
            WHEN loans.subsidy_code = 'ND5' AND h.loan_identifier_number IS NOT NULL
            THEN loans.balance ELSE 0
        END)
        /
        NULLIF(SUM(loans.balance), 0)
    ) * 100 AS "Non-NHG (ND5) >90% Risk Ratio (%)",
    (SELECT MAX(etl_updated_residential_real_estate_customer_nl) FROM HighLTV_IDs) etl_updated_residential_real_estate_customer_nl,
    (SELECT MAX(etl_updated_residential_real_estate_loan_nl) FROM ActiveLoans) etl_updated_residential_real_estate_loan_nl
FROM
    ActiveLoans loans

-- We joinen de High LTV lijst erbij.
-- Is er een match? Dan is h.loan_identifier_number NIET NULL (dus >90% LTV).
LEFT join HighLTV_IDs h ON loans.loan_identifier_number = h.loan_identifier_number
group by 6,7;



SELECT * FROM credit_risk_playground.stg_mrt_neo_esme_raw
WHERE pool_cut_off_date = '2026-10-31'
LIMIT 100;

SELECT max(etl_updated) FROM early_warning_arrear 
LIMIT 100;


SELECT * FROM reference_crm_address_consumers
LIMIT 100;

select * from credit_risk_playground.stg_mrt_neo_esme_raw
WHERE 1=1
--and pool_cut_off_date = '2026-10-31'
and borrower_identifier = '5470102'
order by 1

select * from credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3_Nov26
WHERE calc_date = '2026-08-31'
and itemno = '5454608'

SELECT 
pool_cut_off_date, 
borrower_identifier, 
loan_identifier,
current_balance,
account_status, 
arrears_balance, 
arrears_balance_ratio, 
consecutive_months_in_arrears, 
pd_pit_mastered
FROM credit_risk_playground.stg_mrt_neo_credit_risk_calculations_with_scenarios_Nov26
WHERE 1=1
--pool_cut_off_date = '2026-08-31'
AND borrower_identifier IN (
'5470102'
)
order by 2,1,3





select borrower_identifier, LEFT(loan_identifier, 7) as loan_number
from credit_risk_playground.stg_mrt_neo_esme_raw
WHERE pool_cut_off_date = '2026-10-31'
and borrower_identifier in (
'5446136',
'5470102',
'5476850',
'5480026',
'5485708',
'5597770',
'5622437',
'5638173',
'5665490',
'5700774'
)
group by 1,2
order by 1

select * from early_warning_arrear 
where reporting_date = '2026-10-01'
limit 100;



WITH payment_arrangements AS (
    -- Stap 1: Filter alleen geldige records met een bekende startdatum
    SELECT 
        contract_number,
        payment_arrangement_status,
        payment_arrangement_start_date,
        payment_arrangement_end_date,
        reporting_date,
        
        -- Rangschik op meest recente reporting_date om de LAATSTE bekende status en data op te halen
        ROW_NUMBER() OVER (
            PARTITION BY contract_number 
            ORDER BY reporting_date DESC
        ) AS rn
    FROM public.early_warning_arrear
    WHERE payment_arrangement_start_date IS NOT NULL 
      AND TRIM(payment_arrangement_start_date::varchar) <> ''
),

aggregated_unique_arrangements AS (
    -- Stap 2: Tel het aantal UNIEKE startdata per contract_number
    SELECT 
        contract_number,
        COUNT(DISTINCT payment_arrangement_start_date) AS total_unique_payment_arrangements_count
    FROM payment_arrangements
    GROUP BY contract_number
    -- Filter out 1 or 2 payment arrangements (keep only 3 or more)
    HAVING COUNT(DISTINCT payment_arrangement_start_date) >= 2
)

-- STAP 3: FINALE OUTPUT
SELECT 
    au.contract_number,
    au.total_unique_payment_arrangements_count,
    pa.payment_arrangement_status AS latest_payment_arrangement_status,
    pa.payment_arrangement_start_date AS latest_payment_arrangement_start_date,
    pa.payment_arrangement_end_date AS latest_payment_arrangement_end_date,
    pa.reporting_date AS latest_reporting_date

FROM aggregated_unique_arrangements au
INNER JOIN payment_arrangements pa 
    ON au.contract_number = pa.contract_number
    AND pa.rn = 1  -- Pak de meest recente maandsnapshot voor de actuele status

ORDER BY au.total_unique_payment_arrangements_count DESC, au.contract_number ASC;



select LEFT(instrument_id , 7), stage, ifrs_stage_reason
FROM credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3_Nov26
WHERE calc_date = '2026-09-30'
and LEFT(instrument_id , 7) IN (
    '2185742',
    '2195354',
    '2202345',
    '2208061',
    '2209368',
    '2209541',
    '2211716',
    '2229879',
    '2234397',
    '2244565',
    '2248139',
    '2254394',
    '2261592',
    '2267629',
    '2267969',
    '2273078',
    '2274839',
    '2288496',
    '2299157',
    '2303905'
)
group by 1,2,3


select * from credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw
 WHERE pool_cut_off_date = '2026-09-30'
 and borrower_identifier IN (
    '5423411',
    '5446137',
    '5463100',
    '5476852',
    '5480027',
    '5480446',
    '5485709',
    '5529268',
    '5540103',
    '5564926',
    '5573715',
    '5588983',
    '5606660',
    '5621555',
    '5622438',
    '5635292',
    '5639585',
    '5672723',
    '5704254',
    '5712908'
)





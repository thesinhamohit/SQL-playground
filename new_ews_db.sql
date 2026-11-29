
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
AND loan.etl_updated = (
    SELECT MAX(etl_updated) 
    FROM public.residential_real_estate_loan_nl
    WHERE DATE_TRUNC('month', etl_updated::DATE) = DATE_TRUNC('month', {{etl_updated}}::DATE)
)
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
    AND ewa.etl_updated = (
    SELECT MAX(etl_updated) 
    FROM public.early_warning_arrear
    WHERE DATE_TRUNC('month', etl_updated::DATE) = DATE_TRUNC('month', {{etl_updated}}::DATE)
)
    ) group by 1,2,3,4,5,6,7,8,9
    
    
    select distinct(etl_updated) from public.residential_real_estate_loan_nl order by 1 desc;
    select distinct(etl_updated) from public.early_warning_arrear order by 1 desc;
    
    
    
SELECT * FROM residential_real_estate_loan_nl where etl_updated = (select max(etl_updated) from residential_real_estate_loan_nl)
limit 100;

select * from reference_crm_address_consumers limit 100;

select * from credit_risk_playground.stg_mrt_fitch_ff_io_adjustment
    
    
    
    
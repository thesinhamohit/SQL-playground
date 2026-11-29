-- Consecutive months in arrear changes - updated_dpd_counter.sql
-- Insurance related changes
-- Bridging loan related changes
-- removing manual 100 pd for specific loans


-- This script is used to calculate  ifrs 9 ecl for the rneo mortgage portfolio
-- to run the file
-- 1. Ensure the table credit_risk_playground.stg_mrt_neo_credit_risk_calculations_with_scenarios is updated
-- 2. Set the reporting date to the desired value
-- 3. Uncomment the insert statement and run the script

insert into credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios_Nov26

--0 prelim: Set horizon for cashflow projection and reporting date

with RECURSIVE horizon(next_period) AS (

    select 0
  	UNION ALL
    SELECT next_period + 1 FROM horizon WHERE next_period < 36
),

report_date as (

	select  '2026-10-31'::date as reporting_date
	
),

-- 1. Baseline risk parameters
base_calculations as (
	select 
		risk_cal.pool_cut_off_date as reporting_date,	
		risk_cal.borrower_identifier,
		risk_cal.loan_identifier,
		risk_cal.segment,
		risk_cal.purpose,
		risk_cal.current_balance,	
		risk_cal.customer_level_current_balance, 
		risk_cal.undrawn_loanpart,
		risk_cal.loan_origination_date,
		risk_cal.date_of_loan_maturity,	
		risk_cal.loan_term,
		risk_cal.remaining_term,
		coalesce(risk_cal.current_interest_rate,non_null_rate) as current_interest_rate,
		risk_cal.payment_type, 
		risk_cal.payment_due,
		risk_cal.arrears_balance,	
		risk_cal.number_months_in_arrears,
		risk_cal.account_status,
		risk_cal.consecutive_months_in_arrears as mpd,
		risk_cal.pd_pit_mastered as one_year_pd,	
		risk_cal.pd_pit_class as rating_class,
		risk_cal.pd_pit_mastered_down_scen,
		risk_cal.pd_pit_mastered_neu_scen,
		risk_cal.pd_pit_mastered_up_scen,
		risk_cal.lgd_down_scen,
		risk_cal.lgd_neu_scen,
		risk_cal.lgd_up_scen,
		risk_cal.lgd_weighted,
		risk_cal.expected_loss_1year
	
	from credit_risk_playground.stg_mrt_neo_credit_risk_calculations_with_scenarios_Nov26 as risk_cal
	
	left join (
		select
		 	borrower_identifier, 
			loan_identifier,
			current_interest_rate as non_null_rate,
			row_number() over(partition by borrower_identifier, loan_identifier order by pool_cut_off_date) as rankings
		from credit_risk_playground.stg_mrt_neo_credit_risk_calculations_with_scenarios_Nov26
		where current_interest_rate is not null
		order by borrower_identifier, loan_identifier
	)as init_rates
	
	on risk_cal.borrower_identifier = init_rates.borrower_identifier
	and risk_cal.loan_identifier = init_rates.loan_identifier
	where rankings = 1
	--where current_balance > 0 and rankings = 1
),

--2. Extract PDs at initial recognisation (first time in porfolio)
initial_recognition_values as (
select 
	a.*, 
	b.initial_pd
from (
	select
 	min(pool_cut_off_date) as first_date_in_portfolio,
 	---borrower_identifier, 
	loan_identifier
from credit_risk_playground.stg_mrt_neo_credit_risk_calculations
--group by borrower_identifier, loan_identifier
--order by borrower_identifier, loan_identifier
group by loan_identifier
order by loan_identifier
) a
inner join (
		select 
			pool_cut_off_date as reporting_date,
			borrower_identifier, 
			loan_identifier,
			pd_pit_mastered as initial_pd
		from credit_risk_playground.stg_mrt_neo_credit_risk_calculations
)b 
on a.first_date_in_portfolio = b.reporting_date
--- and a.borrower_identifier = b.borrower_identifier
and a.loan_identifier = b.loan_identifier
order by loan_identifier
---order by borrower_identifier, loan_identifier
),
--- merge base_calculations with initial_recognition_values1 and set appropraite initial pd
merged_data as (
	select 
	    init_values.first_date_in_portfolio,
		base.*,
		case 
			 when base.reporting_date::date > init_values.first_date_in_portfolio::date then init_values.initial_pd
			 else one_year_pd
		end initial_pd,
		row_number() over(partition by base.borrower_identifier, base.loan_identifier, base.reporting_date order by base.borrower_identifier, base.loan_identifier, base.reporting_date) as duplicates
		
	from base_calculations as base
	left join initial_recognition_values as init_values
	using(loan_identifier)
	-- using(borrower_identifier, loan_identifier)
),

-- 3 remove possible duplicates and restrict data to indicated reporting date
-- calculate also the ltpds at the reporting date and at initial recognisation (scaled to remaining lifetime) 
main_data as (
select 
	    md.reporting_date,	
		borrower_identifier,
		loan_identifier,
		segment,
		purpose,
		current_balance,
		undrawn_loanpart,
		customer_level_current_balance,
		loan_origination_date,
		first_date_in_portfolio,
		date_of_loan_maturity,	
		loan_term,
		payment_type,
		payment_due,
		remaining_term,
		current_interest_rate,
		arrears_balance,	
		number_months_in_arrears,
		account_status,
		mpd,
		initial_pd,
		one_year_pd,	
		rating_class,
		pd_pit_mastered_down_scen,
		pd_pit_mastered_neu_scen,
		pd_pit_mastered_up_scen,
		lgd_down_scen,
		lgd_neu_scen,
		lgd_up_scen,
		lgd_weighted,
		expected_loss_1year,
		case 
			when initial_pd = 0 then 0
			else 100 * (1 - power(1-initial_pd /100, remaining_term))  
		end as initial_ltpd,
		
		case 
			when one_year_pd = 0 then 0
			else 100 * (1 - power(1-one_year_pd/100, remaining_term)) 
		end as current_ltpd
		
from merged_data as md
inner join report_date as r_date
using(reporting_date)
where duplicates = 1
),
-- Fetch the most recent insurance status <= 1 month prior to reporting_date
insurance_status AS (
    SELECT 
        nr_pers, 
        provided, 
        ROW_NUMBER() OVER(PARTITION BY nr_pers ORDER BY as_of_date DESC) AS rn
    FROM credit_risk_playground.mrt_insurance_flag
    WHERE ss_date::DATE = (
        SELECT LAST_DAY(DATE_ADD('month', -1, reporting_date::DATE))::DATE 
        FROM report_date
    )
),

-- Fetch forbearance status (one row per loan_identifier based on new logic)
forbearance_status AS (
    SELECT 
        loan_identifier,
        forbearance_flag,
        forborne_exposure
    FROM credit_risk_playground.mrt_forbearance_records
),

--4 staging
-- stage 3: case is more than 3 months in arrears
-- stage 2 cases include: more than 3 times increase in ltpd and more than 2 months in arrears
--- Since PDs does not incorporate future scenrios, ltpd has been calculated with one year pd (which is same as pre and post scenrio weighted version).

ifrs_staging1 AS ( 
    SELECT 
        md.*,		 
        CASE 
            WHEN (md.one_year_pd = 100 OR md.account_status = 3) THEN 3
            WHEN (fb.forbearance_flag = 'Default') THEN 3
            WHEN ins.provided IS NOT NULL AND ins.provided <> 'Yes' THEN 2
            WHEN md.mpd >= 2 AND md.one_year_pd < 100 AND md.arrears_balance > 0 THEN 2
            WHEN md.current_ltpd > 3 * md.initial_ltpd THEN 2
            WHEN (fb.forbearance_flag in ('Performing', 'Probation')) THEN 2
            WHEN md.rating_class IN ('15','16','17') THEN 2 
            ELSE 1
        END AS stage,
        CASE 
            WHEN (md.one_year_pd = 100 OR md.account_status = 3) THEN 'PD 1 or account arrear'
            WHEN (fb.forbearance_flag = 'Default') THEN 'Forbearance - Non-performing'
            WHEN (fb.forbearance_flag in ('Performing', 'Probation')) THEN 'Forbearance - Performing'
            WHEN ins.provided IS NOT NULL AND ins.provided <> 'Yes' THEN 'Insurance not provided'
            
            WHEN md.mpd >= 2 AND md.one_year_pd < 100 AND md.arrears_balance > 0 AND md.number_months_in_arrears >= 2 THEN 'PD change 200% (Arrears >= 2 months)'
            WHEN md.mpd >= 2 AND md.one_year_pd < 100 AND md.arrears_balance > 0 THEN 'PD change 200% (Methodological change)'
            
            WHEN md.current_ltpd > 3 * md.initial_ltpd THEN 'Lifetime PD 3 times initial'
            WHEN md.rating_class IN ('15','16','17') THEN 'High Rating class'
            ELSE 'Stage 1'
        END AS stage_reason,
        md.current_balance AS ead
    FROM main_data md
    LEFT JOIN insurance_status ins
        ON md.borrower_identifier = ins.nr_pers::VARCHAR
        AND ins.rn = 1
    LEFT JOIN forbearance_status fb
        ON md.loan_identifier = fb.loan_identifier::VARCHAR
),

/* if one loan is in stage 2 or stage 3 and another from same customer is in a lower stage, put all loans in the worse/higher stage */
ifrs_staging_temp as ( 
	select 
	   *,
	   max(stage) over(partition by reporting_date, borrower_identifier) as ifrs_stage,
	   FIRST_VALUE(stage_reason) OVER(PARTITION BY reporting_date, borrower_identifier ORDER BY stage DESC, stage_reason asc
	   ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING
	   ) AS ifrs_stage_reason,
	   one_year_pd as one_year_pd_tmp
	from ifrs_staging1
),

ifrs_staging as (
	select
	reporting_date,
    borrower_identifier,
    loan_identifier,
    segment,
    purpose,
    current_balance,
    undrawn_loanpart,
    customer_level_current_balance,
    loan_origination_date,
    first_date_in_portfolio,
    date_of_loan_maturity,
    loan_term,
    payment_type,
    payment_due,
    remaining_term,
    current_interest_rate,
    arrears_balance,
    number_months_in_arrears,
    account_status,
    mpd,
    initial_pd,
	CASE when ifrs_stage = 3 THEN 100 ELSE one_year_pd_tmp END AS one_year_pd,
	rating_class,
    pd_pit_mastered_down_scen,
    pd_pit_mastered_neu_scen,
    pd_pit_mastered_up_scen,
    lgd_down_scen,
    lgd_neu_scen,
    lgd_up_scen,
    lgd_weighted,
    expected_loss_1year,
    initial_ltpd,
    current_ltpd,
    stage,
    stage_reason,
    ead,
    ifrs_stage,
    ifrs_stage_reason
	from ifrs_staging_temp
),

--5 ecl for stage 1 and 3
ecl_calculation as (
	select 
	     *,
		
		case 
			when ifrs_stage = 1  then  (one_year_pd / 100)  * (lgd_down_scen/100)  * ead 
			when ifrs_stage = 3  then  (lgd_down_scen/100)  * ead 
			---when ifrs_stage = 3  and current_ltpd = 100 then  (lgd_down_scen/100)  * ead
		end as ecl_down_scen,
		
		case 
			when ifrs_stage = 1  then  (one_year_pd / 100)  * (lgd_neu_scen/100)  * ead 
			when ifrs_stage = 3  then  (lgd_neu_scen/100)  * ead 
			--- when ifrs_stage = 3  and current_ltpd = 100 then  (lgd_neu_scen/100)  * ead 
		end as ecl_neu_scen,
		
		case 
			when ifrs_stage = 1  then  (one_year_pd / 100)  * (lgd_up_scen/100)  * ead 
			when ifrs_stage = 3  then  (lgd_up_scen/100)  * ead 
			-- when ifrs_stage = 3  and current_ltpd = 100 then  (lgd_up_scen/100)  * ead 
		end as ecl_up_scen

from ifrs_staging 
)

--select * from ecl_calculation
---where borrower_identifier = '5622437' 
,

--6 make cashflow projection for stage 2 and non-defaulted stage 3 ecl calculation
-- use cross join and long table definition over remaining lifetime
cashflow_projection1 as (
	select 
		reporting_date,	
		borrower_identifier,
		loan_identifier,
		remaining_term,
		payment_type,
		payment_due,
		current_interest_rate,
		ifrs_stage,
		one_year_pd,	
		lgd_down_scen,
		lgd_neu_scen,
		lgd_up_scen,
		ead,
		next_period as future_period
	from ecl_calculation 
	cross join horizon
	where ifrs_stage = 2
),

-- actual calflow projection
-- Marginal future PDs is the difference between the cummulative survival at current date and current + 1 date
cashflow_projection2 as(
	select 
		*,
		100 * (power(1-one_year_pd/100, future_period) - power(1-one_year_pd/100, future_period+1)) as pd_future_period,
		case 
			--when payment_type = 1  then  (case when future_period=0 then ead else round(payment_due * (1 - power(1 + current_interest_rate/1200, -12*(greatest(remaining_term - future_period + 1, 0)))) / (current_interest_rate/1200) ,2) end)
			when payment_type = 1  then  (case when future_period=0 then ead 
						else round(ead * (power(1 + current_interest_rate/1200, remaining_term ) - power(1 + current_interest_rate/1200,least(future_period,remaining_term))) 
										/ (power(1 + current_interest_rate/1200, remaining_term ) - 1),2) end) -- annuity
			when payment_type = 2 then  round( greatest(ead - (future_period * ead / remaining_term),0), 2)   -- linear
			when payment_type = 6 then (case when future_period <= remaining_term then ead else 0 end)   -- interest-only
		end ead_future_period,
		power(1 + current_interest_rate/100, - future_period) as discount_factor
	from cashflow_projection1
	order by borrower_identifier, loan_identifier, future_period
),

-- 7 lifetme ecl calculations (only for stage 2 and non-defaulted stage 3 ecl calculation)

--7a ecl calculation at each future date
temp_lifetime_ecl as(
select 
	*,
	(pd_future_period / 100 ) * (lgd_neu_scen/100)	* ead_future_period as ecl_future_period_neu_scen,
	(pd_future_period / 100 ) * (lgd_down_scen/100)	* ead_future_period as ecl_future_period_down_scen,
	(pd_future_period / 100 ) * (lgd_up_scen/100)	* ead_future_period as ecl_future_period_up_scen,
	
	(pd_future_period / 100 ) * (lgd_neu_scen /100)	* ead_future_period * discount_factor as ecl_future_period_discounted_neu_scen,
	(pd_future_period / 100 ) * (lgd_down_scen /100)	* ead_future_period * discount_factor as ecl_future_period_discounted_down_scen,
	(pd_future_period / 100 ) * (lgd_up_scen/100) * ead_future_period * discount_factor as ecl_future_period_discounted_up_scen
	
from cashflow_projection2
),
--7b sum discouted ecl over each future date to obtain lifetime pd
lifetime_ecl as (
	select 
		reporting_date,
		borrower_identifier,
		loan_identifier,
		round(sum(ecl_future_period_discounted_neu_scen * 0.955  + ecl_future_period_discounted_down_scen * 0.0225 + ecl_future_period_discounted_up_scen * 0.0225), 2) as lifetime_ecl
	from temp_lifetime_ecl 
	group by reporting_date, borrower_identifier, loan_identifier, ifrs_stage
),

--8 combine ecl calculation for all stages
final_ecl_calculation as (

	select 
		 a.*,
		 round(coalesce(a.ecl_down_scen * 0.0225  +  a.ecl_neu_scen * 0.955   +  a.ecl_up_scen * 0.0225, b.lifetime_ecl),2) as expected_credit_loss
	from ecl_calculation a
	left join lifetime_ecl b
	using(reporting_date, borrower_identifier, loan_identifier)
)
select 
reporting_date,
    borrower_identifier,
    loan_identifier,
    segment,
    purpose,
    current_balance,
    undrawn_loanpart,
    customer_level_current_balance,
    loan_origination_date,
    first_date_in_portfolio,
    date_of_loan_maturity,
    loan_term,
    payment_type,
    payment_due,
    remaining_term,
    current_interest_rate,
    arrears_balance,
    number_months_in_arrears,
    account_status,
    mpd,
    initial_pd,
    one_year_pd,
    rating_class,
    pd_pit_mastered_down_scen,
    pd_pit_mastered_neu_scen,
    pd_pit_mastered_up_scen,
    lgd_down_scen,
    lgd_neu_scen,
    lgd_up_scen,
    lgd_weighted,
    expected_loss_1year,
    initial_ltpd,
    current_ltpd,
    stage,
    ead,
    ifrs_stage,
    ecl_down_scen,
    ecl_neu_scen,
    ecl_up_scen,
    expected_credit_loss,
    getdate() AS etl_updated,
    'alfred_teye'::text AS created_by,
--    stage_reason,
    ifrs_stage_reason
from final_ecl_calculation
order by borrower_identifier, loan_identifier, ifrs_stage;


/*
----------------------------------------------------

(select 
	reporting_date::date,
	ifrs_stage::text,
	count(distinct borrower_identifier) as customers,
	round(sum(current_balance)) as current_balance,
	round(sum(ead)) + sum(undrawn_loanpart) as ead,
	round(sum(expected_credit_loss)) as ecl
	
from credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios
group by reporting_date, ifrs_stage
order by reporting_date, ifrs_stage) union all (

select 
	reporting_date::date,
	'total'::text as ifrs_stage,
	count(distinct borrower_identifier) as customers,
	round(sum(current_balance)) as current_balance,
	round(sum(ead)) + sum(undrawn_loanpart) as ead,
	round(sum(expected_credit_loss)) as ecl
	
from credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios
group by reporting_date
) order by reporting_date, ifrs_stage;


----
---select * from credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios
---where expected_credit_loss is null and reporting_date = '2026-02-28';

--select max( reporting_date) from credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios


select 
 
	reporting_date,
	round(sum(current_balance)) as bal,
	count(distinct borrower_identifier) as users
from credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios 
where reporting_date = '2026-04-30'
group by 1
order by 1 desc


select *
from credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios 
where reporting_date = '2026-06-30'
and one_year_pd <> 100 and ifrs_stage = 3
limit 100;
*/


SELECT DISTINCT(itemno) FROM credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3_Nov26
WHERE calc_date = '2026-08-31'
AND stage = 3
order by 1


select itemno, pd, stage, ifrs_stage_reason FROM credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3_Nov26
WHERE calc_date = '2026-08-31'
AND stage = 3
group by 1,2,3,4


SELECT 
pool_cut_off_date, borrower_identifier, loan_identifier, account_status, arrears_balance, arrears_balance_ratio, consecutive_months_in_arrears, pd_pit_mastered
FROM credit_risk_playground.stg_mrt_neo_credit_risk_calculations_with_scenarios_Nov26
WHERE 1=1
--pool_cut_off_date = '2026-08-31'
AND borrower_identifier IN (
'5580361'
)
order by 2,1,3


select * from credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios_Nov26
where borrower_identifier = '5700774'
and reporting_date = '2026-07-31'

select pool_cut_off_date, borrower_identifier, account_status, arrears_balance, current_balance
from credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw
where 1=1
--and borrower_identifier = '5389717'
and LEFT(loan_identifier, 7) = '2261592'
order by 1,2


select count(loan_identifier) as num_loan, sum(current_balance) as sum_curr_bal
from credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw
where pool_cut_off_date = '2026-10-31'


select pool_cut_off_date, count(loan_identifier) as num_loan, sum(current_balance_adj) as sum_curr_bal
from credit_risk_playground.stg_mrt_rabobank_raw_temp
group by 1
order by 1 DESC


select * from public.early_warning_arrear limit 100;


select * from treasury_vista_rrec limit 100;

select * from credit_risk_playground.stg_mrt_neo_arrears_list
where pool_cut_off_date = '2025-12-31'
limit 100;

select itemno, pd, stage, ifrs_stage_reason FROM credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3_Nov26
WHERE calc_date = '2025-12-31'
AND stage = 3
group by 1,2,3,4




SELECT * FROM public.early_warning_arrear
WHERE 
    -- 1. Alleen de meest recente data snapshot
    reporting_date = (SELECT MAX(reporting_date) FROM public.early_warning_arrear)
    
    -- 2. Alleen rijen waar een fraude datum is ingevuld (niet NULL en niet leeg)
    AND date_request_budget_plan_income_and_expenses IS NOT NULL
    
SELECT * FROM credit_risk_playground.mrt_forbearance_records;







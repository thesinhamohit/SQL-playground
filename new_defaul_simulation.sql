
DROP TABLE IF EXISTS credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios_sim_Aug26;

CREATE TABLE credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios_sim_Aug26 AS
with RECURSIVE horizon(next_period) AS (

    select 0
  	UNION ALL
    SELECT next_period + 1 FROM horizon WHERE next_period < 36
),

report_date as (

	select  '2026-08-31'::date as reporting_date
	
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
	
	from credit_risk_playground.stg_mrt_neo_credit_risk_calculations_with_scenarios as risk_cal
	
	left join (
		select
		 	borrower_identifier, 
			loan_identifier,
			current_interest_rate as non_null_rate,
			row_number() over(partition by borrower_identifier, loan_identifier order by pool_cut_off_date) as rankings
		from credit_risk_playground.stg_mrt_neo_credit_risk_calculations_with_scenarios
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
        ROW_NUMBER() OVER(PARTITION BY nr_pers ORDER BY as_of_date DESC) as rn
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

-- Fetch default flags (one row per 7-digit loannumber; e.g. reporting_date 2026-10-31 maps to ss_date 2026-11-01)
default_status AS (
    SELECT
        TRIM(loannumber) AS loannumber,
        LISTAGG(DISTINCT default_reason, ' | ') WITHIN GROUP (ORDER BY default_reason) AS default_reason
    FROM credit_risk_playground.mrt_default_flags
    WHERE ss_date::DATE = (
        SELECT DATE_TRUNC('month', DATE_ADD('month', 1, reporting_date::DATE))::DATE
        FROM report_date
    )
      AND loannumber IS NOT NULL
    GROUP BY TRIM(loannumber)
),

-- Fetch EWI flags (one row per 7-digit loannumber; e.g. reporting_date 2026-10-31 maps to ss_date 2026-11-01)
ewi_status AS (
    SELECT
        TRIM(loannumber) AS loannumber,
        LISTAGG(DISTINCT ewi_reason, ' | ') WITHIN GROUP (ORDER BY ewi_reason) AS ewi_reason
    FROM credit_risk_playground.mrt_ewi_flags
    WHERE ss_date::DATE = (
        SELECT DATE_TRUNC('month', DATE_ADD('month', 1, reporting_date::DATE))::DATE
        FROM report_date
    )
      AND loannumber IS NOT NULL
    GROUP BY TRIM(loannumber)
),

--4 staging
-- stage 3: case is more than 3 months in arrears
-- stage 2 cases include: more than 3 times increase in ltpd and more than 2 months in arrears
--- Since PDs does not incorporate future scenrios, ltpd has been calculated with one year pd (which is same as pre and post scenrio weighted version).

ifrs_staging1 AS ( 
    SELECT 
        md.*,		 
        CASE 
            WHEN df.loannumber IS NOT NULL THEN 3
            WHEN (fb.forbearance_flag = 'Default') THEN 3
            WHEN ins.provided IS NOT NULL AND ins.provided <> 'Yes' THEN 2
            WHEN md.mpd >= 2 AND md.one_year_pd < 100 AND md.arrears_balance > 0 THEN 2
            WHEN md.current_ltpd > 3 * md.initial_ltpd THEN 2
            WHEN (fb.forbearance_flag in ('Performing', 'Probation')) THEN 2
            WHEN md.rating_class IN ('15','16','17') THEN 2 
            ELSE 1
        END AS stage,
        CASE 
            WHEN df.loannumber IS NOT NULL THEN df.default_reason
            WHEN (fb.forbearance_flag = 'Default') THEN 'Forbearance - Non-performing'
            WHEN (fb.forbearance_flag in ('Performing', 'Probation')) THEN 'Forbearance - Performing'
            WHEN ins.provided IS NOT NULL AND ins.provided <> 'Yes' THEN 'Insurance not provided'
            
            WHEN md.mpd >= 2 AND md.one_year_pd < 100 AND md.arrears_balance > 0 AND md.number_months_in_arrears >= 2 THEN 'PD change 200% (Arrears >= 2 months)'
            WHEN md.mpd >= 2 AND md.one_year_pd < 100 AND md.arrears_balance > 0 THEN 'PD change 200% (Methodological change)'
            
            WHEN md.current_ltpd > 3 * md.initial_ltpd THEN 'Lifetime PD 3 times initial'
            WHEN md.rating_class IN ('15','16','17') THEN 'High Rating class'
            WHEN ewi.loannumber IS NOT NULL THEN ewi.ewi_reason
            ELSE 'Stage 1'
        END AS stage_reason,
        md.current_balance AS ead
    FROM main_data md
    LEFT JOIN insurance_status ins
        ON md.borrower_identifier = ins.nr_pers::VARCHAR
        AND ins.rn = 1
    LEFT JOIN forbearance_status fb
        ON md.loan_identifier = fb.loan_identifier::VARCHAR
    LEFT JOIN default_status df
        ON LEFT(TRIM(md.loan_identifier::VARCHAR), 7) = df.loannumber
    LEFT JOIN ewi_status ewi
        ON LEFT(TRIM(md.loan_identifier::VARCHAR), 7) = ewi.loannumber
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
select borrower_identifier, stage, ifrs_stage_reason
from credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios_sim_Aug26
where stage = 3
--and ifrs_stage_reason = 'Insurance not provided'
group by 1,2,3
*/

/*
select pool_cut_off_date, LEFT(loan_identifier, 7) as ln, account_status, 
sum(arrears_balance) as arr_bal, sum(current_balance) as curr_bal, 100*sum(arrears_balance)/sum(current_balance) as arr_ratio
from credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw
where 1=1
--pool_cut_off_date = '2026-10-31'
and LEFT(loan_identifier, 7) = '2267969'
group by 1,2,3
order by 1
*/




/*
1. Forbearance table is updated
2. Insurance table is updated and clean sheet approved
3. Please do a fresh pull
4. Rabo 1, 1b, 2 are already run - skip for this month
5. Neo 1.1, 1.2, 2, 2b, 2c are already run - skip for this month
6. Document all steps in jira ticket after pushing changes - https://number26-jira.atlassian.net/browse/CRP-1061
7. Replace with your name where applicable for created_by cols

*/



select to_date(trim(replace(REPLACE(pool_cut_off_date,'.', '-'), '-', '/')), 'DD/MM/YYYY')::date as pool_cut_off_date, sum(current_balance) as sum_curr, count(loan_identifier) as cnt_loans
from etl_reporting.rabobank_mortgages
group by 1
order by 1


select * from credit_risk_playground.stg_mrt_rabobank_arrears_list

select scenario_date, etl_updated 
from dbt.macro_economic_scenarios
group by 1,2;



select 
    reportdate,
	calc_date,
	count(distinct itemno) as users,
	round(sum(ead*pd)/sum(ead),4) as pd,
	round(sum(ead*lgd)/sum(ead),4) as lgd,
	round(sum(ead)) as ead,
	round(sum(on_balance_ead)) as ead_on,
	round(sum(off_balance_eod)) as ead_off,
    round(sum(ecl)) as ecl,
    round(sum(ecl_off)) as ecl_off,
    round(sum(ecl_on)) as ecl_on
from credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3
where 1=1
and reportdate in ('2026-07-31', '2026-06-30', '2026-08-31', '2026-09-30', '2026-10-31', '2026-11-30', '2026-12-31') 
group by 1,2
order by 2;



select 
	calc_date,
	stage,
	count(distinct itemno) as users,
	round(sum(ead*pd)/sum(ead),4) as pd,
	round(sum(ead*lgd)/sum(ead),4) as lgd,
	round(sum(ead)) as ead,
	round(sum(on_balance_ead)) as ead_on,
	round(sum(off_balance_eod)) as ead_off,
    round(sum(ecl)) as ecl,
    round(sum(ecl_off)) as ecl_off,
    round(sum(ecl_on)) as ecl_on
from credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3
where 1=1
and reportdate in ('2026-07-31', '2026-06-30', '2026-08-31', '2026-09-30', '2026-10-31', '2026-11-30', '2026-12-31') 
group by 1,2
order by 1,2;


select
	calc_date,
	stage,
	count(distinct itemno) as users,
	round(sum(ead*pd)/sum(ead),4) as pd,
	round(sum(ead*lgd)/sum(ead),4) as lgd,
	round(sum(ead)) as ead,
    round(sum(ecl)) as ecl,
    round(sum(ecl_off)) as ecl_off,
    round(sum(ecl_on)) as ecl_on 
from dbt_pii.ecl_analytics 
where portfolio = 'mortgage'
group by 1,2
order by 1,2;

select distinct(portfolio) from dbt_pii.ecl_analytics;


select calc_date, stage, itemno, ifrs_stage_reason 
from credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3
where calc_date = '2026-09-30'
and stage = 3
group by 1,2,3,4;

select scenario_date, reference_date, etl_updated 
from dbt.macro_economic_scenarios
group by 1,2,3
order by 1,2,3;


select *
from dbt.macro_economic_scenarios
where tnc_country = 'NLD'
and scenario_date = '2026-11-30'
limit 100;


select *
from credit_risk_playground.macroeconomic_scenarios_v3
where tnc_country = 'NLD'
and scenario_date = '2026-11-30'
limit 100;




DROP TABLE IF EXISTS credit_risk_playground.mrt_default_flags_temp;

CREATE TABLE credit_risk_playground.mrt_default_flags_temp
DISTSTYLE KEY
DISTKEY (loannumber)
SORTKEY (ss_date, default_reason)
AS
WITH digits AS (
    SELECT 0 AS d UNION ALL SELECT 1 UNION ALL SELECT 2 UNION ALL SELECT 3 UNION ALL SELECT 4
    UNION ALL SELECT 5 UNION ALL SELECT 6 UNION ALL SELECT 7 UNION ALL SELECT 8 UNION ALL SELECT 9
),
seq AS (
    -- Generates 0..999 months (~83 years) on compute nodes without leader-only generate_series()
    SELECT (a.d + 10 * b.d + 100 * c.d) AS n
    FROM digits a
    CROSS JOIN digits b
    CROSS JOIN digits c
),
month_spine AS (
    -- ss_date = monthly {{etl_updated}} flag date from 2025-09-01 (common ground) through current month
    SELECT
        ADD_MONTHS('2025-09-01'::DATE, seq.n)::DATE AS ss_date,
        LAST_DAY(ADD_MONTHS('2025-09-01'::DATE, seq.n)::DATE) AS as_of_date,
        DATE_TRUNC('month', DATEADD('month', -1, ADD_MONTHS('2025-09-01'::DATE, seq.n)::DATE))::DATE AS lagged_month_start,
        DATE_TRUNC('month', DATEADD('month', -2, ADD_MONTHS('2025-09-01'::DATE, seq.n)::DATE))::DATE AS lagged_m_minus_1_start,
        DATE_TRUNC('month', DATEADD('month', -3, ADD_MONTHS('2025-09-01'::DATE, seq.n)::DATE))::DATE AS lagged_m_minus_2_start,
        TO_CHAR(DATEADD('month', -1, ADD_MONTHS('2025-09-01'::DATE, seq.n)::DATE), 'YYYY_MM') AS lagged_file_ym,
        TO_CHAR(DATEADD('month', -2, ADD_MONTHS('2025-09-01'::DATE, seq.n)::DATE), 'YYYY_MM') AS lagged_m_minus_1_ym,
        TO_CHAR(DATEADD('month', -3, ADD_MONTHS('2025-09-01'::DATE, seq.n)::DATE), 'YYYY_MM') AS lagged_m_minus_2_ym
    FROM seq
    WHERE ADD_MONTHS('2025-09-01'::DATE, seq.n)::DATE <= DATE_TRUNC('month', GETDATE())::DATE
),

-- ============================================================================
-- Point-in-Time (PiT) Snapshot Lookup Maps (eliminates correlated subqueries)
-- ============================================================================
ewa_dates AS (
    SELECT DISTINCT
        etl_updated,
        reporting_date
    FROM public.early_warning_arrear
    WHERE etl_updated IS NOT NULL
),
ewa_pit AS (
    SELECT
        m.ss_date,
        MAX(d.etl_updated) AS max_etl_ewa,
        MAX(
            CASE
                WHEN d.reporting_date IS NOT NULL
                 AND TRIM(CAST(d.reporting_date AS VARCHAR)) <> ''
                 AND d.reporting_date::DATE <= m.as_of_date
                THEN d.reporting_date
            END
        ) AS max_rep_ewa
    FROM month_spine m
    JOIN ewa_dates d
        ON d.etl_updated::DATE <= m.as_of_date
    GROUP BY m.ss_date
),
rrel_dates AS (
    SELECT DISTINCT etl_updated
    FROM public.residential_real_estate_loan_nl
    WHERE etl_updated IS NOT NULL
),
rrel_pit AS (
    SELECT
        m.ss_date,
        MAX(d.etl_updated) AS max_etl_rrel
    FROM month_spine m
    JOIN rrel_dates d
        ON d.etl_updated::DATE <= m.as_of_date
    GROUP BY m.ss_date
),
rrec_dates AS (
    SELECT DISTINCT etl_updated
    FROM residential_real_estate_customer_nl
    WHERE etl_updated IS NOT NULL
),
rrec_pit AS (
    SELECT
        m.ss_date,
        MAX(d.etl_updated) AS max_etl_rrec
    FROM month_spine m
    JOIN rrec_dates d
        ON d.etl_updated::DATE <= m.as_of_date
    GROUP BY m.ss_date
),
bo_dates AS (
    SELECT DISTINCT etl_updated
    FROM bo_loan_management_loan_part
    WHERE etl_updated IS NOT NULL
),
bo_pit AS (
    SELECT
        m.ss_date,
        MAX(d.etl_updated) AS max_etl_bo
    FROM month_spine m
    JOIN bo_dates d
        ON d.etl_updated::DATE <= m.as_of_date
    GROUP BY m.ss_date
),
pit_control AS (
    SELECT
        m.ss_date,
        m.as_of_date,
        ep.max_etl_ewa,
        ep.max_rep_ewa,
        lp.max_etl_rrel,
        cp.max_etl_rrec,
        bp.max_etl_bo
    FROM month_spine m
    LEFT JOIN ewa_pit ep  ON m.ss_date = ep.ss_date
    LEFT JOIN rrel_pit lp ON m.ss_date = lp.ss_date
    LEFT JOIN rrec_pit cp ON m.ss_date = cp.ss_date
    LEFT JOIN bo_pit bp   ON m.ss_date = bp.ss_date
),

-- ============================================================================
-- 1. UTP: Fraud
-- ============================================================================
rule_1_utp_fraud AS (
    SELECT
        p.ss_date,
        CAST(TRIM(CAST(ewa.contract_number AS VARCHAR)) AS VARCHAR(256)) AS loannumber,
        CAST('UTP: Fraud' AS VARCHAR(100)) AS default_reason
    FROM pit_control p
    JOIN public.early_warning_arrear ewa
        ON ewa.etl_updated = p.max_etl_ewa
       AND ewa.reporting_date = p.max_rep_ewa
    JOIN public.residential_real_estate_loan_nl loan
        ON ewa.contract_number = loan.loan_identifier_number
       AND loan.etl_updated = p.max_etl_rrel
    WHERE ewa.date_detection_fraud IS NOT NULL
      AND TRIM(CAST(ewa.date_detection_fraud AS VARCHAR)) <> ''
      AND ewa.contract_number IS NOT NULL
      AND TRIM(CAST(ewa.contract_number AS VARCHAR)) <> ''
),

-- ============================================================================
-- 2. UTP: Borrower Cannot Meet Obligations
-- ============================================================================
rule_2_utp_obligations AS (
    SELECT
        p.ss_date,
        CAST(TRIM(CAST(ewa.contract_number AS VARCHAR)) AS VARCHAR(256)) AS loannumber,
        CAST('UTP: Borrower Cannot Meet Obligations' AS VARCHAR(100)) AS default_reason
    FROM pit_control p
    JOIN public.early_warning_arrear ewa
        ON ewa.etl_updated = p.max_etl_ewa
       AND ewa.reporting_date = p.max_rep_ewa
    WHERE ewa.phase = 'Late'
      AND (
          (ewa.date_detection_wsnp IS NOT NULL AND TRIM(CAST(ewa.date_detection_wsnp AS VARCHAR)) <> '')
          OR (ewa.date_detection_bankruptcy IS NOT NULL AND TRIM(CAST(ewa.date_detection_bankruptcy AS VARCHAR)) <> '')
          OR (
              UPPER(ewa.reason_for_arrears) LIKE '%PRIVEOMSTANDIGHEDEN%'
              OR UPPER(ewa.reason_for_arrears) LIKE '%ARBEIDSONGESCHIKTHEID%'
              OR UPPER(ewa.reason_for_arrears) LIKE '%ZZP%'
              OR UPPER(ewa.reason_for_arrears) LIKE '%OVERLIJDEN%'
              OR UPPER(ewa.reason_for_arrears) LIKE '%ADMINISTRATIEVE OVERMACHT%'
              OR UPPER(ewa.reason_for_arrears) LIKE '%WERKLOOSHEID (VASTE DIENST)%'
              OR UPPER(ewa.reason_for_arrears) LIKE '%RELATIEBEËINDIGING%'
          )
      )
      AND ewa.contract_number IS NOT NULL
      AND TRIM(CAST(ewa.contract_number AS VARCHAR)) <> ''
),

-- ============================================================================
-- 3. UTP: Loan Termination / Collection of Debt
-- ============================================================================
rule_3_utp_loan_termination AS (
    SELECT
        p.ss_date,
        CAST(TRIM(CAST(loan.loan_identifier_number AS VARCHAR)) AS VARCHAR(256)) AS loannumber,
        CAST('UTP: Loan Termination / Collection of Debt' AS VARCHAR(100)) AS default_reason
    FROM pit_control p
    JOIN public.early_warning_arrear ewa
        ON ewa.etl_updated = p.max_etl_ewa
    JOIN public.residential_real_estate_loan_nl loan
        ON ewa.contract_number = loan.loan_identifier_number
       AND loan.etl_updated = p.max_etl_rrel
    WHERE (
          (ewa.date_detection_wsnp IS NOT NULL AND TRIM(CAST(ewa.date_detection_wsnp AS VARCHAR)) <> '')
          OR UPPER(TRIM(loan.account_status)) = 'DTCR'
      )
      AND loan.loan_identifier_number IS NOT NULL
      AND TRIM(CAST(loan.loan_identifier_number AS VARCHAR)) <> ''
),

-- ============================================================================
-- 4. UTP: Collateral Enforcement
-- ============================================================================
rule_4_utp_collateral_enforcement AS (
    SELECT
        p.ss_date,
        CAST(TRIM(CAST(loan.loan_identifier_number AS VARCHAR)) AS VARCHAR(256)) AS loannumber,
        CAST('UTP: Collateral Enforcement' AS VARCHAR(100)) AS default_reason
    FROM pit_control p
    JOIN public.early_warning_arrear ewa
        ON ewa.etl_updated = p.max_etl_ewa
    JOIN public.residential_real_estate_loan_nl loan
        ON ewa.contract_number = loan.loan_identifier_number
       AND loan.etl_updated = p.max_etl_rrel
    WHERE (
          (ewa.date_detection_wsnp IS NOT NULL AND TRIM(CAST(ewa.date_detection_wsnp AS VARCHAR)) <> '')
          OR UPPER(TRIM(loan.account_status)) = 'DTCR'
      )
      AND loan.loan_identifier_number IS NOT NULL
      AND TRIM(CAST(loan.loan_identifier_number AS VARCHAR)) <> ''
),

-- ============================================================================
-- 5. UTP: Very High Risk Bullet Loan
-- ============================================================================
bullet_all_data AS (
    SELECT DISTINCT
        p.ss_date,
        rrec.loan_identifier_number,
        rrec.loan_identifier_part,
        rrel.payment_type,
        rrel.account_status,
        loan.dtm_rnteaftrk AS date_interest_rate_deductibility,
        TRY_CAST(NULLIF(TRIM(CAST(rrel.date_of_loan_maturity AS VARCHAR)), '') AS DATE) AS date_of_loan_maturity,
        rrel.balloon_amount,
        ROUND(rrec.current_loan_to_value, 2) AS current_loan_to_value,
        DATEDIFF(
            day,
            p.as_of_date,
            TRY_CAST(NULLIF(TRIM(CAST(rrel.date_of_loan_maturity AS VARCHAR)), '') AS DATE)
        ) / 365.0 AS years_until_loan_maturity,
        dmg.type AS retirement,
        DATEDIFF(
            day,
            p.as_of_date,
            TRY_CAST(NULLIF(TRIM(CAST(loan.dtm_rnteaftrk AS VARCHAR)), '') AS DATE)
        ) / 365.0 AS years_until_interest_rate_deductibility,
        rrec.etl_updated AS etl_updated_residential_real_estate_customer_nl,
        rrel.etl_updated AS etl_updated_residential_real_estate_loan_nl,
        loan.etl_updated AS etl_updated_bo_loan_management_loan_part
    FROM pit_control p
    JOIN residential_real_estate_customer_nl rrec
        ON rrec.etl_updated = p.max_etl_rrec
    LEFT JOIN public.residential_real_estate_loan_nl rrel
        ON CAST(rrec.loan_identifier_number AS VARCHAR) = CAST(rrel.loan_identifier_number AS VARCHAR)
       AND CAST(rrec.loan_identifier_part AS VARCHAR) = CAST(rrec.loan_identifier_part AS VARCHAR)
       AND rrel.etl_updated = p.max_etl_rrel
    LEFT JOIN dbt.dutch_mortgage_governance dmg
        ON CAST(rrec.loan_identifier_number AS VARCHAR) = CAST(dmg.loan_number AS VARCHAR)
       AND dmg.type LIKE 'Retirement%'
    LEFT JOIN bo_loan_management_loan_part loan
        ON CAST(rrec.loan_identifier_number AS VARCHAR) = CAST(loan.nr_lnng AS VARCHAR)
       AND CAST(rrec.loan_identifier_part AS VARCHAR) = CAST(loan.nr_lnngdl AS VARCHAR)
       AND loan.etl_updated = p.max_etl_bo
    WHERE TRY_CAST(rrec.current_loan_to_value AS DECIMAL(18, 5)) > 50
      AND UPPER(TRIM(rrel.payment_type)) = 'BLLT'
      AND UPPER(TRIM(rrel.account_status)) NOT IN ('REOT', 'RDMD')
      AND rrel.loan_term <> 30
      AND loan.kd_bel_box <> 3
),
bullet_extremes AS (
    SELECT
        ss_date,
        loan_identifier_number,
        payment_type,
        account_status,
        retirement,
        etl_updated_residential_real_estate_customer_nl,
        etl_updated_residential_real_estate_loan_nl,
        etl_updated_bo_loan_management_loan_part,
        MIN(date_interest_rate_deductibility) AS earliest_date_interest_rate_deductibility,
        MIN(date_of_loan_maturity) AS earliest_date_of_loan_maturity,
        MAX(current_loan_to_value) AS cltv,
        MIN(years_until_loan_maturity) AS min_years_until_loan_maturity,
        MIN(years_until_interest_rate_deductibility) AS min_years_until_interest_rate_deductibility
    FROM bullet_all_data
    GROUP BY 1, 2, 3, 4, 5, 6, 7, 8
),
bullet_risk_categorizations AS (
    SELECT
        ss_date,
        loan_identifier_number,
        account_status,
        CASE
            WHEN cltv > 100
                OR (
                    cltv > 80 AND (
                        min_years_until_loan_maturity <= 10
                        OR retirement IS NOT NULL
                        OR min_years_until_interest_rate_deductibility <= 10
                    )
                )
                OR (
                    cltv > 5 AND (
                        min_years_until_loan_maturity <= 5
                        OR retirement ILIKE '%5%'
                        OR min_years_until_interest_rate_deductibility <= 5
                    )
                ) THEN 'Very High'
            WHEN cltv > 80 THEN 'High'
            WHEN cltv > 50 AND (
                min_years_until_loan_maturity <= 10
                OR retirement IS NOT NULL
                OR min_years_until_interest_rate_deductibility <= 10
            ) THEN 'High'
            ELSE 'Medium'
        END AS bullet_loan_risk
    FROM bullet_extremes
    WHERE cltv > 50
),
rule_5_utp_bullet_loan AS (
    SELECT
        ss_date,
        CAST(TRIM(CAST(loan_identifier_number AS VARCHAR)) AS VARCHAR(256)) AS loannumber,
        CAST('UTP: Very High Risk Bullet Loan' AS VARCHAR(100)) AS default_reason
    FROM bullet_risk_categorizations
    WHERE bullet_loan_risk = 'Very High'
      AND UPPER(TRIM(account_status)) = 'ARRE'
      AND loan_identifier_number IS NOT NULL
      AND TRIM(CAST(loan_identifier_number AS VARCHAR)) <> ''
),

-- ============================================================================
-- 6 & 7. Lagged Monthly Balances & Ratios
-- ============================================================================
stater_required_months AS (
    SELECT lagged_file_ym AS file_ym, lagged_month_start AS file_month FROM month_spine
    UNION
    SELECT lagged_m_minus_1_ym AS file_ym, lagged_m_minus_1_start AS file_month FROM month_spine
    UNION
    SELECT lagged_m_minus_2_ym AS file_ym, lagged_m_minus_2_start AS file_month FROM month_spine
),
monthly_balances AS (
    SELECT
        srm.file_ym,
        srm.file_month,
        CAST(TRIM(CAST(loans.loan_identifier_number AS VARCHAR)) AS VARCHAR(256)) AS loannumber,
        MAX(loans.etl_updated) AS etl_updated_residential_real_estate_loan_nl,
        MAX(CASE WHEN UPPER(TRIM(loans.account_status)) = 'DFLT' THEN 1 ELSE 0 END) AS is_dflt,
        SUM(
            COALESCE(
                TRY_CAST(REPLACE(TRIM(CAST(loans.arrears_balance AS VARCHAR)), ',', '.') AS NUMERIC(18, 2)),
                0
            )
        ) AS total_arrears_balance,
        SUM(
            COALESCE(
                TRY_CAST(REPLACE(TRIM(CAST(loans.current_balance AS VARCHAR)), ',', '.') AS NUMERIC(18, 2)),
                0
            )
            - COALESCE(
                TRY_CAST(REPLACE(TRIM(CAST(loans.deposit_amount AS VARCHAR)), ',', '.') AS NUMERIC(18, 2)),
                0
            )
        ) AS total_current_balance
    FROM public.residential_real_estate_loan_nl loans
    INNER JOIN stater_required_months srm
        ON SUBSTRING(loans.etl_source_file, 42, 7)::TEXT = srm.file_ym
    WHERE loans.loan_identifier_number IS NOT NULL
      AND TRIM(CAST(loans.loan_identifier_number AS VARCHAR)) <> ''
    GROUP BY 1, 2, 3
),
monthly_with_ratio AS (
    SELECT
        file_ym,
        file_month,
        loannumber,
        etl_updated_residential_real_estate_loan_nl,
        is_dflt,
        total_arrears_balance,
        total_current_balance,
        ROUND(
            (total_arrears_balance / TRY_CAST(NULLIF(total_current_balance, 0) AS NUMERIC(18, 6))) * 100.0,
            1
        ) AS arrears_pct_of_balance
    FROM monthly_balances
),

-- ============================================================================
-- 6. Stater: Default Flagged (Lagged YYYY_MM, account_status = 'DFLT')
-- ============================================================================
rule_6_stater_default AS (
    SELECT
        tm.ss_date,
        m0.loannumber,
        CAST('Stater: Default Flagged' AS VARCHAR(100)) AS default_reason
    FROM month_spine tm
    INNER JOIN monthly_with_ratio m0
        ON m0.file_month = tm.lagged_month_start
    WHERE m0.is_dflt = 1
),

-- ============================================================================
-- 7. Credit Risk: 90 DPD (3 Months Arrears > 0 & Lagged-Month Ratio >= 1.0%)
-- ============================================================================
rule_7_credit_risk_90dpd AS (
    SELECT
        tm.ss_date,
        m0.loannumber,
        CAST('Credit Risk: 90 DPD' AS VARCHAR(100)) AS default_reason
    FROM month_spine tm
    INNER JOIN monthly_with_ratio m0
        ON m0.file_month = tm.lagged_month_start
    INNER JOIN monthly_with_ratio m1
        ON m1.loannumber = m0.loannumber
       AND m1.file_month = tm.lagged_m_minus_1_start
    INNER JOIN monthly_with_ratio m2
        ON m2.loannumber = m0.loannumber
       AND m2.file_month = tm.lagged_m_minus_2_start
    WHERE m0.total_arrears_balance > 0
      AND m1.total_arrears_balance > 0
      AND m2.total_arrears_balance > 0
      AND m0.arrears_pct_of_balance >= 1.0
)

SELECT ss_date, loannumber, default_reason FROM rule_1_utp_fraud
UNION
SELECT ss_date, loannumber, default_reason FROM rule_2_utp_obligations
UNION
SELECT ss_date, loannumber, default_reason FROM rule_3_utp_loan_termination
UNION
SELECT ss_date, loannumber, default_reason FROM rule_4_utp_collateral_enforcement
UNION
SELECT ss_date, loannumber, default_reason FROM rule_5_utp_bullet_loan
UNION
SELECT ss_date, loannumber, default_reason FROM rule_6_stater_default
UNION
SELECT ss_date, loannumber, default_reason FROM rule_7_credit_risk_90dpd;




select ss_date, count(*) as vol from credit_risk_playground.mrt_default_flags_temp
group by 1
order by 1;


select * from credit_risk_playground.mrt_default_flags_temp
where ss_date = '2025-09-01'

select pool_cut_off_date, count(distinct borrower_identifier) as vol 
from credit_risk_playground.stg_mrt_rabobank_arrears_list -- Vista
where months_in_arrears = 'default'
group by 1
order by 1
limit 100;


select * from credit_risk_playground.stg_mrt_rabobank_arrears_list 
limit 100;


SELECT
    pool_cut_off_date,
    LEFT(loan_identifier, 7) AS ln,
    loan_origination_date,
    SUM(valuation_amount) AS val_amt,
    SUM(current_valuation_amount) AS curr_val_amt,
    SUM(original_balance) as orig_bal,
    SUM(current_balance) as curr_bal
FROM credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw
WHERE 1=1
--and pool_cut_off_date = '2026-10-31'
  AND LEFT(loan_identifier, 7) IN (
--      '2194931',
--      '2207244',
--      '2231333',
      '2249468'
--      '2261016',
--     '2263593',
--      '2224841'
  )
GROUP BY 1, 2, 3
ORDER BY 1,2, 3;




select 
    pool_cut_off_date,
    loan_identifier,
    loan_origination_date,
    valuation_amount,
    current_valuation_amount,
    original_balance,
    current_balance,
    guarantee_provider 
FROM credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw
where LEFT(loan_identifier, 7) IN ('2249468')
--GROUP BY 1, 2, 3
ORDER BY 1,2;

select ss_date, count(*) as vol from credit_risk_playground.mrt_default_flags_temp
group by 1
order by 1;

select * from credit_risk_playground.mrt_default_flags_temp
where ss_date = '2026-11-01'
limit 100;

select borrower_identifier, LEFT(loan_identifier, 7) as loannumber from credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios
where reporting_date = '2026-08-31'
and ifrs_stage = 3
group by 1,2

WITH target_borrowers AS (
    SELECT DISTINCT
        CAST(borrower_identifier AS VARCHAR) AS borrower_identifier
    FROM credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios_sim_Aug26
    WHERE reporting_date = '2026-08-31'
      AND ifrs_stage = 3
      AND borrower_identifier IS NOT NULL
),
base_rows AS (
    SELECT
        a.pool_cut_off_date,
        a.borrower_identifier,
        LEFT(a.loan_identifier, 7) AS loannumber,
        a.loan_identifier,
        a.arrears_balance,
        a.current_balance,
        b.mpd,
        b.one_year_pd AS pd,
        b.ifrs_stage,
        b.ifrs_stage_reason
    FROM credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw a
    INNER JOIN target_borrowers tb
        ON CAST(a.borrower_identifier AS VARCHAR) = tb.borrower_identifier
    LEFT JOIN credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios_sim_Aug26 b
        ON a.loan_identifier = b.loan_identifier
       AND a.pool_cut_off_date = b.reporting_date
    WHERE 1 = 1
      AND a.pool_cut_off_date <= '2026-08-31'
)
SELECT
    pool_cut_off_date,
    borrower_identifier,
    loannumber,
    loan_identifier,
    arrears_balance,
    current_balance,
    mpd,
    pd,
    ifrs_stage,
    ROUND(
        (
            SUM(COALESCE(arrears_balance, 0)) OVER (PARTITION BY pool_cut_off_date, borrower_identifier)
            / NULLIF(SUM(COALESCE(current_balance, 0)) OVER (PARTITION BY pool_cut_off_date, borrower_identifier), 0)::NUMERIC(18, 6)
        ) * 100.0,
        2
    ) AS arrears_balance_ratio,
    ifrs_stage_reason
FROM base_rows
ORDER BY
    pool_cut_off_date,
    borrower_identifier,
    loan_identifier;


    SELECT
        CAST(borrower_identifier AS VARCHAR) AS borrower_identifier,
        LEFT(loan_identifier, 7) as loannumber,
        ifrs_stage_reason 
    FROM credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios
    WHERE reporting_date = '2026-10-31'
      AND ifrs_stage = 3
      AND borrower_identifier IS NOT null
    group by 1,2,3
    order by 1,2,3

WITH target_borrowers AS (
    SELECT DISTINCT
        CAST(borrower_identifier AS VARCHAR) AS borrower_identifier
    FROM credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios_sim_Aug26
    WHERE reporting_date = '2026-08-31'
      AND ifrs_stage = 3
      AND borrower_identifier IS NOT NULL
),
joined_data AS (
    SELECT
        a.pool_cut_off_date,
        a.borrower_identifier,
        LEFT(a.loan_identifier, 7) AS loannumber,
        a.loan_identifier,
        a.arrears_balance,
        a.current_balance,
        b_orig.mpd AS mpd_orig,
        b_orig.one_year_pd AS pd_orig,
        b_orig.ifrs_stage AS ifrs_stage_orig,
        c_orig.arrears_balance_ratio AS arrears_balance_ratio_orig,
        b_orig.ifrs_stage_reason AS ifrs_stage_reason_orig,
        b_sim.mpd AS mpd_sim,
        b_sim.one_year_pd AS pd_sim,
        b_sim.ifrs_stage AS ifrs_stage_sim,
        b_sim.ifrs_stage_reason AS ifrs_stage_reason_sim,
        ROUND(
            (
                SUM(COALESCE(a.arrears_balance, 0)) OVER (PARTITION BY a.pool_cut_off_date, a.borrower_identifier)
                / NULLIF(SUM(COALESCE(a.current_balance, 0)) OVER (PARTITION BY a.pool_cut_off_date, a.borrower_identifier), 0)::NUMERIC(18, 6)
            ),
            2
        ) AS arrears_balance_ratio_sim
    FROM credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw a
    INNER JOIN target_borrowers tb
        ON CAST(a.borrower_identifier AS VARCHAR) = tb.borrower_identifier
    LEFT JOIN credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios b_orig
        ON a.loan_identifier = b_orig.loan_identifier
       AND a.pool_cut_off_date = b_orig.reporting_date
    LEFT JOIN credit_risk_playground.stg_mrt_neo_credit_risk_calculations_with_scenarios c_orig
        ON a.loan_identifier = c_orig.loan_identifier
       AND a.pool_cut_off_date = c_orig.pool_cut_off_date
    LEFT JOIN credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios_sim_Aug26 b_sim
        ON a.loan_identifier = b_sim.loan_identifier
       AND a.pool_cut_off_date = b_sim.reporting_date
    WHERE 1 = 1
      AND a.pool_cut_off_date <= '2026-08-31'
)
SELECT
    pool_cut_off_date,
    borrower_identifier,
    loannumber,
    loan_identifier,
    arrears_balance,
    current_balance,
    CASE WHEN pool_cut_off_date < '2026-08-31' THEN mpd_orig ELSE mpd_sim END AS mpd,
    CASE WHEN pool_cut_off_date < '2026-08-31' THEN pd_orig ELSE pd_sim END AS pd,
    CASE WHEN pool_cut_off_date < '2026-08-31' THEN ifrs_stage_orig ELSE ifrs_stage_sim END AS ifrs_stage,
    CASE WHEN pool_cut_off_date < '2026-08-31' THEN arrears_balance_ratio_orig ELSE arrears_balance_ratio_sim END AS arrears_balance_ratio,
    CASE WHEN pool_cut_off_date < '2026-08-31' THEN ifrs_stage_reason_orig ELSE ifrs_stage_reason_sim END AS ifrs_stage_reason
FROM joined_data
ORDER BY
    pool_cut_off_date,
    borrower_identifier,
    loan_identifier;



WITH stage_2_history AS (
    SELECT DISTINCT
        CAST(borrower_identifier AS VARCHAR) AS borrower_identifier,
        CAST(reporting_date AS DATE) AS reporting_date
    FROM credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios
    WHERE ifrs_stage = 2
      AND borrower_identifier IS NOT NULL
      AND reporting_date IS NOT NULL
      AND CAST(reporting_date AS DATE) <= '2026-10-31'

    UNION

    SELECT DISTINCT
        CAST(borrower_identifier AS VARCHAR) AS borrower_identifier,
        CAST(reporting_date AS DATE) AS reporting_date
    FROM credit_risk_playground.stg_mrt_rabobank_ifrs9_ecl_reporting_with_scenarios
    WHERE ifrs_stage = 2
      AND borrower_identifier IS NOT NULL
      AND reporting_date IS NOT NULL
      AND CAST(reporting_date AS DATE) <= '2026-10-31'
)
SELECT
    borrower_identifier,
    MIN(reporting_date) AS first_stage_2_date
FROM stage_2_history
GROUP BY
    borrower_identifier
HAVING
    MIN(reporting_date) = '2026-10-31'
    AND MAX(CASE WHEN reporting_date = '2026-10-31' THEN 1 ELSE 0 END) = 1
ORDER BY
    borrower_identifier;
    
    
    
    WITH loan_to_borrower AS (
    SELECT DISTINCT
        LEFT(TRIM(CAST(loan_identifier AS VARCHAR)), 7) AS loannumber,
        CAST(reporting_date AS DATE) AS reporting_date,
        CAST(borrower_identifier AS VARCHAR) AS borrower_identifier
    FROM credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios
    WHERE loan_identifier IS NOT NULL
      AND borrower_identifier IS NOT NULL
      AND reporting_date IS NOT NULL

    UNION

    SELECT DISTINCT
        LEFT(TRIM(CAST(loan_identifier AS VARCHAR)), 7) AS loannumber,
        CAST(reporting_date AS DATE) AS reporting_date,
        CAST(borrower_identifier AS VARCHAR) AS borrower_identifier
    FROM credit_risk_playground.stg_mrt_rabobank_ifrs9_ecl_reporting_with_scenarios
    WHERE loan_identifier IS NOT NULL
      AND borrower_identifier IS NOT NULL
      AND reporting_date IS NOT NULL
),
default_flags_mapped AS (
    SELECT DISTINCT
        ltb.borrower_identifier,
        LAST_DAY(ADD_MONTHS(CAST(df.ss_date AS DATE), -1)) AS reporting_date
    FROM credit_risk_playground.mrt_default_flags_temp df
    INNER JOIN loan_to_borrower ltb
        ON TRIM(CAST(df.loannumber AS VARCHAR)) = ltb.loannumber
       AND ltb.reporting_date = LAST_DAY(ADD_MONTHS(CAST(df.ss_date AS DATE), -1))
    WHERE df.ss_date IS NOT NULL
      AND ltb.borrower_identifier IS NOT NULL
      AND LAST_DAY(ADD_MONTHS(CAST(df.ss_date AS DATE), -1)) <= '2026-09-30'
),
stage_3_history AS (
    -- 3. Default flags mapped via loannumber (7 chars) and ss_date -> prior month-end
    SELECT
        borrower_identifier,
        reporting_date
    FROM default_flags_mapped

    UNION

    -- 4. Rabobank arrears list in default
    SELECT DISTINCT
        CAST(borrower_identifier AS VARCHAR) AS borrower_identifier,
        CAST(pool_cut_off_date AS DATE) AS reporting_date
    FROM credit_risk_playground.stg_mrt_rabobank_arrears_list
    WHERE LOWER(TRIM(CAST(months_in_arrears AS VARCHAR))) = 'default'
      AND borrower_identifier IS NOT NULL
      AND pool_cut_off_date IS NOT NULL
      AND CAST(pool_cut_off_date AS DATE) <= '2026-09-30'
)
SELECT
    borrower_identifier,
    MIN(reporting_date) AS first_stage_3_date
FROM stage_3_history
GROUP BY
    borrower_identifier
HAVING
    MIN(reporting_date) = '2026-09-30'
    AND MAX(CASE WHEN reporting_date = '2026-09-30' THEN 1 ELSE 0 END) = 1
ORDER BY
    borrower_identifier;
    
    
    WITH stage_2_history AS (
    SELECT DISTINCT
        CAST(borrower_identifier AS VARCHAR) AS borrower_identifier,
        CAST(reporting_date AS DATE) AS reporting_date
    FROM credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios
    WHERE ifrs_stage = 2
      AND borrower_identifier IS NOT NULL
      AND reporting_date IS NOT NULL
      AND CAST(reporting_date AS DATE) <= '2026-09-30'

    UNION

    SELECT DISTINCT
        CAST(borrower_identifier AS VARCHAR) AS borrower_identifier,
        CAST(reporting_date AS DATE) AS reporting_date
    FROM credit_risk_playground.stg_mrt_rabobank_ifrs9_ecl_reporting_with_scenarios
    WHERE ifrs_stage = 2
      AND borrower_identifier IS NOT NULL
      AND reporting_date IS NOT NULL
      AND CAST(reporting_date AS DATE) <= '2026-09-30'
),
first_time_stage_2 AS (
    SELECT
        borrower_identifier,
        MIN(reporting_date) AS first_stage_2_date
    FROM stage_2_history
    GROUP BY
        borrower_identifier
    HAVING
        MIN(reporting_date) = '2026-09-30'
        AND MAX(CASE WHEN reporting_date = '2026-09-30' THEN 1 ELSE 0 END) = 1
),
stage_2_reasons_oct AS (
    SELECT DISTINCT
        CAST(borrower_identifier AS VARCHAR) AS borrower_identifier,
        CAST(reporting_date AS DATE) AS reporting_date,
        CAST(ifrs_stage_reason AS VARCHAR) AS ifrs_stage_reason
    FROM credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios
    WHERE ifrs_stage = 2
      AND CAST(reporting_date AS DATE) = '2026-09-30'
      AND borrower_identifier IS NOT NULL

    UNION

    SELECT DISTINCT
        CAST(borrower_identifier AS VARCHAR) AS borrower_identifier,
        CAST(reporting_date AS DATE) AS reporting_date,
        CAST(ifrs_stage_reason AS VARCHAR) AS ifrs_stage_reason
    FROM credit_risk_playground.stg_mrt_rabobank_ifrs9_ecl_reporting_with_scenarios
    WHERE ifrs_stage = 2
      AND CAST(reporting_date AS DATE) = '2026-09-30'
      AND borrower_identifier IS NOT NULL
)
SELECT
    f.borrower_identifier,
    f.first_stage_2_date,
    r.ifrs_stage_reason
FROM first_time_stage_2 f
LEFT JOIN stage_2_reasons_oct r
    ON f.borrower_identifier = r.borrower_identifier
   AND f.first_stage_2_date = r.reporting_date
ORDER BY
    f.borrower_identifier,
    r.ifrs_stage_reason;

select reporting_date, borrower_identifier, ifrs_stage_reason
    FROM credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios
    WHERE ifrs_stage = 2
    and reporting_date = '2026-09-30'
    order by 1


select * from credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios
where reporting_date = '2026-09-30'
limit 100

grant SELECT on credit_risk_playground.mrt_default_flags_temp to vladyslav_vasichkin_reader;



select pool_cut_off_date, loan_identifier, left(loan_identifier, 7) as ln, property_identifier, loan_origination_date,
borrower_identifier, account_status, valuation_amount, current_valuation_amount, current_valuation_type, original_valuation_type,
original_loan_to_value, current_loan_to_value, original_balance, current_balance
from credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw 
where 1=1
and left(loan_identifier, 7) = '2295350'
--and borrower_identifier = '5397737'
order by 1




select *, LEFT(loan_identifier, 7) as ln
from credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw 
where pool_cut_off_date = '2026-11-30'
and loan_origination_date::DATE > '2026-08-31'::DATE
and loan_origination_date::DATE <= '2026-10-31'::DATE



select stage, ifrs_stage_reason from credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3
where calc_date = '2026-10-31'
and stage = 2
group by 1,2


select itemno, stage, pd, ifrs_stage_reason from credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3
WHERE calc_date = '2026-10-31'
AND stage = 3
group by 1,2,3,4
order by 1,2,3,4


select etl_updated from pooldownload_lp_310
group by 1
order by 1


select * from public.mo_credit_check_credit_rule limit 10

select distinct pool_cut_off_date 
from credit_risk_playground.stg_mrt_rabobank_raw;
where pool_cut_off_date = '2024-11-30'



grant all on credit_risk_playground.stg_mrt_rabobank_raw to mohit_sinha_reader;


SELECT etl_updated FROM public.neomortgages_climate_risk_assessment
group by 1
order by 1

select * from public.neomortgages_climate_risk_assessment limit 100;

SELECT
    reportdate,
    SUM(CASE WHEN CAST(instrument_id AS VARCHAR) LIKE '%-%' THEN 0 ELSE ecl END) AS neo_ecl,
    SUM(CASE WHEN CAST(instrument_id AS VARCHAR) LIKE '%-%' THEN ecl ELSE 0 END) AS rabo_ecl,
    SUM(ecl) AS total_ecl,
    SUM(CASE WHEN CAST(instrument_id AS VARCHAR) LIKE '%-%' THEN 0 ELSE ead END) AS neo_ead,
    SUM(CASE WHEN CAST(instrument_id AS VARCHAR) LIKE '%-%' THEN ead ELSE 0 END) AS rabo_ead,
    SUM(ead) AS total_ead
FROM credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3
WHERE reportdate > '2025-05-31'
GROUP BY 1
ORDER BY 1
LIMIT 100;


WITH neo AS (
    SELECT
        CASE
            WHEN LEFT(TRIM(CAST(pool_cut_off_date AS VARCHAR)), 10) ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
            THEN LEFT(TRIM(CAST(pool_cut_off_date AS VARCHAR)), 10)::DATE
        END AS cut_off_date,
        SUM(
            CASE
                WHEN repayment_method = 1 THEN
                    COALESCE(current_balance::FLOAT, 0) +
                    CASE
                        WHEN TRIM(CAST(retained_amount AS VARCHAR)) ~ '^-?[0-9]+(\.[0-9]+)?$'
                        THEN TRIM(CAST(retained_amount AS VARCHAR))::FLOAT
                        ELSE 0
                    END
                ELSE 0
            END
        ) AS neo_balance_rm1,
        SUM(
            COALESCE(current_balance::FLOAT, 0) +
            CASE
                WHEN TRIM(CAST(retained_amount AS VARCHAR)) ~ '^-?[0-9]+(\.[0-9]+)?$'
                THEN TRIM(CAST(retained_amount AS VARCHAR))::FLOAT
                ELSE 0
            END
        ) AS neo_total_balance
    FROM credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw
    WHERE LEFT(TRIM(CAST(pool_cut_off_date AS VARCHAR)), 10) ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
      AND LEFT(TRIM(CAST(pool_cut_off_date AS VARCHAR)), 10) >= '2025-05-01'
    GROUP BY 1
),
rabo AS (
    SELECT
        CASE
            WHEN LEFT(TRIM(CAST(pool_cut_off_date AS VARCHAR)), 10) ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
            THEN LEFT(TRIM(CAST(pool_cut_off_date AS VARCHAR)), 10)::DATE
        END AS cut_off_date,
        SUM(CASE WHEN repayment_method = 1 THEN COALESCE(current_balance::FLOAT, 0) ELSE 0 END) AS rabo_balance_rm1,
        SUM(COALESCE(current_balance::FLOAT, 0)) AS rabo_total_balance
    FROM credit_risk_playground.stg_mrt_rabobank_raw
    WHERE LEFT(TRIM(CAST(pool_cut_off_date AS VARCHAR)), 10) ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
      AND LEFT(TRIM(CAST(pool_cut_off_date AS VARCHAR)), 10) >= '2025-05-01'
    GROUP BY 1
)
SELECT
    LAST_DAY(ADD_MONTHS(COALESCE(n.cut_off_date, r.cut_off_date), 1)) AS report_date,
    COALESCE(n.neo_balance_rm1, 0) AS neo_balance_rm1,
    COALESCE(r.rabo_balance_rm1, 0) AS rabo_balance_rm1,
    COALESCE(n.neo_balance_rm1, 0) + COALESCE(r.rabo_balance_rm1, 0) AS total_balance_rm1,
    COALESCE(n.neo_total_balance, 0) AS neo_total_balance,
    COALESCE(r.rabo_total_balance, 0) AS rabo_total_balance,
    COALESCE(n.neo_total_balance, 0) + COALESCE(r.rabo_total_balance, 0) AS overall_total_balance
FROM neo n
FULL OUTER JOIN rabo r
    ON n.cut_off_date = r.cut_off_date
WHERE LAST_DAY(ADD_MONTHS(COALESCE(n.cut_off_date, r.cut_off_date), 1)) > '2025-05-31'::DATE
ORDER BY
    report_date;


grant select on credit_risk_playground.stg_mrt_rabobank_raw to alfred_teye_reader;

select payment_type, sum(current_balance), count(loan_identifier) 
from credit_risk_playground.stg_mrt_rabobank_raw
where pool_cut_off_date = '2026-08-31'
--and repayment_method = 1
group by 1



select repayment_method, sum(current_balance), count(loan_identifier)
from credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw
where pool_cut_off_date = '2026-08-31'
group by 1


select * from credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw
where pool_cut_off_date = '2026-08-31'
and repayment_method = 1
limit 100;

SELECT loannumber, originalloanpartnumber, MAX(remainingdebtamount_cal) AS remainingdebtamount_cal 
FROM mo_loan_application_in_process_loan_part 
WHERE applicationindexnumber = 2 
AND origin != 'Deactivated' 
AND etl_updated::DATE = '2026-08-31' 
and loannumber = 2173981
GROUP BY loannumber, originalloanpartnumber
group by 1,2



SELECT *
    FROM bo_loan_management_loan_part
    WHERE etl_updated::DATE = '2026-08-31'::DATE
    and nr_lnng = 2173981
order by nr_lnng, nr_lnngdl

select * from credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw 
where pool_cut_off_date = '2026-08-31'
and LEFT(loan_identifier, 7) = '2173981'

select * from credit_risk_playground.stg_mrt_neo_pipeline limit 100;

select * from credit_risk_playground.stg_mrt_neo_pipeline_2025_10_07;

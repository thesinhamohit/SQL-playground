/*

DROP TABLE IF EXISTS credit_risk_playground.stg_mrt_neo_credit_risk_calculations_with_scenarios_Oct26;

CREATE TABLE credit_risk_playground.stg_mrt_neo_credit_risk_calculations_with_scenarios_Oct26 AS
SELECT *
FROM credit_risk_playground.stg_mrt_neo_credit_risk_calculations_with_scenarios
WHERE pool_cut_off_date <= '2026-07-31';
*/

insert into credit_risk_playground.stg_mrt_neo_credit_risk_calculations_with_scenarios_Oct26

with reporting_date as (
 select '2026-08-31'::date as reporting_date
),

collateral_details as (
   select 
      distinct 
      loannumber,
	  typeofrealestate,
	  case 
		  when lower(typeofrealestate) like '%house%' then 'house'
	      else 'apartment'
	  end as property_class,
	  constructionyear,
	  case 
   		when constructionyear <= 1945 or constructionyear is null then 1
   		when constructionyear <= 1964 then 2
   		when constructionyear <= 1974 then 3
   		when constructionyear <= 1982 then 4
   		when constructionyear <= 1987 then 5
   		when constructionyear <= 1991 then 6
   		when constructionyear <= 1999 then 7
   		when constructionyear <= 2005 then 8
   		else 9
   end building_year,
	  energylabel,
	  case 
		  when lower(energylabel) like '%gel%' then 'G'
	  	  when lower(energylabel) like '%a%' then 'A'
	  	  when energylabel is null and building_year = 1 then 'G'
   	      when energylabel is null and building_year in (1,2) and property_class in ('house') then 'F'
   	      when energylabel is null and building_year = 2 and property_class in ('apartment') then 'E'
   	      when energylabel is null and building_year = 3 and property_class in ('house') then 'D'
   	      when energylabel is null and building_year = 3 and property_class in ('apartment') then 'F'
   	      when energylabel is null and building_year in (4,5,6) then 'C'
   	      when energylabel is null and building_year = 7 then 'B'
          when energylabel is null and building_year = 8 then 'B'
          when energylabel is null and building_year = 9 then 'A'  
	  	  else energylabel
	  end as energy_label
   from mo_collateral_collateral 
   where ismaincollateral = 'T' and etl_updated = (select max(etl_updated) from mo_collateral_collateral)
   order by loannumber 
),

temp_neo_exposures as (
	select 
		neo.pool_cut_off_date::date as pool_cut_off_date,
		neo.borrower_identifier,
		neo.loan_identifier,
		case
			when type_of_guarantee_provider=7 then 'NHG'
			else 'Non-NHG'
		end as segment,
		primary_income,
		secondary_income,
		case 
			when secondary_income is null then primary_income
			else primary_income + secondary_income
		end as total_income,
		case
			when borrowers_employment_status is null then 10
			else borrowers_employment_status::numeric
		end as borrowers_employment_status,			
		loan_origination_date,
		date_of_loan_maturity,
		TO_DATE(concat(replace(case when interest_revision_date_1 like 'N%' then null else interest_revision_date_1 end,'-','/'),'/01'),'YYYY/MM/DD') as interest_revision_date,
		loan_term,
		case
			when loan_term::numeric <= 30 then 'Brigding'
			else 'Standard'
		end as purpose,
		original_balance,
		neo.current_balance,
		case 
			when retained_amount is null then 0
			else retained_amount::float
		end as undrawn_loanpart,
		payment_type, 
		payment_due,
		debt_to_income,
		current_interest_rate,
		interest_rate_reset_interval,
		geographic_region_list,
		original_loan_to_value,
		valuation_amount,
		current_loan_to_value,
		current_valuation_amount,
		property_value_at_time_of_latest_loan_advance,
		indexed_foreclosure_value,
		case 
			when type_of_guarantee_provider = 7 then greatest(0, neo.current_balance -(original_balance  * 0.1) )
			else 0
		end as guaranteed_foreclosure_value,
		neo.account_status,
		/*
		case 
			when number_months_in_arrears::numeric is null then 0
			else number_months_in_arrears::numeric
		end as number_months_in_arrears,
		
		last_day(dateadd(Day, 15, case when date_last_current like 'N%' then null else date_last_current::date end ))::date as first_date_in_arrears,
		case when date_last_in_arrears like 'N%' then null else date_last_in_arrears::date end as date_last_in_arrears_temp,
		
		case when date_last_current like 'N%' then null else date_last_current::date end as date_last_current_temp,
		
		case 
            when date_last_in_arrears_temp is null and date_last_current is null then null
            when date_last_in_arrears_temp is null and date_last_current is not null then pool_cut_off_date::date
            when date_last_in_arrears_temp is not null then date_last_in_arrears_temp::date
        end as last_arrears_info_date, */
		arr.number_of_months_arrears as number_months_in_arrears,
		arr.first_date_in_arrears,
		arr.last_arrears_info_date,
		arr.consecutive_months_in_arrears,
		arr.arrears_balance_ratio,
		
        neo.arrears_balance 
    from reporting_date rdate
	inner join credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw as neo --- credit_risk_playground.stg_mrt_neo_raw as neo
	on neo.pool_cut_off_date::date = rdate.reporting_date
	left join credit_risk_playground.stg_mrt_neo_arrears_list as arr
	on neo.pool_cut_off_date = arr.pool_cut_off_date
	and neo.borrower_identifier = arr.borrower_identifier
	and neo.loan_identifier = arr.loan_identifier
	where neo.current_balance <> 0
),

temp_neo_exposures1 as (
select 
     a.*,
     loannumber,
     constructionyear,
     energylabel,
     energy_label,
     typeofrealestate,
     row_number() over(partition by loan_identifier order by loan_identifier) as dups
from temp_neo_exposures a
left join collateral_details b
on substring(a.loan_identifier,1,7)::numeric = b.loannumber::numeric
),

neo_exposures as (
   select * from temp_neo_exposures1 
   where dups = 1
),

neo_customer_level_expo as (
		select 
			pool_cut_off_date,
			borrower_identifier,
			sum(original_balance) as customer_level_original_balance,
			sum(current_balance) as customer_level_current_balance,
			sum(current_valuation_amount) as total_collateral_value
		from neo_exposures
		where dups=1
		group by pool_cut_off_date, borrower_identifier
),
		
bridge_exposures as (
	select 
		pool_cut_off_date,
		borrower_identifier,
		sum(case when current_balance is null then 0 else current_balance end) as current_bridge_exposure
	from neo_exposures
	where loan_term <= 30 --purpose='Bridging'
	group by pool_cut_off_date, borrower_identifier
),

mev_plus_parameter_inputs as ( --- INDEX value scalar OR LGD-factor
	select 
	temp_mev.*,
	exp(pd_factor_constant + (pd_factor_ur_coeff * ur_diff_12m_down_scen) + (pd_factor_ir_coeff * ir_diff_12m_down_scen)) as pd_factor_down_scen,
	exp(pd_factor_constant + (pd_factor_ur_coeff * ur_diff_12m_neu_scen) + (pd_factor_ir_coeff * ir_diff_12m_neu_scen)) as pd_factor_neu_scen,
	exp(pd_factor_constant + (pd_factor_ur_coeff * ur_diff_12m_up_scen) + (pd_factor_ir_coeff * ir_diff_12m_up_scen)) as pd_factor_up_scen,
	
	exp(indexed_vlaue_scalar_const + (indexed_vlaue_scalar_rhpi_coeff * rhpi_log_diff_12m_lag_1_down_scen) + (indexed_vlaue_scalar_gdp_coeff * gdp_diff_12m_down_scen) ) as indexed_vlaue_scalar_down_scen,
	exp(indexed_vlaue_scalar_const + (indexed_vlaue_scalar_rhpi_coeff * rhpi_log_diff_12m_lag_1_neu_scen) + (indexed_vlaue_scalar_gdp_coeff * gdp_diff_12m_neu_scen) ) as indexed_vlaue_scalar_neu_scen,
	exp(indexed_vlaue_scalar_const + (indexed_vlaue_scalar_rhpi_coeff * rhpi_log_diff_12m_lag_1_up_scen) + (indexed_vlaue_scalar_gdp_coeff * gdp_diff_12m_up_scen) ) as indexed_vlaue_scalar_up_scen
		
	from (
		select 
					a.reference_date as ref_date,
					a.ur_diff_12m_down_scen,
    				a.ur_diff_12m_neu_scen,
    				a.ur_diff_12m_up_scen,
    
   					a.ir_diff_12m_down_scen,
    				a.ir_diff_12m_neu_scen,
    				a.ir_diff_12m_up_scen,
    
   					a.gdp_diff_12m_down_scen, 
				    a.gdp_diff_12m_neu_scen, 
				    a.gdp_diff_12m_up_scen, 
				    
				    a.rhpi_log_diff_12m_lag_1_down_scen,
				    a.rhpi_log_diff_12m_lag_1_neu_scen,
				    a.rhpi_log_diff_12m_lag_1_up_scen,
										
					b.value as cure_rate,
					c.coefficient as pd_factor_constant,
					d.coefficient as pd_factor_ur_coeff,
					e.coefficient as pd_factor_ir_coeff,
					f.coefficient as indexed_vlaue_scalar_const,
					g.coefficient as indexed_vlaue_scalar_rhpi_coeff,
					h.coefficient as indexed_vlaue_scalar_gdp_coeff,
					i.surcharge as forcl_discount,
					j.surcharge as forcl_variable_cost
				from credit_risk_playground.stg_mrt_ifrs9_mev_input_data as a, 
					credit_risk_playground.stg_mrt_portfolio_parameters as b,
					credit_risk_playground.stg_mrt_risk_model_parameters as c,
					credit_risk_playground.stg_mrt_risk_model_parameters as d,
					credit_risk_playground.stg_mrt_risk_model_parameters as e,
					credit_risk_playground.stg_mrt_risk_model_parameters as f,
					credit_risk_playground.stg_mrt_risk_model_parameters as g,
					credit_risk_playground.stg_mrt_risk_model_parameters as h,
					credit_risk_playground.stg_mrt_fitch_foreclosure_discounts as i,
					credit_risk_playground.stg_mrt_fitch_foreclosure_discounts as j
				where b.parameter_name='cure_rate'
				and c.main_model='pd' and c.sub_model='pd_factor' and c.variable_name='constant' 
				and d.main_model='pd' and d.sub_model='pd_factor' and d.variable_name='diff_12m_ur' 
				and e.main_model='pd' and e.sub_model='pd_factor' and e.variable_name='diff_12m_ir' 
				and f.main_model='lgd' and f.sub_model='indexed_value_scaler' and f.variable_name='constant'
				and g.main_model='lgd' and g.sub_model='indexed_value_scaler' and g.variable_name='log_diff_12m_rhpi_lag_1'
				and h.main_model='lgd' and h.sub_model='indexed_value_scaler' and h.variable_name='diff_12m_gdp'
				and i.discount = 'Foreclosed_Sale_Adjustment'
				and j.discount = 'Variable_Foreclosure_Cost'
			) temp_mev
)
,

temp_aggregation as(
	select 
		neo_expo.*,
		---coalesce(datediff('months', neo_expo.first_date_in_arrears,neo_expo.last_arrears_info_date) + 1,0) as consecutive_months_in_arrears,
		cust_level_expo.customer_level_original_balance,
		cust_level_expo.customer_level_current_balance,	
		cust_level_expo.total_collateral_value,
		case 
			when bridge.current_bridge_exposure is null then 0 
			else bridge.current_bridge_exposure 
		end as current_bridge_exposure 
	from neo_exposures as neo_expo
	left join neo_customer_level_expo as cust_level_expo
	on neo_expo.pool_cut_off_date = cust_level_expo.pool_cut_off_date
	and neo_expo.borrower_identifier = cust_level_expo.borrower_identifier
	left join bridge_exposures as bridge
	on cust_level_expo.pool_cut_off_date = bridge.pool_cut_off_date
	and cust_level_expo.borrower_identifier = bridge.borrower_identifier
),

temp_aggregation1 as (
	select 
		tmp_tbl.*,
		customer_level_current_balance / total_income  as  current_debt_to_income_ratio,
		(customer_level_current_balance - current_bridge_exposure) / total_income  as  current_debt_to_income_ratio_excl_bridge,
		case 
		/*--- calculate rwa based on the following:
		# 1. 75% charge on the 10% un-guaranteed part, 
		# 2. 35% charge on LTV up to 80% and 75% for LTV above 80%
		*/
			when segment = 'NHG' then  0.75 * 0.1 * current_balance
			else 0.35 * current_balance + 0.4 * greatest(0, current_balance - 0.8 * current_valuation_amount)
    end as rwa,
    datediff('month', pool_cut_off_date::date,last_day(interest_revision_date)) as months_to_revision_date,
    datediff('year', pool_cut_off_date::date,date_of_loan_maturity::date) as remaining_term,
    (current_balance - undrawn_loanpart) * ((current_interest_rate /100) / 12) as next_month_interest_payment
    from temp_aggregation as tmp_tbl
),

-- loan level monthly repayments
temp_aggregation1a as( 
	select 
	  *,
	  greatest(0, payment_due - next_month_interest_payment) as one_month_paydown
	from temp_aggregation1	
),

temp_aggregation2 as (
	select 
		tmp_tbl1.*,
		(current_balance - undrawn_loanpart + one_month_paydown) * ((current_interest_rate/100) / 12) as prev_month_interest_payment,
		case 
			when loan_term <= 30 then 0
			else round(original_balance / loan_term, 2)
		end as monthly_redemption
	from temp_aggregation1a  as tmp_tbl1
	),
temp_aggregation3 as (-- customer level monthly payments
	select 
		tmp_tbl3.*,
		total_income / 12 as total_monthly_income,
		cust_level_prev_month_interest_payment,
		cust_level_monthly_redemption,
		case 
			when loan_term <=30 then 0
			else cust_level_monthly_redemption + cust_level_prev_month_interest_payment 	
		end as total_monthly_debt_service
	from temp_aggregation2 as tmp_tbl3
    left join (
	    select 
			pool_cut_off_date,
			borrower_identifier,
			sum(prev_month_interest_payment) as cust_level_prev_month_interest_payment,
			sum(monthly_redemption) as cust_level_monthly_redemption
		from temp_aggregation2
		group by 1,2
    ) tmp_tbl4
	on tmp_tbl3.pool_cut_off_date = tmp_tbl4.pool_cut_off_date
	and tmp_tbl3.borrower_identifier = tmp_tbl4.borrower_identifier
),

-- Fitch classes
temp_aggregation3a as (
select
			*,
			case 
				when loan_term <= 30 or current_balance = 0 then 0
				else 100 * (total_monthly_debt_service / total_monthly_income)
			end as fitch_dti	
		from temp_aggregation3
),

temp_aggregation4 as (

	select 
		*,
		case
			when current_loan_to_value is null then null
		    when current_loan_to_value < 65 then 1
		    when current_loan_to_value < 85 then 2
		    when current_loan_to_value < 95 then 3
	    	else 4
   		end as fitch_ltv_class,
    
    case 
	    when months_to_revision_date is null then null
	    when months_to_revision_date / 12 < 8  then 1
	    when months_to_revision_date / 12 < 12 then 2
    	when months_to_revision_date / 12 < 17 then 3
    	when months_to_revision_date / 12 < 25 then 4
    	else 5
    end as fitch_term_class,
    case 
	    when loan_term is null then  null
	    when loan_term <= 24 then 0
    	when fitch_dti < 20 then 1
    	when fitch_dti < 30 then 2
    	when fitch_dti < 40 then 3
    	when fitch_dti < 50 then 4
    	else 5
    end as fitch_dti_class,
    
    case 
	    when original_loan_to_value is null then null
	    when original_loan_to_value <40 then '<40'
		when original_loan_to_value <50 then '40-50'
		when original_loan_to_value <60 then '50-60'
		when original_loan_to_value <65 then '60-65'
		when original_loan_to_value <70 then '65-70'
		when original_loan_to_value <75 then '70-75'
		when original_loan_to_value <80 then '75-80'
		when original_loan_to_value <85 then '80-85'
		when original_loan_to_value <90 then '85-90'
		when original_loan_to_value <95 then '90-95'
		when original_loan_to_value <100 then '95-100'
		when original_loan_to_value <105 then '100-105'
		when original_loan_to_value <110 then '105-110'
		else '>=110'
    end as fitch_oltv_class,
    
    case
	    when current_loan_to_value is null then null
	    when current_loan_to_value <40 then '<40'
		when current_loan_to_value <50 then '40-50'
		when current_loan_to_value <60 then '50-60'
		when current_loan_to_value <65 then '60-65'
		when current_loan_to_value <70 then '65-70'
		when current_loan_to_value <75 then '70-75'
		when current_loan_to_value <80 then '75-80'
		when current_loan_to_value <85 then '80-85'
		when current_loan_to_value <90 then '85-90'
		when current_loan_to_value <95 then '90-95'
		when current_loan_to_value <100 then '95-100'
		when current_loan_to_value <105 then '100-105'
		when current_loan_to_value <110 then '105-110'
		else '>=110'	
    end as fitch_cltv_class,
    case 
	    when remaining_term is null then null
	    when remaining_term < 5 then '<5' 
	    when remaining_term < 10 then '5-10' 
	    when remaining_term < 15 then '10-15' 
	    when remaining_term < 20 then '15-20'
	    when remaining_term < 25 then '20-25' 
    	else '>=25'
    end as fitch_remaining_term_class,
    case 
	    when original_loan_to_value is null then null
	    when original_loan_to_value <50 then '<50'
		when original_loan_to_value <60 then '50-60'
		when original_loan_to_value <70 then '60-70'
		when original_loan_to_value <80 then '70-80'
		when original_loan_to_value <90 then '80-90'
		else '>=90' 	
    end as fitch_oltv_term_class,
    case 
	    when current_loan_to_value is null then null
	    when current_loan_to_value <50 then '<50'
		when current_loan_to_value <60 then '50-60'
		when current_loan_to_value <70 then '60-70'
		when current_loan_to_value <80 then '70-80'
		when current_loan_to_value <90 then '80-90'
		else '>=90' 	
    end as fitch_cltv_term_class
	from temp_aggregation3a
),

temp_aggregation5 as (-- assign fitch baseline ff
	select
	 temp_tbl6.*,
	 base_ff.baseline_ff 
	from temp_aggregation4 as temp_tbl6
	left join credit_risk_playground.stg_mrt_fitch_ff_baseline as base_ff
	on  temp_tbl6.fitch_cltv_class = base_ff.ltv_class 
	and temp_tbl6.fitch_dti_class = base_ff.dti_class 
),

temp_aggregation6 as (-- assign i/o adjustment
	select
	 temp_tbl7.*,
	 io_adjustment.io_adjustment
	from temp_aggregation5 as temp_tbl7
	left join credit_risk_playground.stg_mrt_fitch_ff_io_adjustment as io_adjustment
	on  temp_tbl7.fitch_oltv_term_class = io_adjustment.ltv_class 
	and temp_tbl7.fitch_remaining_term_class = io_adjustment.remaining_term_class 
),
temp_aggregation7 as (-- assign income source adjustment
	select
	 temp_tbl8.*,
	 income_adj.income_adjustment 
	from temp_aggregation6 as temp_tbl8
	left join credit_risk_playground.stg_mrt_fitch_income_adjustment as income_adj
	on  temp_tbl8.borrowers_employment_status= income_adj.income_source
),

temp_aggregation8 as (-- assign arrears floor
	select
	 temp_tbl9.*,
	 arrers_floor.ff_floor  
	from temp_aggregation7 as temp_tbl9
	left join credit_risk_playground.stg_mrt_fitch_arrears_floor as arrers_floor
	on  temp_tbl9.consecutive_months_in_arrears = arrers_floor.months_in_arrears 
),

temp_aggregation9 as (/* update baseline ff, io_adjustment and ff floor */
	select 
	    *,
		case 
			when loan_term <=24 or current_balance = 0 then 0
			else baseline_ff
		end as final_baseline_ff,
		case 
			when fitch_dti_class = 0 or payment_type <> 6  then 1
			else io_adjustment 
		end as final_io_adjustment, 
		case 
			when account_status in (2,3) and consecutive_months_in_arrears >= 3 and round(arrears_balance_ratio,1) >= 1 then 1    --***********
			when consecutive_months_in_arrears > 4 and arrears_balance > 5 then 0.55
			when consecutive_months_in_arrears > 4 and arrears_balance < 5 then 0
			else ff_floor 
		end as final_ff_floor 
	from temp_aggregation8
),
temp_aggregation10 as ( /*Assign  Calculate Fitch FF  */
select 
    tmptbl.*,
	-- annualisation /* -- 1/7 = 0.1428571 */ 
	/*
    case 
    	when tmptbl.account_status in (2,3) and arrears_balance_ratio > 1 then 100
    	when tmptbl.account_status=4 then null
    	else 100 * (1-power((1 - case when tmptbl.adjusted_fitch_base_ff is null then  100 * final_baseline_ff else  tmptbl.adjusted_fitch_base_ff end  /100), 0.1428571)) -- power 1/7 in R
    end as annualised_ff */
    case when borrower_identifier in (5389716, 5638173, 5580361) then 100 ---
    else 100 * (1-power((1 - tmptbl.adjusted_fitch_base_ff/100), 0.1428571)) 
    end as annualised_ff
  
	from (
	
		select
			*,
			
			
			least(100 * greatest(final_baseline_ff * final_io_adjustment * income_adjustment, final_ff_floor) + 
			(
			---- add esg adjustment to ff via energy lable
            ---- following  Buildings "Energy Efficiency and the Probability of Mortgage Default: The Dutch case",  Billio et al. (2021), 
            ---- we adjust the fitch ff (increasing ff for energy labels below B with 34bp)
			case when energy_label in ('A', 'B') then 0 else  0.34 end), 100) as adjusted_fitch_base_ff
			
		from temp_aggregation9
		
	) as tmptbl
),
/* combine aggregations with mev inputs */
temp_aggregation11 as ( 
	select  
		temp10.*,
		forcl_discount,
		forcl_variable_cost,
		cure_rate,		
		pd_factor_down_scen,
		pd_factor_neu_scen,
		pd_factor_up_scen,
	
		indexed_vlaue_scalar_down_scen,
		indexed_vlaue_scalar_neu_scen,
		indexed_vlaue_scalar_up_scen
		
	from temp_aggregation10 as temp10
	left join mev_plus_parameter_inputs as mevs_input
	on last_day(date_add('month', -1, temp10.pool_cut_off_date))::date  = mevs_input.ref_date
),

pd_pit_scenarios as ( /*Adjust PDs for cure rate and MEV */
	select 
		temp11.*,
		case 
			when annualised_ff = 100 then 100
			else annualised_ff *  power((1-cure_rate),-1) 
		end as pd_ttc,
		
		case 
			when annualised_ff = 100 then 100
			else annualised_ff *  power((1-cure_rate),-1) * pd_factor_down_scen 
		end as pd_pit_down_scen,
		
		case 
			when annualised_ff = 100 then 100
			else annualised_ff *  power((1-cure_rate),-1) * pd_factor_neu_scen 
		end as pd_pit_neu_scen,
		
		case 
			when annualised_ff = 100 then 100
			else annualised_ff *  power((1-cure_rate),-1) * pd_factor_up_scen 
		end as pd_pit_up_scen
		
		
	from temp_aggregation11 as temp11
	),
	
	
--- define PD pit as scenario weighted value
pd_pit_scenario_weighted as (

  select
    *,
    pd_pit_down_scen * 0.0225 + pd_pit_neu_scen * 0.955  + pd_pit_up_scen * 0.0225 as pd_pit
   
  from pd_pit_scenarios
),	
	
pd_pit_to_master_scale as (
select 
	temp_hold2.*,
	case 
			when pd_pit <  0.01 then 1
			when pd_pit <= 0.04 then 2
			when pd_pit <= 0.09 then 3
			when pd_pit <= 0.15 then 4
			when pd_pit <= 0.23 then 5
			when pd_pit <= 0.38 then 6
			when pd_pit <= 0.73 then 7
			when pd_pit <= 1.42 then 8
			when pd_pit <= 2.25 then 9
			when pd_pit <= 3.21 then 10
			when pd_pit <= 4.29 then 11
			when pd_pit <= 5.61 then 12
			when pd_pit <= 11.18 then 13
			when pd_pit <= 27.89 then 14
			when pd_pit <= 46.00 then 15
			when pd_pit <=60.86  then 16
			when pd_pit > 60.86 and pd_pit <= 99.99 then 17
			when account_status = 3 then 18
			when annualised_ff = 100 then  18
		end as pd_pit_class,
		-- Estimate loan level collateral value distributed according to loan-level exposures for lgd calculation later on
		(current_balance / customer_level_current_balance) * total_collateral_value  *  
    				(case when energy_label in ('A', 'B', 'C') then 1 else  (1-0.037) end) as collateral_value
from (
	select 
	    temp_hold1.*,
		case 
			when pd_pit <  0.01 then 0.00
			when pd_pit <= 0.04 then 0.03
			when pd_pit <= 0.09 then 0.07
			when pd_pit <= 0.15 then 0.13
			when pd_pit <= 0.23 then 0.19
			when pd_pit <= 0.38 then 0.30
			when pd_pit <= 0.73 then 0.49
			when pd_pit <= 1.42 then 1.10
			when pd_pit <= 2.25 then 1.85
			when pd_pit <= 3.21 then 2.75
			when pd_pit <= 4.29 then 3.75
			when pd_pit <= 5.61 then 4.91
			when pd_pit <= 11.18 then 6.43
			when pd_pit <= 27.89 then 19.45
			when pd_pit <= 46.00 then 40
			when pd_pit <=60.86  then 52.92
			when pd_pit > 60.86 and pd_pit <= 99.99 then 70
			when account_status = 3 then 100
			when annualised_ff = 100 then 100
		end as pd_pit_mastered,
		
		case 
			when pd_pit_neu_scen <  0.01 then 0.00
			when pd_pit_neu_scen <= 0.04 then 0.03
			when pd_pit_neu_scen <= 0.09 then 0.07
			when pd_pit_neu_scen <= 0.15 then 0.13
			when pd_pit_neu_scen <= 0.23 then 0.19
			when pd_pit_neu_scen <= 0.38 then 0.30
			when pd_pit_neu_scen <= 0.73 then 0.49
			when pd_pit_neu_scen <= 1.42 then 1.10
			when pd_pit_neu_scen <= 2.25 then 1.85
			when pd_pit_neu_scen <= 3.21 then 2.75
			when pd_pit_neu_scen <= 4.29 then 3.75
			when pd_pit_neu_scen <= 5.61 then 4.91
			when pd_pit_neu_scen <= 11.18 then 6.43
			when pd_pit_neu_scen <= 27.89 then 19.45
			when pd_pit_neu_scen <= 46.00 then 40
			when pd_pit_neu_scen <=60.86  then 52.92
			when pd_pit_neu_scen > 60.86 and pd_pit <= 99.99 then 70
			when account_status = 3 and consecutive_months_in_arrears >= 3 and round(arrears_balance_ratio,1) >= 1 then 100
			when annualised_ff = 100 then 100
		end as pd_pit_mastered_neu_scen,
		
		case 
			when pd_pit_up_scen <  0.01 then 0.00
			when pd_pit_up_scen <= 0.04 then 0.03
			when pd_pit_up_scen <= 0.09 then 0.07
			when pd_pit_up_scen <= 0.15 then 0.13
			when pd_pit_up_scen <= 0.23 then 0.19
			when pd_pit_up_scen <= 0.38 then 0.30
			when pd_pit_up_scen <= 0.73 then 0.49
			when pd_pit_up_scen <= 1.42 then 1.10
			when pd_pit_up_scen <= 2.25 then 1.85
			when pd_pit_up_scen <= 3.21 then 2.75
			when pd_pit_up_scen <= 4.29 then 3.75
			when pd_pit_up_scen <= 5.61 then 4.91
			when pd_pit_up_scen <= 11.18 then 6.43
			when pd_pit_up_scen <= 27.89 then 19.45
			when pd_pit_up_scen <= 46.00 then 40
			when pd_pit_up_scen <=60.86  then 52.92
			when pd_pit_up_scen > 60.86 and pd_pit <= 99.99 then 70
			when account_status = 3 and consecutive_months_in_arrears >= 3 and round(arrears_balance_ratio,1) >= 1 then 100
			when annualised_ff = 100 then 100
		end as pd_pit_mastered_up_scen,
		
		case 
			when pd_pit_down_scen <  0.01 then 0.00
			when pd_pit_down_scen <= 0.04 then 0.03
			when pd_pit_down_scen <= 0.09 then 0.07
			when pd_pit_down_scen <= 0.15 then 0.13
			when pd_pit_down_scen <= 0.23 then 0.19
			when pd_pit_down_scen <= 0.38 then 0.30
			when pd_pit_down_scen <= 0.73 then 0.49
			when pd_pit_down_scen <= 1.42 then 1.10
			when pd_pit_down_scen <= 2.25 then 1.85
			when pd_pit_down_scen <= 3.21 then 2.75
			when pd_pit_down_scen <= 4.29 then 3.75
			when pd_pit_down_scen <= 5.61 then 4.91
			when pd_pit_down_scen <= 11.18 then 6.43
			when pd_pit_down_scen <= 27.89 then 19.45
			when pd_pit_down_scen <= 46.00 then 40
			when pd_pit_down_scen <=60.86  then 52.92
			when pd_pit_down_scen > 60.86 and pd_pit <= 99.99 then 70
			when account_status = 3 and consecutive_months_in_arrears >= 3 and round(arrears_balance_ratio,1) >= 1 then 100
			when annualised_ff = 100 then 100
		end as pd_pit_mastered_down_scen
		
	from pd_pit_scenario_weighted as temp_hold1 ) as temp_hold2
),

collateral_adjustement as (
 	select 
    	temp13.*,
    	indexed_vlaue_scalar_down_scen * collateral_value as adjusted_collateral_value_down_scen,
    	indexed_vlaue_scalar_neu_scen * collateral_value as adjusted_collateral_value_neu_scen,
    	indexed_vlaue_scalar_up_scen * collateral_value as adjusted_collateral_value_up_scen
    	
    	
	from pd_pit_to_master_scale  as temp13
),

foreclosure_value_calculation as (
 	select 
    	temp14.*,
        greatest(guaranteed_foreclosure_value, adjusted_collateral_value_down_scen * (1 - forcl_discount - forcl_variable_cost)) as fitch_foreclosure_value_down_scen,
        greatest(guaranteed_foreclosure_value, adjusted_collateral_value_neu_scen * (1 - forcl_discount - forcl_variable_cost)) as fitch_foreclosure_value_neu_scen,
        greatest(guaranteed_foreclosure_value, adjusted_collateral_value_up_scen * (1 - forcl_discount - forcl_variable_cost)) as fitch_foreclosure_value_up_scen
        
        
	from collateral_adjustement as temp14
),

lgd_calculation as (
	select 
		 temp16.*,
		 case
			 when loan_term <= 24 then 0
		 	 else greatest(5, lgd_pit_down_scen) 
		 end as lgd_down_scen,
		 
		 case
			 when loan_term <= 24 then 0
		 	 else greatest(5, lgd_pit_neu_scen) 
		 end as lgd_neu_scen,
		 case
			 when loan_term <= 24 then 0
		 	 else greatest(5, lgd_pit_up_scen) 
		 end as lgd_up_scen	 
		  
	 from (select 
	    	temp15.*,
	    	case 
	    		when loan_term <= 24 or current_balance=0 then 0
	    		else 100 * (1 - cure_rate) * greatest(0, 1 - (fitch_foreclosure_value_down_scen / (current_balance)
	    		---else 100 * (1 - cure_rate) * greatest(0, 1 - (fitch_foreclosure_value_down_scen / (current_balance + ( (case when arrears_balance is null then 0 else arrears_balance end) * current_balance / customer_level_current_balance))
	    		))
	    	end as lgd_pit_down_scen,
	    	
	    	case 
	    		when loan_term <= 24 or current_balance=0 then 0
	    		else 100 * (1 - cure_rate) * greatest(0, 1 - (fitch_foreclosure_value_neu_scen / (current_balance)
	    		---else 100 * (1 - cure_rate) * greatest(0, 1 - (fitch_foreclosure_value_neu_scen / (current_balance + ( (case when arrears_balance is null then 0 else arrears_balance end) * current_balance / customer_level_current_balance))
	    		))
	    	end as lgd_pit_neu_scen,
	    	
	    	case 
	    		when loan_term <= 24 or current_balance=0 then 0
	    		else 100 * (1 - cure_rate) * greatest(0, 1 - (fitch_foreclosure_value_up_scen / (current_balance)
	    		---else 100 * (1 - cure_rate) * greatest(0, 1 - (fitch_foreclosure_value_up_scen / (current_balance + ( (case when arrears_balance is null then 0 else arrears_balance end) * current_balance / customer_level_current_balance))
	    		))
	    	end as lgd_pit_up_scen
	    	
		from foreclosure_value_calculation  as temp15) temp16
),

ecl_calculation as (
	select 
		*,
		lgd_down_scen * 0.0225 + lgd_neu_scen * 0.955  + lgd_up_scen * 0.0225 as lgd_weighted,
		pd_pit_mastered_down_scen/100 * (lgd_down_scen/100) * (current_balance) as ecl_down_scen,
		pd_pit_mastered_neu_scen/100 * (lgd_neu_scen/100) * (current_balance) as ecl_neu_scen,
		pd_pit_mastered_up_scen/100 * (lgd_up_scen/100) * (current_balance) as ecl_up_scen
		
		---pd_pit_mastered_down_scen/100 * (lgd_down_scen/100) * (current_balance + ( (case when arrears_balance is null then 0 else arrears_balance end) * current_balance / customer_level_current_balance)) as ecl_down_scen,
		---pd_pit_mastered_neu_scen/100 * (lgd_neu_scen/100) * (current_balance + ( (case when arrears_balance is null then 0 else arrears_balance end) * current_balance / customer_level_current_balance)) as ecl_neu_scen,
		---pd_pit_mastered_up_scen/100 * (lgd_up_scen/100) * (current_balance + ( (case when arrears_balance is null then 0 else arrears_balance end) * current_balance / customer_level_current_balance)) as ecl_up_scen
		
	from lgd_calculation
),

final_tbl as (

 select 
	 temp17.*,
	 ecl_down_scen * 0.0225 + ecl_neu_scen * 0.955  + ecl_up_scen * 0.0225 as expected_loss_1year,
	 (1 - power((1-0.003),least(7,greatest(0,remaining_term)))) * original_balance as performance_trigger,
	 province_code,
	 pronvince_name,
	 getdate() as etl_updated, 
 'alfred_teye'::text as created_by
 from ecl_calculation as temp17
 left join credit_risk_playground.stg_mrt_fitch_location_codes as geo_code
 on temp17.geographic_region_list = geo_code.geographical_code 
)

/*
select * from final_tbl
where current_balance > 0 --and pd_pit_mastered is null
order by pool_cut_off_date, borrower_identifier, loan_identifier;
*/
select 
	pool_cut_off_date::DATE
	,borrower_identifier::VARCHAR
	,loan_identifier::VARCHAR
	,segment::VARCHAR
	,primary_income::FLOAT
	,secondary_income::FLOAT
	,total_income::FLOAT
	,borrowers_employment_status::INTEGER
	,loan_origination_date::DATE 
	,date_of_loan_maturity::DATE 
	,interest_revision_date::DATE
	,loan_term::INTEGER
	,purpose::VARCHAR
	,original_balance::FLOAT
	,current_balance::FLOAT
	,undrawn_loanpart::FLOAT
	,payment_type::SMALLINT
	,payment_due::FLOAT
	,debt_to_income::FLOAT
	,current_interest_rate::FLOAT
	,interest_rate_reset_interval::INTEGER
	,geographic_region_list::VARCHAR
	,original_loan_to_value::FLOAT
	,valuation_amount::FLOAT
	,current_loan_to_value::FLOAT
	,current_valuation_amount::FLOAT
	,property_value_at_time_of_latest_loan_advance::FLOAT
	,indexed_foreclosure_value::FLOAT
	,guaranteed_foreclosure_value::FLOAT
	,fitch_dti::FLOAT debt_service_coverage_ratio
	,account_status::SMALLINT
	,number_months_in_arrears::INTEGER
	,first_date_in_arrears::DATE
	,last_arrears_info_date::DATE
	,arrears_balance::FLOAT   
	,consecutive_months_in_arrears::INT
	,customer_level_original_balance::FLOAT 
	,customer_level_current_balance::FLOAT 
	,total_collateral_value::FLOAT
	,current_bridge_exposure::FLOAT
	,arrears_balance_ratio::FLOAT
	,current_debt_to_income_ratio::FLOAT
	,current_debt_to_income_ratio_excl_bridge::FLOAT
	,rwa::FLOAT
	,months_to_revision_date::INT
	,remaining_term::INT
	,next_month_interest_payment::FLOAT
	,one_month_paydown::FLOAT
	,prev_month_interest_payment::FLOAT
	,monthly_redemption::FLOAT
	,total_monthly_income::FLOAT
	,cust_level_prev_month_interest_payment::FLOAT
	,cust_level_monthly_redemption::FLOAT
	,total_monthly_debt_service::FLOAT
	,fitch_dti::FLOAT 
	,fitch_ltv_class::INTEGER
	,fitch_term_class::INTEGER
	,fitch_dti_class::INTEGER
	,fitch_oltv_class::VARCHAR
	,fitch_cltv_class::VARCHAR
	,fitch_remaining_term_class::VARCHAR
	,fitch_oltv_term_class::VARCHAR
	,fitch_cltv_term_class::VARCHAR
	,baseline_ff::FLOAT
	,io_adjustment::FLOAT 
	,income_adjustment::FLOAT 
	,ff_floor::FLOAT
	,final_baseline_ff::FLOAT
	,final_io_adjustment::FLOAT
	,final_ff_floor::FLOAT 
	,adjusted_fitch_base_ff::FLOAT 
	,annualised_ff::FLOAT
	,forcl_discount::FLOAT
	,forcl_variable_cost::FLOAT
	,cure_rate::FLOAT
	,pd_factor_down_scen::FLOAT
	,pd_factor_neu_scen::FLOAT
	,pd_factor_up_scen::FLOAT
	,indexed_vlaue_scalar_down_scen::FLOAT
	,indexed_vlaue_scalar_neu_scen::FLOAT
	,indexed_vlaue_scalar_up_scen::FLOAT
	,pd_ttc::FLOAT
	,pd_pit_down_scen::FLOAT
	,pd_pit_neu_scen::FLOAT
	,pd_pit_up_scen::FLOAT
	,pd_pit::FLOAT
	,pd_pit_mastered::FLOAT 
	,pd_pit_mastered_neu_scen::FLOAT
	,pd_pit_mastered_up_scen::FLOAT
	,pd_pit_mastered_down_scen::FLOAT
	,pd_pit_class::INTEGER
	,collateral_value::FLOAT
	,adjusted_collateral_value_down_scen::FLOAT
	,adjusted_collateral_value_neu_scen::FLOAT
	,adjusted_collateral_value_up_scen::FLOAT
	,fitch_foreclosure_value_down_scen::FLOAT
	,fitch_foreclosure_value_neu_scen::FLOAT
	,fitch_foreclosure_value_up_scen::FLOAT
	,lgd_pit_down_scen::FLOAT
	,lgd_pit_neu_scen::FLOAT
	,lgd_pit_up_scen::FLOAT
	,lgd_down_scen::FLOAT
	,lgd_neu_scen::FLOAT
	,lgd_up_scen::FLOAT
	,lgd_weighted::FLOAT
	,ecl_down_scen::FLOAT
	,ecl_neu_scen::FLOAT
	,ecl_up_scen::FLOAT
	,expected_loss_1year::FLOAT
	,performance_trigger::FLOAT
	,province_code::INT
	,pronvince_name::VARCHAR
	,getdate() as etl_updated
	,'alfred_teye'::text as created_by
from final_tbl;


/*
--------------------

select 
    pool_cut_off_date,
    count(distinct borrower_identifier) as users,
    round(sum(current_balance)) bal,
    round(sum(undrawn_loanpart)) as retained,
	bal + retained as ead_total,
    round(sum(expected_loss_1year)) as ecl_1year
from credit_risk_playground.stg_mrt_neo_credit_risk_calculations_with_scenarios ---credit_risk_playground.stg_mrt_neo_credit_risk_calculations_with_scenarios 
group by 1
order by 1;


--delete from credit_risk_playground.stg_mrt_neo_credit_risk_calculations_with_scenarios 
--where pool_cut_off_date = '2026-01-31'
*/

/*
----
DROP TABLE IF EXISTS credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios_Oct26;

CREATE TABLE credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios_Oct26 AS
SELECT 
    *
FROM credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios_Sept26
WHERE reporting_date <= '2026-07-31';

----
*/

INSERT INTO credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios_Oct26
WITH RECURSIVE horizon(next_period) AS (
    SELECT 0
    UNION ALL
    SELECT next_period + 1 FROM horizon WHERE next_period < 36
),

report_date AS (
    SELECT '2026-08-31'::date AS reporting_date
),

-- 1. Baseline risk parameters
base_calculations AS (
    SELECT 
        risk_cal.pool_cut_off_date AS reporting_date,	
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
        COALESCE(risk_cal.current_interest_rate, non_null_rate) AS current_interest_rate,
        risk_cal.payment_type, 
        risk_cal.payment_due,
        risk_cal.arrears_balance,	
        risk_cal.number_months_in_arrears,
        risk_cal.account_status,
        risk_cal.consecutive_months_in_arrears AS mpd,
        risk_cal.pd_pit_mastered AS one_year_pd,	
        risk_cal.pd_pit_class AS rating_class,
        risk_cal.pd_pit_mastered_down_scen,
        risk_cal.pd_pit_mastered_neu_scen,
        risk_cal.pd_pit_mastered_up_scen,
        risk_cal.lgd_down_scen,
        risk_cal.lgd_neu_scen,
        risk_cal.lgd_up_scen,
        risk_cal.lgd_weighted,
        risk_cal.expected_loss_1year
    FROM credit_risk_playground.stg_mrt_neo_credit_risk_calculations_with_scenarios_Oct26 AS risk_cal
    LEFT JOIN (
        SELECT
            borrower_identifier, 
            loan_identifier,
            current_interest_rate AS non_null_rate,
            ROW_NUMBER() OVER(PARTITION BY borrower_identifier, loan_identifier ORDER BY pool_cut_off_date) AS rankings
        FROM credit_risk_playground.stg_mrt_neo_credit_risk_calculations_with_scenarios_Oct26
        WHERE current_interest_rate IS NOT NULL
    ) AS init_rates
        ON risk_cal.borrower_identifier = init_rates.borrower_identifier
        AND risk_cal.loan_identifier = init_rates.loan_identifier
        AND init_rates.rankings = 1
),

-- 2. Extract PDs at initial recognisation
initial_recognition_values AS (
    SELECT 
        a.*, 
        b.initial_pd
    FROM (
        SELECT
            MIN(pool_cut_off_date) AS first_date_in_portfolio,
            loan_identifier
        FROM credit_risk_playground.stg_mrt_neo_credit_risk_calculations
        GROUP BY loan_identifier
    ) a
    INNER JOIN (
        SELECT 
            pool_cut_off_date AS reporting_date,
            borrower_identifier, 
            loan_identifier,
            pd_pit_mastered AS initial_pd
        FROM credit_risk_playground.stg_mrt_neo_credit_risk_calculations
    ) b 
        ON a.first_date_in_portfolio = b.reporting_date
        AND a.loan_identifier = b.loan_identifier
),

-- Merge base_calculations with initial_recognition_values
merged_data AS (
    SELECT 
        init_values.first_date_in_portfolio,
        base.*,
        CASE 
            WHEN base.reporting_date::date > init_values.first_date_in_portfolio::date THEN init_values.initial_pd
            ELSE one_year_pd
        END AS initial_pd,
        ROW_NUMBER() OVER(PARTITION BY base.borrower_identifier, base.loan_identifier, base.reporting_date ORDER BY base.borrower_identifier, base.loan_identifier, base.reporting_date) AS duplicates
    FROM base_calculations AS base
    LEFT JOIN initial_recognition_values AS init_values
        USING(loan_identifier)
),

-- 3. Restrict data to indicated reporting date & calc ltpd
main_data AS (
    SELECT 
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
        CASE 
            WHEN initial_pd = 0 THEN 0
            ELSE 100 * (1 - POWER(1 - initial_pd / 100, remaining_term))  
        END AS initial_ltpd,
        CASE 
            WHEN one_year_pd = 0 THEN 0
            ELSE 100 * (1 - POWER(1 - one_year_pd / 100, remaining_term)) 
        END AS current_ltpd
    FROM merged_data AS md
    INNER JOIN report_date AS r_date
        USING(reporting_date)
    WHERE duplicates = 1
),
-- Fetch the most recent insurance status <= 1 month prior to reporting_date
insurance_status AS (
    SELECT 
        nr_pers, 
        provided, 
        ROW_NUMBER() OVER(PARTITION BY nr_pers ORDER BY as_of_date DESC) as rn
    FROM credit_risk_playground.mrt_insurance_flag
    WHERE as_of_date <= (SELECT DATEADD(MONTH, -1, reporting_date) FROM report_date)
),

-- Fetch forbearance status (one row per loan_identifier based on new logic)
forbearance_status AS (
    SELECT 
        loan_identifier,
        forbearance_flag,
        forborne_exposure
    FROM credit_risk_playground.mrt_forbearance_records
),

-- 4. Staging
ifrs_staging1 AS ( 
    SELECT 
        md.*,		 
        CASE 
            WHEN (md.one_year_pd = 100 OR md.account_status = 3) THEN 3
            WHEN (fb.forbearance_flag = 'Default') THEN 3
            WHEN ins.provided IS NOT NULL AND ins.provided <> 'Yes' THEN 2
            WHEN md.mpd >= 2 AND md.one_year_pd < 100 AND md.arrears_balance > 0 THEN 2
            WHEN (md.current_ltpd > 3 * md.initial_ltpd AND md.initial_ltpd <> 0) THEN 2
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
            
            WHEN (md.current_ltpd > 3 * md.initial_ltpd AND md.initial_ltpd <> 0) THEN 'Lifetime PD 3 times initial'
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

ifrs_staging_temp AS ( 
    SELECT 
        *,
        MAX(stage) OVER(PARTITION BY reporting_date, borrower_identifier) AS ifrs_stage,
        FIRST_VALUE(stage_reason) OVER(
            PARTITION BY reporting_date, borrower_identifier 
            ORDER BY stage DESC, stage_reason ASC
            ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING
        ) AS ifrs_stage_reason,
        one_year_pd AS one_year_pd_tmp
    FROM ifrs_staging1
),

ifrs_staging AS (
    SELECT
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
        CASE WHEN ifrs_stage = 3 THEN 100 ELSE one_year_pd_tmp END AS one_year_pd,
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
    FROM ifrs_staging_temp
),

-- 5. ECL for stage 1 and 3
ecl_calculation AS (
    SELECT 
        *,
        CASE 
            WHEN ifrs_stage = 1 THEN (one_year_pd / 100) * (lgd_down_scen / 100) * ead 
            WHEN ifrs_stage = 3 THEN (lgd_down_scen / 100) * ead 
        END AS ecl_down_scen,
        
        CASE 
            WHEN ifrs_stage = 1 THEN (one_year_pd / 100) * (lgd_neu_scen / 100) * ead 
            WHEN ifrs_stage = 3 THEN (lgd_neu_scen / 100) * ead 
        END AS ecl_neu_scen,
        
        CASE 
            WHEN ifrs_stage = 1 THEN (one_year_pd / 100) * (lgd_up_scen / 100) * ead 
            WHEN ifrs_stage = 3 THEN (lgd_up_scen / 100) * ead 
        END AS ecl_up_scen
    FROM ifrs_staging 
),

-- 6. Make cashflow projection for stage 2 and non-defaulted stage 3 ecl calculation
cashflow_projection1 AS (
    SELECT 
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
        next_period AS future_period
    FROM ecl_calculation 
    CROSS JOIN horizon
    WHERE ifrs_stage = 2
),

cashflow_projection2 AS (
    SELECT 
        *,
        100 * (POWER(1 - one_year_pd / 100, future_period) - POWER(1 - one_year_pd / 100, future_period + 1)) AS pd_future_period,
        CASE 
            WHEN payment_type = 1 THEN (CASE WHEN future_period = 0 THEN ead 
                        ELSE ROUND(ead * (POWER(1 + current_interest_rate / 1200, remaining_term) - POWER(1 + current_interest_rate / 1200, LEAST(future_period, remaining_term))) 
                                        / (POWER(1 + current_interest_rate / 1200, remaining_term) - 1), 2) END)
            WHEN payment_type = 2 THEN ROUND(GREATEST(ead - (future_period * ead / NULLIF(remaining_term, 0)), 0), 2)
            WHEN payment_type = 6 THEN (CASE WHEN future_period <= remaining_term THEN ead ELSE 0 END)
        END AS ead_future_period,
        POWER(1 + current_interest_rate / 100, -future_period) AS discount_factor
    FROM cashflow_projection1
),

-- 7. Lifetime ecl calculations
temp_lifetime_ecl AS (
    SELECT 
        *,
        (pd_future_period / 100) * (lgd_neu_scen / 100) * ead_future_period AS ecl_future_period_neu_scen,
        (pd_future_period / 100) * (lgd_down_scen / 100) * ead_future_period AS ecl_future_period_down_scen,
        (pd_future_period / 100) * (lgd_up_scen / 100) * ead_future_period AS ecl_future_period_up_scen,
        
        (pd_future_period / 100) * (lgd_neu_scen / 100) * ead_future_period * discount_factor AS ecl_future_period_discounted_neu_scen,
        (pd_future_period / 100) * (lgd_down_scen / 100) * ead_future_period * discount_factor AS ecl_future_period_discounted_down_scen,
        (pd_future_period / 100) * (lgd_up_scen / 100) * ead_future_period * discount_factor AS ecl_future_period_discounted_up_scen
    FROM cashflow_projection2
),

lifetime_ecl AS (
    SELECT 
        reporting_date,
        borrower_identifier,
        loan_identifier,
        ROUND(SUM(ecl_future_period_discounted_neu_scen * 0.955 + ecl_future_period_discounted_down_scen * 0.0225 + ecl_future_period_discounted_up_scen * 0.0225), 2) AS lifetime_ecl
    FROM temp_lifetime_ecl 
    GROUP BY reporting_date, borrower_identifier, loan_identifier, ifrs_stage
),

-- 8. Combine ecl calculation for all stages
final_ecl_calculation AS (
    SELECT 
        a.*,
        ROUND(COALESCE(a.ecl_down_scen * 0.0225 + a.ecl_neu_scen * 0.955 + a.ecl_up_scen * 0.0225, b.lifetime_ecl), 2) AS expected_credit_loss
    FROM ecl_calculation a
    LEFT JOIN lifetime_ecl b
        USING(reporting_date, borrower_identifier, loan_identifier)
)

SELECT 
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
    GETDATE() AS etl_updated,
    'alfred_teye'::TEXT AS created_by,
    ifrs_stage_reason 
FROM final_ecl_calculation;


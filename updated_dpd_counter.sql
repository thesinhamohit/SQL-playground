-- Correction of dpd_counter

/*
 * 

DROP TABLE IF EXISTS credit_risk_playground.stg_mrt_neo_credit_risk_calculations_with_scenarios_Nov26;
CREATE TABLE credit_risk_playground.stg_mrt_neo_credit_risk_calculations_with_scenarios_Nov26 AS
SELECT * 
FROM credit_risk_playground.stg_mrt_neo_credit_risk_calculations_with_scenarios
WHERE pool_cut_off_date <= '2026-07-31';

DROP TABLE IF EXISTS credit_risk_playground.stg_mrt_rabobank_credit_risk_calculations_with_scenarios_Nov26;
CREATE TABLE credit_risk_playground.stg_mrt_rabobank_credit_risk_calculations_with_scenarios_Nov26 AS
SELECT * 
FROM credit_risk_playground.stg_mrt_rabobank_credit_risk_calculations_with_scenarios
WHERE pool_cut_off_date <= '2026-07-31';

DROP TABLE IF EXISTS credit_risk_playground.stg_mrt_rabobank_ifrs9_ecl_reporting_with_scenarios_Nov26;
CREATE TABLE credit_risk_playground.stg_mrt_rabobank_ifrs9_ecl_reporting_with_scenarios_Nov26 AS
SELECT * 
FROM credit_risk_playground.stg_mrt_rabobank_ifrs9_ecl_reporting_with_scenarios
WHERE reporting_date <= '2026-07-31';

DROP TABLE IF EXISTS credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios_Nov26;
CREATE TABLE credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios_Nov26 AS
SELECT * 
FROM credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios
WHERE reporting_date <= '2026-07-31';

DROP TABLE IF EXISTS credit_risk_playground.stg_mrt_ifrs9_ecl_reporting_with_scenarios_Nov26;
CREATE TABLE credit_risk_playground.stg_mrt_ifrs9_ecl_reporting_with_scenarios_Nov26 AS
SELECT * 
FROM credit_risk_playground.stg_mrt_ifrs9_ecl_reporting_with_scenarios
WHERE ReportDate <= '2026-08-31';

DROP TABLE IF EXISTS credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3_Nov26;
CREATE TABLE credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3_Nov26 AS
SELECT * 
FROM credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3
WHERE ReportDate <= '2026-08-31';
 

DELETE FROM credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios
WHERE reporting_date = '2026-09-30';

DELETE FROM credit_risk_playground.stg_mrt_neo_credit_risk_calculations_with_scenarios 
WHERE pool_cut_off_date = '2026-09-30';

DELETE FROM credit_risk_playground.stg_mrt_ifrs9_ecl_reporting_with_scenarios
WHERE ReportDate = '2026-10-31';

DELETE FROM credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3
WHERE ReportDate = '2026-10-31';

 */

GRANT ALL ON credit_risk_playground.stg_mrt_rabobank_raw TO george_egan_reader;


 SELECT pool_cut_off_date, borrower_identifier, loan_identifier, arrears_balance, account_status, number_months_in_arrears
 FROM credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw
 WHERE pool_cut_off_date = '2026-09-30'
 order by 1,2,3
 LIMIT 100;
 
 
 WITH borrower_monthly_agg AS (
    SELECT 
        borrower_identifier,
        pool_cut_off_date::DATE AS pool_cut_off_date,
        SUM(arrears_balance) AS total_borrower_arrears,
        -- Calculate the balance ratio, using NULLIF to prevent division by zero errors
        SUM(arrears_balance) / NULLIF(SUM(current_balance), 0) AS borrower_balance_ratio
    FROM credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw
    GROUP BY 1, 2
),
arrears_islands AS (
    SELECT 
        borrower_identifier,
        pool_cut_off_date,
        borrower_balance_ratio,
        total_borrower_arrears,
        CASE WHEN total_borrower_arrears > 0 THEN 1 ELSE 0 END AS is_in_arrears,
        ROW_NUMBER() OVER (PARTITION BY borrower_identifier ORDER BY pool_cut_off_date) - 
        ROW_NUMBER() OVER (
            PARTITION BY borrower_identifier, 
            CASE WHEN total_borrower_arrears > 0 THEN 1 ELSE 0 END 
            ORDER BY pool_cut_off_date
        ) AS streak_id
    FROM borrower_monthly_agg
),
borrower_dpd AS (
    SELECT 
        borrower_identifier,
        pool_cut_off_date,
        borrower_balance_ratio,
        CASE 
            WHEN is_in_arrears = 0 THEN 0
            ELSE DATEDIFF(
                day, 
                DATE_TRUNC('month', MIN(pool_cut_off_date) OVER (PARTITION BY borrower_identifier, is_in_arrears, streak_id))::DATE, 
                pool_cut_off_date
            )
        END AS borrower_dpd_counter,
        -- New consecutive months logic using ROW_NUMBER
        CASE 
            WHEN is_in_arrears = 0 THEN 0
            ELSE ROW_NUMBER() OVER (PARTITION BY borrower_identifier, is_in_arrears, streak_id ORDER BY pool_cut_off_date)
        END AS consecutive_months_in_arrears
    FROM arrears_islands
)
SELECT 
    base.pool_cut_off_date,
    base.borrower_identifier,
    base.loan_identifier,
    base.arrears_balance,
    base.account_status,
    base.number_months_in_arrears,
    bdpd.borrower_dpd_counter,
    bdpd.consecutive_months_in_arrears,
    bdpd.borrower_balance_ratio
FROM credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw base
LEFT JOIN borrower_dpd bdpd 
    ON base.borrower_identifier = bdpd.borrower_identifier 
    AND base.pool_cut_off_date::DATE = bdpd.pool_cut_off_date
WHERE base.pool_cut_off_date = '2026-09-30'
  AND bdpd.borrower_dpd_counter > 90
  AND bdpd.borrower_balance_ratio > 0.0098
ORDER BY 
    base.borrower_identifier, 
    base.loan_identifier;
 
 
 select distinct borrower_identifier FROM credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw base
 WHERE pool_cut_off_date = '2026-09-30'
 and account_status = 3
 order by 1
 
 
 select distinct itemno from credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3
 where reportdate = '2026-10-31'
 and stage = 3
 order by 1
 
 select distinct borrower_identifier from credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios_Nov26
 where reporting_date = '2026-09-30'
 and stage = 3
 order by 1
 
 
 
 select pool_cut_off_date, borrower_identifier, loan_identifier, arrears_balance, account_status, number_months_in_arrears 
 from credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw
 where borrower_identifier = '5580361'
 order by pool_cut_off_date, borrower_identifier, loan_identifier
 
 
 select * from credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios
 where borrower_identifier = '5580361'
 order by reporting_date
 
 
 SELECT * FROM credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios_Nov26
 where borrower_identifier = '5580361'
 order by reporting_date
 
 select * from credit_risk_playground.stg_mrt_ifrs9_ecl_regreporting_v3_Nov26 limit 100;
 
 select distinct(borrower_identifier) from credit_risk_playground.stg_mrt_rabobank_credit_risk_calculations_with_scenarios
 where pool_cut_off_date = '2026-09-30'
 and consecutive_months_in_arrears > 0
 limit 100;
 
 select pool_cut_off_date, borrower_identifier, loan_identifier, arrears_balance, account_status, number_months_in_arrears, consecutive_months_in_arrears
 from credit_risk_playground.stg_mrt_rabobank_credit_risk_calculations_with_scenarios
 where 1=1
 and borrower_identifier in ('9000901545')
 order by pool_cut_off_date 
 limit 100;
 
 select pool_cut_off_date, borrower_identifier, loan_identifier, arrears_balance, account_status, number_months_in_arrears 
 from credit_risk_playground.stg_mrt_rabobank_raw_temp
 where borrower_identifier in ('9001105863')
 order by pool_cut_off_date 
 , '9001520068')
 
 
 /*To add the risk parameters to the the table credit_risk_playground.stg_mrt_neo_credit_risk_calculations:
 * parameters are adjusted for esg factors from june 2024
 * 1. Update the table credit_risk_playground.stg_mrt_neo_raw (see sql.script for this in the folder)
 * 2. update the table stg_mrt_mev_input_data with current MEV data (see sql.script for this in the folder)
 * 3. Update the reporting date in the first "With" statement in this query
 * 4. uncomment the insert line at the beginning of this query and run this scrip (in DBeaver) to add new data
 */
 
select borrower_identifier, consecutive_months_in_arrears, pd_pit_mastered, ROUND(arrears_balance_ratio * 100.0, 1), annualised_ff
from credit_risk_playground.stg_mrt_neo_credit_risk_calculations_with_scenarios_Nov26
where pool_cut_off_date = '2026-09-30'
--and pd_pit_mastered = 100
and borrower_identifier = '5580361'

select borrower_identifier
from credit_risk_playground.stg_mrt_neo_credit_risk_calculations_with_scenarios_Nov26
where pool_cut_off_date = '2026-09-30'
and pd_pit_mastered = 100

insert into credit_risk_playground.stg_mrt_neo_credit_risk_calculations_with_scenarios_Nov26

WITH reporting_date AS (
    SELECT '2026-09-30'::DATE AS reporting_date
),

-- 1. Borrower level aggregations for streaks
borrower_monthly_agg AS (
    SELECT 
        borrower_identifier,
        pool_cut_off_date::DATE AS pool_cut_off_date,
        SUM(arrears_balance) AS total_borrower_arrears,
        SUM(arrears_balance) / NULLIF(SUM(current_balance), 0) AS borrower_balance_ratio
    FROM credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw
    GROUP BY 1, 2
),

-- 2. Identify uninterrupted streaks (Islands)
arrears_islands AS (
    SELECT 
        borrower_identifier,
        pool_cut_off_date,
        borrower_balance_ratio,
        total_borrower_arrears,
        CASE WHEN total_borrower_arrears > 0 THEN 1 ELSE 0 END AS is_in_arrears,
        ROW_NUMBER() OVER (PARTITION BY borrower_identifier ORDER BY pool_cut_off_date) - 
        ROW_NUMBER() OVER (
            PARTITION BY borrower_identifier, 
            CASE WHEN total_borrower_arrears > 0 THEN 1 ELSE 0 END 
            ORDER BY pool_cut_off_date
        ) AS streak_id
    FROM borrower_monthly_agg
),

-- 3. Calculate rolling counter
borrower_streak_counter AS (
    SELECT 
        borrower_identifier,
        pool_cut_off_date,
        borrower_balance_ratio,
        CASE 
            WHEN is_in_arrears = 0 THEN 0
            -- Row number over the streak_id island acts as a perfect 1, 2, 3... counter
            ELSE ROW_NUMBER() OVER (PARTITION BY borrower_identifier, is_in_arrears, streak_id ORDER BY pool_cut_off_date)
        END AS consecutive_months_in_arrears
    FROM arrears_islands
),

collateral_details AS (
    SELECT 
        DISTINCT 
        loannumber,
        typeofrealestate,
        CASE 
            WHEN LOWER(typeofrealestate) LIKE '%house%' THEN 'house'
            ELSE 'apartment'
        END AS property_class,
        constructionyear,
        CASE 
            WHEN constructionyear <= 1945 OR constructionyear IS NULL THEN 1
            WHEN constructionyear <= 1964 THEN 2
            WHEN constructionyear <= 1974 THEN 3
            WHEN constructionyear <= 1982 THEN 4
            WHEN constructionyear <= 1987 THEN 5
            WHEN constructionyear <= 1991 THEN 6
            WHEN constructionyear <= 1999 THEN 7
            WHEN constructionyear <= 2005 THEN 8
            ELSE 9
        END building_year,
        energylabel,
        CASE 
            WHEN LOWER(energylabel) LIKE '%gel%' THEN 'G'
            WHEN LOWER(energylabel) LIKE '%a%' THEN 'A'
            WHEN energylabel IS NULL AND building_year = 1 THEN 'G'
            WHEN energylabel IS NULL AND building_year IN (1,2) AND property_class IN ('house') THEN 'F'
            WHEN energylabel IS NULL AND building_year = 2 AND property_class IN ('apartment') THEN 'E'
            WHEN energylabel IS NULL AND building_year = 3 AND property_class IN ('house') THEN 'D'
            WHEN energylabel IS NULL AND building_year = 3 AND property_class IN ('apartment') THEN 'F'
            WHEN energylabel IS NULL AND building_year IN (4,5,6) THEN 'C'
            WHEN energylabel IS NULL AND building_year = 7 THEN 'B'
            WHEN energylabel IS NULL AND building_year = 8 THEN 'B'
            WHEN energylabel IS NULL AND building_year = 9 THEN 'A'  
            ELSE energylabel
        END AS energy_label
    FROM mo_collateral_collateral 
    WHERE ismaincollateral = 'T' AND etl_updated = (SELECT MAX(etl_updated) FROM mo_collateral_collateral)
    ORDER BY loannumber 
),

temp_neo_exposures AS (
    SELECT 
        neo.pool_cut_off_date::DATE AS pool_cut_off_date,
        neo.borrower_identifier,
        neo.loan_identifier,
        CASE
            WHEN type_of_guarantee_provider = 7 THEN 'NHG'
            ELSE 'Non-NHG'
        END AS segment,
        primary_income,
        secondary_income,
        CASE 
            WHEN secondary_income IS NULL THEN primary_income
            ELSE primary_income + secondary_income
        END AS total_income,
        CASE
            WHEN borrowers_employment_status IS NULL THEN 10
            ELSE borrowers_employment_status::NUMERIC
        END AS borrowers_employment_status,			
        loan_origination_date,
        date_of_loan_maturity,
        TO_DATE(CONCAT(REPLACE(CASE WHEN interest_revision_date_1 LIKE 'N%' THEN NULL ELSE interest_revision_date_1 END, '-', '/'), '/01'), 'YYYY/MM/DD') AS interest_revision_date,
        loan_term,
        CASE
            WHEN loan_term::NUMERIC <= 30 THEN 'Brigding'
            ELSE 'Standard'
        END AS purpose,
        original_balance,
        neo.current_balance,
        CASE 
            WHEN retained_amount IS NULL THEN 0
            ELSE retained_amount::FLOAT
        END AS undrawn_loanpart,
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
        CASE 
            WHEN type_of_guarantee_provider = 7 THEN GREATEST(0, neo.current_balance - (original_balance * 0.1))
            ELSE 0
        END AS guaranteed_foreclosure_value,
        neo.account_status,
        arr.number_of_months_arrears AS number_months_in_arrears,
        arr.first_date_in_arrears,
        arr.last_arrears_info_date,
        
        -- Pulling in new consecutive months logic
        bsc.consecutive_months_in_arrears,
        bsc.borrower_balance_ratio AS arrears_balance_ratio_cust,
        
        neo.arrears_balance 
    FROM reporting_date rdate
    INNER JOIN credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw AS neo 
        ON neo.pool_cut_off_date::DATE = rdate.reporting_date
    LEFT JOIN credit_risk_playground.stg_mrt_neo_arrears_list AS arr
        ON neo.pool_cut_off_date = arr.pool_cut_off_date
        AND neo.borrower_identifier = arr.borrower_identifier
        AND neo.loan_identifier = arr.loan_identifier
    -- Joining the new rolling counter
    LEFT JOIN borrower_streak_counter bsc 
        ON neo.borrower_identifier = bsc.borrower_identifier 
        AND neo.pool_cut_off_date::DATE = bsc.pool_cut_off_date
    WHERE neo.current_balance <> 0
),

temp_neo_exposures1 AS (
    SELECT 
        a.*,
        loannumber,
        constructionyear,
        energylabel,
        energy_label,
        typeofrealestate,
        ROW_NUMBER() OVER(PARTITION BY loan_identifier ORDER BY loan_identifier) AS dups
    FROM temp_neo_exposures a
    LEFT JOIN collateral_details b
        ON SUBSTRING(a.loan_identifier, 1, 7)::NUMERIC = b.loannumber::NUMERIC
),

neo_exposures AS (
    SELECT *
    FROM temp_neo_exposures1 
    WHERE dups = 1
),

neo_customer_level_expo AS (
    SELECT 
        pool_cut_off_date,
        borrower_identifier,
        SUM(original_balance) AS customer_level_original_balance,
        SUM(current_balance) AS customer_level_current_balance,
        SUM(current_valuation_amount) AS total_collateral_value
    FROM neo_exposures
    WHERE dups=1
    GROUP BY pool_cut_off_date, borrower_identifier
),
		
bridge_exposures AS (
    SELECT 
        pool_cut_off_date,
        borrower_identifier,
        SUM(CASE WHEN current_balance IS NULL THEN 0 ELSE current_balance END) AS current_bridge_exposure
    FROM neo_exposures
    WHERE loan_term <= 30
    GROUP BY pool_cut_off_date, borrower_identifier
),

mev_plus_parameter_inputs AS (
    SELECT 
        temp_mev.*,
        EXP(pd_factor_constant + (pd_factor_ur_coeff * ur_diff_12m_down_scen) + (pd_factor_ir_coeff * ir_diff_12m_down_scen)) AS pd_factor_down_scen,
        EXP(pd_factor_constant + (pd_factor_ur_coeff * ur_diff_12m_neu_scen) + (pd_factor_ir_coeff * ir_diff_12m_neu_scen)) AS pd_factor_neu_scen,
        EXP(pd_factor_constant + (pd_factor_ur_coeff * ur_diff_12m_up_scen) + (pd_factor_ir_coeff * ir_diff_12m_up_scen)) AS pd_factor_up_scen,
        EXP(indexed_vlaue_scalar_const + (indexed_vlaue_scalar_rhpi_coeff * rhpi_log_diff_12m_lag_1_down_scen) + (indexed_vlaue_scalar_gdp_coeff * gdp_diff_12m_down_scen)) AS indexed_vlaue_scalar_down_scen,
        EXP(indexed_vlaue_scalar_const + (indexed_vlaue_scalar_rhpi_coeff * rhpi_log_diff_12m_lag_1_neu_scen) + (indexed_vlaue_scalar_gdp_coeff * gdp_diff_12m_neu_scen)) AS indexed_vlaue_scalar_neu_scen,
        EXP(indexed_vlaue_scalar_const + (indexed_vlaue_scalar_rhpi_coeff * rhpi_log_diff_12m_lag_1_up_scen) + (indexed_vlaue_scalar_gdp_coeff * gdp_diff_12m_up_scen)) AS indexed_vlaue_scalar_up_scen
    FROM (
        SELECT 
            a.reference_date AS ref_date,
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
            b.value AS cure_rate,
            c.coefficient AS pd_factor_constant,
            d.coefficient AS pd_factor_ur_coeff,
            e.coefficient AS pd_factor_ir_coeff,
            f.coefficient AS indexed_vlaue_scalar_const,
            g.coefficient AS indexed_vlaue_scalar_rhpi_coeff,
            h.coefficient AS indexed_vlaue_scalar_gdp_coeff,
            i.surcharge AS forcl_discount,
            j.surcharge AS forcl_variable_cost
        FROM credit_risk_playground.stg_mrt_ifrs9_mev_input_data AS a, 
             credit_risk_playground.stg_mrt_portfolio_parameters AS b,
             credit_risk_playground.stg_mrt_risk_model_parameters AS c,
             credit_risk_playground.stg_mrt_risk_model_parameters AS d,
             credit_risk_playground.stg_mrt_risk_model_parameters AS e,
             credit_risk_playground.stg_mrt_risk_model_parameters AS f,
             credit_risk_playground.stg_mrt_risk_model_parameters AS g,
             credit_risk_playground.stg_mrt_risk_model_parameters AS h,
             credit_risk_playground.stg_mrt_fitch_foreclosure_discounts AS i,
             credit_risk_playground.stg_mrt_fitch_foreclosure_discounts AS j
        WHERE b.parameter_name = 'cure_rate'
          AND c.main_model = 'pd' AND c.sub_model = 'pd_factor' AND c.variable_name = 'constant' 
          AND d.main_model = 'pd' AND d.sub_model = 'pd_factor' AND d.variable_name = 'diff_12m_ur' 
          AND e.main_model = 'pd' AND e.sub_model = 'pd_factor' AND e.variable_name = 'diff_12m_ir' 
          AND f.main_model = 'lgd' AND f.sub_model = 'indexed_value_scaler' AND f.variable_name = 'constant'
          AND g.main_model = 'lgd' AND g.sub_model = 'indexed_value_scaler' AND g.variable_name = 'log_diff_12m_rhpi_lag_1'
          AND h.main_model = 'lgd' AND h.sub_model = 'indexed_value_scaler' AND h.variable_name = 'diff_12m_gdp'
          AND i.discount = 'Foreclosed_Sale_Adjustment'
          AND j.discount = 'Variable_Foreclosure_Cost'
    ) temp_mev
),

temp_aggregation AS (
    SELECT 
        neo_expo.*,
        cust_level_expo.customer_level_original_balance,
        cust_level_expo.customer_level_current_balance,	
        cust_level_expo.total_collateral_value,
        CASE 
            WHEN bridge.current_bridge_exposure IS NULL THEN 0 
            ELSE bridge.current_bridge_exposure 
        END AS current_bridge_exposure 
    FROM neo_exposures AS neo_expo
    LEFT JOIN neo_customer_level_expo AS cust_level_expo
        ON neo_expo.pool_cut_off_date = cust_level_expo.pool_cut_off_date
        AND neo_expo.borrower_identifier = cust_level_expo.borrower_identifier
    LEFT JOIN bridge_exposures AS bridge
        ON cust_level_expo.pool_cut_off_date = bridge.pool_cut_off_date
        AND cust_level_expo.borrower_identifier = bridge.borrower_identifier
),

temp_aggregation1 AS (
    SELECT 
        tmp_tbl.*,
        customer_level_current_balance / total_income AS current_debt_to_income_ratio,
        (customer_level_current_balance - current_bridge_exposure) / total_income AS current_debt_to_income_ratio_excl_bridge,
        CASE 
            WHEN segment = 'NHG' THEN 0.75 * 0.1 * current_balance
            ELSE 0.35 * current_balance + 0.4 * GREATEST(0, current_balance - 0.8 * current_valuation_amount)
        END AS rwa,
        DATEDIFF('month', pool_cut_off_date::DATE, LAST_DAY(interest_revision_date)) AS months_to_revision_date,
        DATEDIFF('year', pool_cut_off_date::DATE, date_of_loan_maturity::DATE) AS remaining_term,
        (current_balance + undrawn_loanpart) * ((current_interest_rate / 100) / 12) AS next_month_interest_payment
    FROM temp_aggregation AS tmp_tbl
),

temp_aggregation1a AS ( 
    SELECT 
        *,
        GREATEST(0, payment_due - next_month_interest_payment) AS one_month_paydown
    FROM temp_aggregation1	
),

temp_aggregation2 AS (
    SELECT 
        tmp_tbl1.*,
        (current_balance + undrawn_loanpart + one_month_paydown) * ((current_interest_rate / 100) / 12) AS prev_month_interest_payment,
        CASE 
            WHEN loan_term <= 30 THEN 0
            ELSE ROUND(original_balance / loan_term, 2)
        END AS monthly_redemption
    FROM temp_aggregation1a AS tmp_tbl1
),

temp_aggregation3 AS (
    SELECT 
        tmp_tbl3.*,
        total_income / 12 AS total_monthly_income,
        cust_level_prev_month_interest_payment,
        cust_level_monthly_redemption,
        CASE 
            WHEN loan_term <= 30 THEN 0
            ELSE cust_level_monthly_redemption + cust_level_prev_month_interest_payment 	
        END AS total_monthly_debt_service
    FROM temp_aggregation2 AS tmp_tbl3
    LEFT JOIN (
        SELECT 
            pool_cut_off_date,
            borrower_identifier,
            SUM(prev_month_interest_payment) AS cust_level_prev_month_interest_payment,
            SUM(monthly_redemption) AS cust_level_monthly_redemption
        FROM temp_aggregation2
        GROUP BY 1, 2
    ) tmp_tbl4
        ON tmp_tbl3.pool_cut_off_date = tmp_tbl4.pool_cut_off_date
        AND tmp_tbl3.borrower_identifier = tmp_tbl4.borrower_identifier
),

temp_aggregation3a AS (
    SELECT
        *,
        CASE 
            WHEN loan_term <= 30 OR current_balance = 0 THEN 0
            ELSE 100 * (total_monthly_debt_service / total_monthly_income)
        END AS fitch_dti	
    FROM temp_aggregation3
),

temp_aggregation4 AS (
    SELECT 
        *,
        CASE
            WHEN current_loan_to_value IS NULL THEN NULL
            WHEN current_loan_to_value < 65 THEN 1
            WHEN current_loan_to_value < 85 THEN 2
            WHEN current_loan_to_value < 95 THEN 3
            ELSE 4
        END AS fitch_ltv_class,
        CASE 
            WHEN months_to_revision_date IS NULL THEN NULL
            WHEN months_to_revision_date / 12 < 8 THEN 1
            WHEN months_to_revision_date / 12 < 12 THEN 2
            WHEN months_to_revision_date / 12 < 17 THEN 3
            WHEN months_to_revision_date / 12 < 25 THEN 4
            ELSE 5
        END AS fitch_term_class,
        CASE 
            WHEN loan_term IS NULL THEN NULL
            WHEN loan_term <= 30 THEN 0
            WHEN fitch_dti < 20 THEN 1
            WHEN fitch_dti < 30 THEN 2
            WHEN fitch_dti < 40 THEN 3
            WHEN fitch_dti < 50 THEN 4
            ELSE 5
        END AS fitch_dti_class,
        CASE 
            WHEN original_loan_to_value IS NULL THEN NULL
            WHEN original_loan_to_value < 40 THEN '<40'
            WHEN original_loan_to_value < 50 THEN '40-50'
            WHEN original_loan_to_value < 60 THEN '50-60'
            WHEN original_loan_to_value < 65 THEN '60-65'
            WHEN original_loan_to_value < 70 THEN '65-70'
            WHEN original_loan_to_value < 75 THEN '70-75'
            WHEN original_loan_to_value < 80 THEN '75-80'
            WHEN original_loan_to_value < 85 THEN '80-85'
            WHEN original_loan_to_value < 90 THEN '85-90'
            WHEN original_loan_to_value < 95 THEN '90-95'
            WHEN original_loan_to_value < 100 THEN '95-100'
            WHEN original_loan_to_value < 105 THEN '100-105'
            WHEN original_loan_to_value < 110 THEN '105-110'
            ELSE '>=110'
        END AS fitch_oltv_class,
        CASE
            WHEN current_loan_to_value IS NULL THEN NULL
            WHEN current_loan_to_value < 40 THEN '<40'
            WHEN current_loan_to_value < 50 THEN '40-50'
            WHEN current_loan_to_value < 60 THEN '50-60'
            WHEN current_loan_to_value < 65 THEN '60-65'
            WHEN current_loan_to_value < 70 THEN '65-70'
            WHEN current_loan_to_value < 75 THEN '70-75'
            WHEN current_loan_to_value < 80 THEN '75-80'
            WHEN current_loan_to_value < 85 THEN '80-85'
            WHEN current_loan_to_value < 90 THEN '85-90'
            WHEN current_loan_to_value < 95 THEN '90-95'
            WHEN current_loan_to_value < 100 THEN '95-100'
            WHEN current_loan_to_value < 105 THEN '100-105'
            WHEN current_loan_to_value < 110 THEN '105-110'
            ELSE '>=110'	
        END AS fitch_cltv_class,
        CASE 
            WHEN remaining_term IS NULL THEN NULL
            WHEN remaining_term < 5 THEN '<5' 
            WHEN remaining_term < 10 THEN '5-10' 
            WHEN remaining_term < 15 THEN '10-15' 
            WHEN remaining_term < 20 THEN '15-20'
            WHEN remaining_term < 25 THEN '20-25' 
            ELSE '>=25'
        END AS fitch_remaining_term_class,
        CASE 
            WHEN original_loan_to_value IS NULL THEN NULL
            WHEN original_loan_to_value < 50 THEN '<50'
            WHEN original_loan_to_value < 60 THEN '50-60'
            WHEN original_loan_to_value < 70 THEN '60-70'
            WHEN original_loan_to_value < 80 THEN '70-80'
            WHEN original_loan_to_value < 90 THEN '80-90'
            ELSE '>=90' 	
        END AS fitch_oltv_term_class,
        CASE 
            WHEN current_loan_to_value IS NULL THEN NULL
            WHEN current_loan_to_value < 50 THEN '<50'
            WHEN current_loan_to_value < 60 THEN '50-60'
            WHEN current_loan_to_value < 70 THEN '60-70'
            WHEN current_loan_to_value < 80 THEN '70-80'
            WHEN current_loan_to_value < 90 THEN '80-90'
            ELSE '>=90' 	
        END AS fitch_cltv_term_class
    FROM temp_aggregation3a
),

temp_aggregation5 AS (
    SELECT
        temp_tbl6.*,
        base_ff.baseline_ff 
    FROM temp_aggregation4 AS temp_tbl6
    LEFT JOIN credit_risk_playground.stg_mrt_fitch_ff_baseline AS base_ff
        ON temp_tbl6.fitch_cltv_class = base_ff.ltv_class 
        AND temp_tbl6.fitch_dti_class = base_ff.dti_class 
),

temp_aggregation6 AS (
    SELECT
        temp_tbl7.*,
        io_adjustment.io_adjustment
    FROM temp_aggregation5 AS temp_tbl7
    LEFT JOIN credit_risk_playground.stg_mrt_fitch_ff_io_adjustment AS io_adjustment
        ON temp_tbl7.fitch_oltv_term_class = io_adjustment.ltv_class 
        AND temp_tbl7.fitch_remaining_term_class = io_adjustment.remaining_term_class 
),

temp_aggregation7 AS (
    SELECT
        temp_tbl8.*,
        income_adj.income_adjustment 
    FROM temp_aggregation6 AS temp_tbl8
    LEFT JOIN credit_risk_playground.stg_mrt_fitch_income_adjustment AS income_adj
        ON temp_tbl8.borrowers_employment_status = income_adj.income_source
),

temp_aggregation8 AS (
    SELECT
        temp_tbl9.*,
        arrers_floor.ff_floor  
    FROM temp_aggregation7 AS temp_tbl9
    LEFT JOIN credit_risk_playground.stg_mrt_fitch_arrears_floor AS arrers_floor
        ON temp_tbl9.consecutive_months_in_arrears = arrers_floor.months_in_arrears 
),

temp_aggregation9 AS (
    SELECT 
        *,
        CASE 
            WHEN loan_term <= 30 OR current_balance = 0 THEN 0
            ELSE baseline_ff
        END AS final_baseline_ff,
        CASE 
            WHEN fitch_dti_class = 0 OR payment_type <> 6 THEN 1
            ELSE io_adjustment 
        END AS final_io_adjustment, 
        CASE 
            WHEN account_status IN (2,3) AND consecutive_months_in_arrears >= 3 AND ROUND(arrears_balance_ratio_cust * 100.0, 1) >= 1.0 THEN 1
            WHEN consecutive_months_in_arrears > 4 AND arrears_balance > 5 THEN 0.55
            WHEN consecutive_months_in_arrears > 4 AND arrears_balance < 5 THEN 0
            ELSE ff_floor 
        END AS final_ff_floor 
    FROM temp_aggregation8
),

temp_aggregation10 AS (
    SELECT 
        tmptbl.*,
        CASE 
--            WHEN borrower_identifier IN (5389716, 5638173, 5580361) THEN 100
            WHEN borrower_identifier IN (0) THEN 100
            ELSE 100 * (1 - POWER((1 - (tmptbl.adjusted_fitch_base_ff / 100)), 0.1428571)) 
        END AS annualised_ff
    FROM (
        SELECT
            *,
            LEAST(100, GREATEST(final_baseline_ff * final_io_adjustment * income_adjustment, final_ff_floor) + 
            (
                CASE WHEN energy_label IN ('A', 'B') THEN 0 ELSE 0.34 END
            )) AS adjusted_fitch_base_ff
        FROM temp_aggregation9
    ) AS tmptbl
),

temp_aggregation11 AS ( 
    SELECT  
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
    FROM temp_aggregation10 AS temp10
    LEFT JOIN mev_plus_parameter_inputs AS mevs_input
        ON LAST_DAY(DATE_ADD('month', -1, temp10.pool_cut_off_date))::DATE = mevs_input.ref_date
),

pd_pit_scenarios AS (
    SELECT 
        temp11.*,
        CASE 
            WHEN annualised_ff = 100 THEN 100
            ELSE annualised_ff * POWER((1 - cure_rate), -1) 
        END AS pd_ttc,
        CASE 
            WHEN annualised_ff = 100 THEN 100
            ELSE annualised_ff * POWER((1 - cure_rate), -1) * pd_factor_down_scen 
        END AS pd_pit_down_scen,
        CASE 
            WHEN annualised_ff = 100 THEN 100
            ELSE annualised_ff * POWER((1 - cure_rate), -1) * pd_factor_neu_scen 
        END AS pd_pit_neu_scen,
        CASE 
            WHEN annualised_ff = 100 THEN 100
            ELSE annualised_ff * POWER((1 - cure_rate), -1) * pd_factor_up_scen 
        END AS pd_pit_up_scen
    FROM temp_aggregation11 AS temp11
),
	
pd_pit_scenario_weighted AS (
    SELECT
        *,
        (pd_pit_down_scen * 0.0225) + (pd_pit_neu_scen * 0.955) + (pd_pit_up_scen * 0.0225) AS pd_pit
    FROM pd_pit_scenarios
),	
	
pd_pit_to_master_scale AS (
    SELECT 
        temp_hold2.*,
        CASE 
	        WHEN account_status = 3 THEN 18
            WHEN annualised_ff = 100 THEN 18
            WHEN pd_pit < 0.01 THEN 1
            WHEN pd_pit <= 0.04 THEN 2
            WHEN pd_pit <= 0.09 THEN 3
            WHEN pd_pit <= 0.15 THEN 4
            WHEN pd_pit <= 0.23 THEN 5
            WHEN pd_pit <= 0.38 THEN 6
            WHEN pd_pit <= 0.73 THEN 7
            WHEN pd_pit <= 1.42 THEN 8
            WHEN pd_pit <= 2.25 THEN 9
            WHEN pd_pit <= 3.21 THEN 10
            WHEN pd_pit <= 4.29 THEN 11
            WHEN pd_pit <= 5.61 THEN 12
            WHEN pd_pit <= 11.18 THEN 13
            WHEN pd_pit <= 27.89 THEN 14
            WHEN pd_pit <= 46.00 THEN 15
            WHEN pd_pit <= 60.86 THEN 16
            WHEN pd_pit > 60.86 AND pd_pit <= 99.99 THEN 17
        END AS pd_pit_class,
        (current_balance / customer_level_current_balance) * total_collateral_value * 
        (CASE WHEN energy_label IN ('A', 'B', 'C') THEN 1 ELSE (1 - 0.037) END) AS collateral_value
    FROM (
        SELECT 
            temp_hold1.*,
            CASE 
                WHEN account_status = 3 OR (consecutive_months_in_arrears >= 3 AND ROUND(arrears_balance_ratio_cust * 100.0, 1) >= 1.0) THEN 100
                WHEN annualised_ff = 100 THEN 100
	            WHEN pd_pit < 0.01 THEN 0.00
                WHEN pd_pit <= 0.04 THEN 0.03
                WHEN pd_pit <= 0.09 THEN 0.07
                WHEN pd_pit <= 0.15 THEN 0.13
                WHEN pd_pit <= 0.23 THEN 0.19
                WHEN pd_pit <= 0.38 THEN 0.30
                WHEN pd_pit <= 0.73 THEN 0.49
                WHEN pd_pit <= 1.42 THEN 1.10
                WHEN pd_pit <= 2.25 THEN 1.85
                WHEN pd_pit <= 3.21 THEN 2.75
                WHEN pd_pit <= 4.29 THEN 3.75
                WHEN pd_pit <= 5.61 THEN 4.91
                WHEN pd_pit <= 11.18 THEN 6.43
                WHEN pd_pit <= 27.89 THEN 19.45
                WHEN pd_pit <= 46.00 THEN 40
                WHEN pd_pit <= 60.86 THEN 52.92
                WHEN pd_pit > 60.86 AND pd_pit <= 99.99 THEN 70
            END AS pd_pit_mastered,
            
            CASE 
                WHEN account_status = 3 OR (consecutive_months_in_arrears >= 3 AND ROUND(arrears_balance_ratio_cust * 100.0, 1) >= 1.0) THEN 100
                WHEN annualised_ff = 100 THEN 100
	            WHEN pd_pit_neu_scen < 0.01 THEN 0.00
                WHEN pd_pit_neu_scen <= 0.04 THEN 0.03
                WHEN pd_pit_neu_scen <= 0.09 THEN 0.07
                WHEN pd_pit_neu_scen <= 0.15 THEN 0.13
                WHEN pd_pit_neu_scen <= 0.23 THEN 0.19
                WHEN pd_pit_neu_scen <= 0.38 THEN 0.30
                WHEN pd_pit_neu_scen <= 0.73 THEN 0.49
                WHEN pd_pit_neu_scen <= 1.42 THEN 1.10
                WHEN pd_pit_neu_scen <= 2.25 THEN 1.85
                WHEN pd_pit_neu_scen <= 3.21 THEN 2.75
                WHEN pd_pit_neu_scen <= 4.29 THEN 3.75
                WHEN pd_pit_neu_scen <= 5.61 THEN 4.91
                WHEN pd_pit_neu_scen <= 11.18 THEN 6.43
                WHEN pd_pit_neu_scen <= 27.89 THEN 19.45
                WHEN pd_pit_neu_scen <= 46.00 THEN 40
                WHEN pd_pit_neu_scen <= 60.86 THEN 52.92
                WHEN pd_pit_neu_scen > 60.86 AND pd_pit <= 99.99 THEN 70
            END AS pd_pit_mastered_neu_scen,
            
            CASE 
	            WHEN account_status = 3 OR (consecutive_months_in_arrears >= 3 AND ROUND(arrears_balance_ratio_cust * 100.0, 1) >= 1.0) THEN 100
                WHEN annualised_ff = 100 THEN 100
                WHEN pd_pit_up_scen < 0.01 THEN 0.00
                WHEN pd_pit_up_scen <= 0.04 THEN 0.03
                WHEN pd_pit_up_scen <= 0.09 THEN 0.07
                WHEN pd_pit_up_scen <= 0.15 THEN 0.13
                WHEN pd_pit_up_scen <= 0.23 THEN 0.19
                WHEN pd_pit_up_scen <= 0.38 THEN 0.30
                WHEN pd_pit_up_scen <= 0.73 THEN 0.49
                WHEN pd_pit_up_scen <= 1.42 THEN 1.10
                WHEN pd_pit_up_scen <= 2.25 THEN 1.85
                WHEN pd_pit_up_scen <= 3.21 THEN 2.75
                WHEN pd_pit_up_scen <= 4.29 THEN 3.75
                WHEN pd_pit_up_scen <= 5.61 THEN 4.91
                WHEN pd_pit_up_scen <= 11.18 THEN 6.43
                WHEN pd_pit_up_scen <= 27.89 THEN 19.45
                WHEN pd_pit_up_scen <= 46.00 THEN 40
                WHEN pd_pit_up_scen <= 60.86 THEN 52.92
                WHEN pd_pit_up_scen > 60.86 AND pd_pit <= 99.99 THEN 70
            END AS pd_pit_mastered_up_scen,
            
            CASE 
                WHEN account_status = 3 OR (consecutive_months_in_arrears >= 3 AND ROUND(arrears_balance_ratio_cust * 100.0, 1) >= 1.0) THEN 100
                WHEN annualised_ff = 100 THEN 100
	            WHEN pd_pit_down_scen < 0.01 THEN 0.00
                WHEN pd_pit_down_scen <= 0.04 THEN 0.03
                WHEN pd_pit_down_scen <= 0.09 THEN 0.07
                WHEN pd_pit_down_scen <= 0.15 THEN 0.13
                WHEN pd_pit_down_scen <= 0.23 THEN 0.19
                WHEN pd_pit_down_scen <= 0.38 THEN 0.30
                WHEN pd_pit_down_scen <= 0.73 THEN 0.49
                WHEN pd_pit_down_scen <= 1.42 THEN 1.10
                WHEN pd_pit_down_scen <= 2.25 THEN 1.85
                WHEN pd_pit_down_scen <= 3.21 THEN 2.75
                WHEN pd_pit_down_scen <= 4.29 THEN 3.75
                WHEN pd_pit_down_scen <= 5.61 THEN 4.91
                WHEN pd_pit_down_scen <= 11.18 THEN 6.43
                WHEN pd_pit_down_scen <= 27.89 THEN 19.45
                WHEN pd_pit_down_scen <= 46.00 THEN 40
                WHEN pd_pit_down_scen <= 60.86 THEN 52.92
                WHEN pd_pit_down_scen > 60.86 AND pd_pit <= 99.99 THEN 70
            END AS pd_pit_mastered_down_scen
        FROM pd_pit_scenario_weighted AS temp_hold1 
    ) AS temp_hold2
),

collateral_adjustement AS (
    SELECT 
        temp13.*,
        indexed_vlaue_scalar_down_scen * collateral_value AS adjusted_collateral_value_down_scen,
        indexed_vlaue_scalar_neu_scen * collateral_value AS adjusted_collateral_value_neu_scen,
        indexed_vlaue_scalar_up_scen * collateral_value AS adjusted_collateral_value_up_scen
    FROM pd_pit_to_master_scale AS temp13
),

foreclosure_value_calculation AS (
    SELECT 
        temp14.*,
        GREATEST(guaranteed_foreclosure_value, adjusted_collateral_value_down_scen * (1 - forcl_discount - forcl_variable_cost)) AS fitch_foreclosure_value_down_scen,
        GREATEST(guaranteed_foreclosure_value, adjusted_collateral_value_neu_scen * (1 - forcl_discount - forcl_variable_cost)) AS fitch_foreclosure_value_neu_scen,
        GREATEST(guaranteed_foreclosure_value, adjusted_collateral_value_up_scen * (1 - forcl_discount - forcl_variable_cost)) AS fitch_foreclosure_value_up_scen
    FROM collateral_adjustement AS temp14
),

lgd_calculation AS (
    SELECT 
        temp16.*,
        CASE
            WHEN loan_term <= 30 THEN 0
            ELSE GREATEST(5, lgd_pit_down_scen) 
        END AS lgd_down_scen,
        CASE
            WHEN loan_term <= 30 THEN 0
            ELSE GREATEST(5, lgd_pit_neu_scen) 
        END AS lgd_neu_scen,
        CASE
            WHEN loan_term <= 30 THEN 0
            ELSE GREATEST(5, lgd_pit_up_scen) 
        END AS lgd_up_scen	 
    FROM (
        SELECT 
            temp15.*,
            CASE 
                WHEN loan_term <= 30 OR current_balance = 0 THEN 0
                ELSE 100 * (1 - cure_rate) * GREATEST(0, 1 - (fitch_foreclosure_value_down_scen / current_balance))
            END AS lgd_pit_down_scen,
            CASE 
                WHEN loan_term <= 30 OR current_balance = 0 THEN 0
                ELSE 100 * (1 - cure_rate) * GREATEST(0, 1 - (fitch_foreclosure_value_neu_scen / current_balance))
            END AS lgd_pit_neu_scen,
            CASE 
                WHEN loan_term <= 30 OR current_balance = 0 THEN 0
                ELSE 100 * (1 - cure_rate) * GREATEST(0, 1 - (fitch_foreclosure_value_up_scen / current_balance))
            END AS lgd_pit_up_scen
        FROM foreclosure_value_calculation AS temp15
    ) temp16
),

ecl_calculation AS (
    SELECT 
        *,
        (lgd_down_scen * 0.0225) + (lgd_neu_scen * 0.955) + (lgd_up_scen * 0.0225) AS lgd_weighted,
        (pd_pit_mastered_down_scen / 100) * (lgd_down_scen / 100) * current_balance AS ecl_down_scen,
        (pd_pit_mastered_neu_scen / 100) * (lgd_neu_scen / 100) * current_balance AS ecl_neu_scen,
        (pd_pit_mastered_up_scen / 100) * (lgd_up_scen / 100) * current_balance AS ecl_up_scen
    FROM lgd_calculation
),

final_tbl AS (
    SELECT 
        temp17.*,
        (ecl_down_scen * 0.0225) + (ecl_neu_scen * 0.955) + (ecl_up_scen * 0.0225) AS expected_loss_1year,
        (1 - POWER((1 - 0.003), LEAST(7, GREATEST(0, remaining_term)))) * original_balance AS performance_trigger,
        province_code,
        pronvince_name,
        GETDATE() AS etl_updated, 
        'alfred_teye'::text AS created_by
    FROM ecl_calculation AS temp17
    LEFT JOIN credit_risk_playground.stg_mrt_fitch_location_codes AS geo_code
        ON temp17.geographic_region_list = geo_code.geographical_code 
)

SELECT 
    pool_cut_off_date::DATE,
    borrower_identifier::VARCHAR,
    loan_identifier::VARCHAR,
    segment::VARCHAR,
    primary_income::FLOAT,
    secondary_income::FLOAT,
    total_income::FLOAT,
    borrowers_employment_status::INTEGER,
    loan_origination_date::DATE,
    date_of_loan_maturity::DATE,
    interest_revision_date::DATE,
    loan_term::INTEGER,
    purpose::VARCHAR,
    original_balance::FLOAT,
    current_balance::FLOAT,
    undrawn_loanpart::FLOAT,
    payment_type::SMALLINT,
    payment_due::FLOAT,
    debt_to_income::FLOAT,
    current_interest_rate::FLOAT,
    interest_rate_reset_interval::INTEGER,
    geographic_region_list::VARCHAR,
    original_loan_to_value::FLOAT,
    valuation_amount::FLOAT,
    current_loan_to_value::FLOAT,
    current_valuation_amount::FLOAT,
    property_value_at_time_of_latest_loan_advance::FLOAT,
    indexed_foreclosure_value::FLOAT,
    guaranteed_foreclosure_value::FLOAT,
    fitch_dti::FLOAT AS debt_service_coverage_ratio,
    account_status::SMALLINT,
    number_months_in_arrears::INTEGER,
    first_date_in_arrears::DATE,
    last_arrears_info_date::DATE,
    arrears_balance::FLOAT,   
    consecutive_months_in_arrears::INT,
    customer_level_original_balance::FLOAT,
    customer_level_current_balance::FLOAT,
    total_collateral_value::FLOAT,
    current_bridge_exposure::FLOAT,
    arrears_balance_ratio_cust::FLOAT,
    current_debt_to_income_ratio::FLOAT,
    current_debt_to_income_ratio_excl_bridge::FLOAT,
    rwa::FLOAT,
    months_to_revision_date::INT,
    remaining_term::INT,
    next_month_interest_payment::FLOAT,
    one_month_paydown::FLOAT,
    prev_month_interest_payment::FLOAT,
    monthly_redemption::FLOAT,
    total_monthly_income::FLOAT,
    cust_level_prev_month_interest_payment::FLOAT,
    cust_level_monthly_redemption::FLOAT,
    total_monthly_debt_service::FLOAT,
    fitch_dti::FLOAT, 
    fitch_ltv_class::INTEGER,
    fitch_term_class::INTEGER,
    fitch_dti_class::INTEGER,
    fitch_oltv_class::VARCHAR,
    fitch_cltv_class::VARCHAR,
    fitch_remaining_term_class::VARCHAR,
    fitch_oltv_term_class::VARCHAR,
    fitch_cltv_term_class::VARCHAR,
    baseline_ff::FLOAT,
    io_adjustment::FLOAT, 
    income_adjustment::FLOAT, 
    ff_floor::FLOAT,
    final_baseline_ff::FLOAT,
    final_io_adjustment::FLOAT,
    final_ff_floor::FLOAT, 
    adjusted_fitch_base_ff::FLOAT, 
    annualised_ff::FLOAT,
    forcl_discount::FLOAT,
    forcl_variable_cost::FLOAT,
    cure_rate::FLOAT,
    pd_factor_down_scen::FLOAT,
    pd_factor_neu_scen::FLOAT,
    pd_factor_up_scen::FLOAT,
    indexed_vlaue_scalar_down_scen::FLOAT,
    indexed_vlaue_scalar_neu_scen::FLOAT,
    indexed_vlaue_scalar_up_scen::FLOAT,
    pd_ttc::FLOAT,
    pd_pit_down_scen::FLOAT,
    pd_pit_neu_scen::FLOAT,
    pd_pit_up_scen::FLOAT,
    pd_pit::FLOAT,
    pd_pit_mastered::FLOAT, 
    pd_pit_mastered_neu_scen::FLOAT,
    pd_pit_mastered_up_scen::FLOAT,
    pd_pit_mastered_down_scen::FLOAT,
    pd_pit_class::INTEGER,
    collateral_value::FLOAT,
    adjusted_collateral_value_down_scen::FLOAT,
    adjusted_collateral_value_neu_scen::FLOAT,
    adjusted_collateral_value_up_scen::FLOAT,
    fitch_foreclosure_value_down_scen::FLOAT,
    fitch_foreclosure_value_neu_scen::FLOAT,
    fitch_foreclosure_value_up_scen::FLOAT,
    lgd_pit_down_scen::FLOAT,
    lgd_pit_neu_scen::FLOAT,
    lgd_pit_up_scen::FLOAT,
    lgd_down_scen::FLOAT,
    lgd_neu_scen::FLOAT,
    lgd_up_scen::FLOAT,
    lgd_weighted::FLOAT,
    ecl_down_scen::FLOAT,
    ecl_neu_scen::FLOAT,
    ecl_up_scen::FLOAT,
    expected_loss_1year::FLOAT,
    performance_trigger::FLOAT,
    province_code::INT,
    pronvince_name::VARCHAR,
    GETDATE() AS etl_updated,
    'alfred_teye'::text AS created_by
FROM final_tbl;


SELECT itemno, pd, stage, ifrs_stage_reason  FROM credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3_Nov26
WHERE calc_date = '2026-08-31'
AND stage = 3
GROUP BY 1,2,3,4

select distinct borrower_identifier FROM credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw
 WHERE pool_cut_off_date = '2026-08-31'
 and account_status = 3

select pool_cut_off_date, borrower_identifier, loan_identifier, current_balance, account_status, arrears_balance, arrears_balance_ratio,
number_months_in_arrears, consecutive_months_in_arrears 
from credit_risk_playground.stg_mrt_neo_credit_risk_calculations_with_scenarios_Nov26
where borrower_identifier in (
'5446136',
'5470102',
'5476850',
'5480026',
'5485708',
'5580361',
'5597770',
'5622437',
'5638173',
'5665490',
'5700774'
)
order by 2,1,3

select * from credit_risk_playground.stg_mrt_neo_credit_risk_calculations_with_scenarios_Nov26
where borrower_identifier in ('5700774', '5580361')
order by borrower_identifier, pool_cut_off_date 

select * from credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios_Nov26
where borrower_identifier in ('5700774', '5580361')
order by borrower_identifier, reporting_date 


 
 
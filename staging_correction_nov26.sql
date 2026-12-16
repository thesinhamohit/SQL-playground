-- Correction of account_balance on customer level instead of loan level


DROP TABLE IF EXISTS credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3_Nov26;

CREATE TABLE credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3_Nov26 AS
SELECT 
    v3.*,
    CASE 
        WHEN c.account_status::VARCHAR = '3' 
          OR (
              c.consecutive_months_in_arrears >= 3 
              AND ROUND(100.0 * (a.arrears_balance_customer_level / NULLIF(a.customer_level_current_balance, 0)), 1) >= 1
          ) 
        THEN '3'
        ELSE v3.stage::VARCHAR
    END::VARCHAR(255) AS correct_stage
    
FROM credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3 v3

LEFT JOIN credit_risk_playground.stg_mrt_neo_credit_risk_calculations_with_scenarios c
    ON v3.instrument_id = c.loan_identifier
   AND v3.reportdate::DATE = c.pool_cut_off_date::DATE

LEFT JOIN credit_risk_playground.stg_mrt_neo_arrears_list a
    ON v3.instrument_id = a.loan_identifier
   AND v3.reportdate::DATE = a.pool_cut_off_date::DATE

WHERE v3.reportdate <= '2026-09-30';



select * from credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3_Nov26 limit 100;


select pool_cut_off_date from credit_risk_playground.stg_mrt_neo_credit_risk_calculations
order by 1

/*
DELETE FROM credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios
WHERE reporting_date = '2026-09-30';


DELETE FROM credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3 
WHERE ReportDate = '2026-10-31';
*/

select * from credit_risk_playground.stg_mrt_ifrs9_ecl_reporting_with_scenarios
where reportdate = '2026-09-30'
order by 1,2,3
limit 100;

ALTER TABLE credit_risk_playground.stg_mrt_rabobank_arrears_list 
ADD COLUMN arrears_balance_ratio_cust VARCHAR(255);

select * from credit_risk_playground.stg_mrt_neo_arrears_list limit 100;


select reportdate, count(*) as vol 
from credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3
group by 1
order by 1

select reporting_date, count(*) as vol 
from credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios
group by 1
order by 1


SELECT * FROM credit_risk_playground.mrt_insurance_flag

select * FROM credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3
WHERE reportdate = '2026-10-31';


select 
    reportdate,
	calc_date,
	stage,
	case when instrument_id like '%-%' then 'Vista' else 'Neo' end as bus_line,
	count(distinct itemno) as users,
	round(sum(ead*pd)/sum(ead),4) as pd,
	round(sum(ead*lgd)/sum(ead),4) as lgd,
	round(sum(ead)) as ead,
    round(sum(ecl)) as ecl
from credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3
where 1=1
and reportdate in ('2026-07-31', '2026-06-30', '2026-08-31', '2026-09-30',  '2026-10-31') 
group by 1,2,3,4
order by 1,2,3,4;

select reportdate, instrument_id, pd, lgd, ead, ecl from credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3 
where reportdate in ('2026-10-31', '2026-09-30')
and stage = 2
order by instrument_id, reportdate
limit 100;

WITH pd_comparison AS (
    SELECT 
        reportdate, 
        instrument_id, 
        pd, 
        lgd, 
        ead, 
        ecl,
        -- Grab the Oct and Sept PDs and broadcast them to both rows for each instrument
        MAX(CASE WHEN reportdate = '2026-10-31' THEN pd END) OVER (PARTITION BY instrument_id) AS oct_pd,
        MAX(CASE WHEN reportdate = '2026-09-30' THEN pd END) OVER (PARTITION BY instrument_id) AS sept_pd
    FROM credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3 
    WHERE reportdate IN ('2026-09-30', '2026-10-31')
      AND stage = 2
)
SELECT 
    reportdate, 
    instrument_id, 
    pd, 
    lgd, 
    ead, 
    ecl
FROM pd_comparison
WHERE oct_pd > sept_pd  -- Only keep pairs where the Oct value was higher
ORDER BY instrument_id, reportdate
LIMIT 100;




    SELECT DISTINCT itemno
    FROM credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3
    WHERE stage = 3
    AND reportdate = '2026-10-31'
    
    
        SELECT reporting_date, borrower_identifier, loan_identifier, current_balance, 
        arrears_balance, number_months_in_arrears, account_status, one_year_pd
    FROM credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios
    WHERE 1=1
--    and itemno = '5665490'
    and left(loan_identifier, 7) = '2195354'
--    AND reportdate = '2026-10-31'
    
    SELECT 
    ecl.reporting_date, 
    ecl.borrower_identifier, 
    ecl.loan_identifier, 
    ecl.current_balance, 
    ecl.arrears_balance, 
    ecl.number_months_in_arrears, 
    ecl.account_status, 
    ecl.one_year_pd,
    ecl.ifrs_stage,
    ecl.ifrs_stage_reason,
    crc.consecutive_months_in_arrears,
    crc.arrears_balance_ratio
FROM credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios ecl
LEFT JOIN credit_risk_playground.stg_mrt_neo_credit_risk_calculations_with_scenarios crc
  ON ecl.reporting_date = crc.pool_cut_off_date 
 AND ecl.loan_identifier = crc.loan_identifier
WHERE LEFT(ecl.loan_identifier, 7) = '2195354'
order by 1,2,3;




credit_risk_playground.stg_mrt_neo_credit_risk_calculations_with_scenario
    
    
 select pool_cut_off_date, borrower_identifier, loan_identifier, current_balance, arrears_balance, (arrears_balance/current_balance) as arrears_ratio,
 number_months_in_arrears, account_status 
 from credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw
 WHERE 1=1
-- pool_cut_off_date = '2026-09-30'
-- and borrower_identifier = '5665490'
 and left(loan_identifier, 7) = '2205276'
 order by pool_cut_off_date
 
  select pool_cut_off_date, left(loan_identifier, 7),  number_months_in_arrears, account_status, SUM(arrears_balance) / NULLIF(SUM(current_balance), 0) AS arrears_ratio
 from credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw
 WHERE 1=1
-- pool_cut_off_date = '2026-09-30'
-- and borrower_identifier = '5665490'
 and left(loan_identifier, 7) IN ('2205276', '2208061', '2195354', '2285533', '2209368', '2211716', '2267969', '2274273', '2171415')
 group by 2,1,3,4
 order by 2,1,3,4
 
 select * from credit_risk_playground.stg_mrt_neo_credit_risk_calculations_with_scenarios limit 100;

 
WITH aggregated_status_3 AS (
    SELECT 
        pool_cut_off_date,
        LEFT(loan_identifier, 7) AS base_loan_number,
        account_status,
        number_months_in_arrears, 
        SUM(arrears_balance) AS total_arrears,
        SUM(current_balance) AS total_current_balance,
        SUM(arrears_balance) / NULLIF(SUM(current_balance), 0) AS arrears_ratio
    FROM credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw
    WHERE account_status::VARCHAR = '3'
    GROUP BY 
        pool_cut_off_date,
        LEFT(loan_identifier, 7),
        account_status,
        number_months_in_arrears
),
first_appearance AS (
    SELECT 
        *,
        ROW_NUMBER() OVER (PARTITION BY base_loan_number ORDER BY pool_cut_off_date ASC) AS rn
    FROM aggregated_status_3
)
SELECT 
    pool_cut_off_date AS first_date_status_3,
    base_loan_number,
    account_status,
    number_months_in_arrears AS days_in_arrears,
    total_arrears,
    total_current_balance,
    ROUND(arrears_ratio, 4) AS arrears_ratio
FROM first_appearance
WHERE rn = 1
ORDER BY first_date_status_3 DESC
LIMIT 20;


SELECT LEFT(loan_identifier, 7) AS nr_lnng, property_identifier AS vlgnr_ondrpnd, account_status,
sum(valuation_amount) AS orig_val, sum(current_valuation_amount) AS curr_val_amt
FROM credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw
WHERE pool_cut_off_date = '2026-09-30'
and LEFT(loan_identifier, 7) = '2170560'
--and account_status <> '4'
--and current_balance <> 0
GROUP BY 1,2,3
ORDER BY 1,2,3

select loan_identifier_number, account_status, substring(etl_source_file, 38, 3) as pool_iden,
number_months_in_arrears, arrears_balance, current_balance, (arrears_balance::NUMERIC/current_balance::NUMERIC) as arrear_bal_ratio
from residential_real_estate_loan_nl
where substring(etl_source_file, 42, 7)::text = '2026_08'
and loan_identifier_number = '2205276'




WITH report_date AS (
    SELECT '2026-08-31'::DATE AS calc_date
),
insurance_status AS (
    SELECT 
        nr_pers, 
        provided, 
        ROW_NUMBER() OVER(PARTITION BY nr_pers ORDER BY as_of_date DESC) AS rn
    FROM credit_risk_playground.mrt_insurance_flag
    WHERE ss_date::DATE = (
        SELECT LAST_DAY(DATEADD('month', -1, calc_date))::DATE 
        FROM report_date
    )
),
base_data AS (
    SELECT 
        calc_date, 
        itemno, 
        stage, 
        ifrs_stage_reason
    FROM credit_risk_playground.stg_mrt_ifrs9_ecl_regreporting_v3_Sept26
    WHERE calc_date = '2026-08-31'
      AND itemno IN ('5415245', '5455454', '5455549', '5461594', '5481195', '5483320', '5495457', '5510006', '5564345', '5573582', '5582922', '5514500', '5595972', '5776879', '5610528', '5612065', '5617637', '5633584', '5684660', '5690816', '5713089')
    GROUP BY 
        1, 2, 3, 4
)
SELECT 
    b.calc_date,
    b.itemno,
    b.stage,
    b.ifrs_stage_reason,
    i.provided
FROM base_data b
LEFT JOIN insurance_status i 
    ON b.itemno = i.nr_pers 
    AND i.rn = 1;


WITH report_date AS (
    SELECT '2026-10-31'::DATE AS calc_date
),
insurance_status AS (
    SELECT 
        nr_pers, 
        provided, 
        ROW_NUMBER() OVER(PARTITION BY nr_pers ORDER BY as_of_date DESC) AS rn
    FROM credit_risk_playground.mrt_insurance_flag
    WHERE ss_date::DATE = (
        SELECT LAST_DAY(DATEADD('month', -1, calc_date))::DATE 
        FROM report_date
    )
),
base_data AS (
    SELECT 
        calc_date, 
        itemno, 
        stage, 
        ifrs_stage_reason
    FROM credit_risk_playground.stg_mrt_ifrs9_ecl_regreporting_v3
    WHERE calc_date = '2026-10-31'
      AND itemno IN (
    '5395047',
    '5418421',
    '5421740',
    '5473932',
    '5551819',
    '5583624',
    '5593803',
    '5615302',
    '5627095',
    '5642225',
    '5663778',
    '5668282',
    '5689038',
    '5690796',
    '5693309'
)
      GROUP BY 
        1, 2, 3, 4
)
SELECT 
    b.calc_date,
    b.itemno,
    b.stage,
    b.ifrs_stage_reason,
    i.provided
FROM base_data b
LEFT JOIN insurance_status i 
    ON b.itemno = i.nr_pers 
    AND i.rn = 1;


WITH report_date AS (
    SELECT '2026-09-30'::DATE AS reporting_date
),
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
)
SELECT * 
FROM insurance_status;

select * from credit_risk_playground.mrt_insurance_flag


select * FROM credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw
WHERE pool_cut_off_date = '2026-08-31'
and borrower_identifier in ('5455549', '5776879', '5713089')


WITH safe_numbers AS (
    SELECT 
        CASE WHEN primary_income::VARCHAR ~ '^[-+]?[0-9]*\.?[0-9]+$' THEN primary_income::NUMERIC ELSE 0 END AS primary_inc,
        CASE WHEN secondary_income::VARCHAR ~ '^[-+]?[0-9]*\.?[0-9]+$' THEN secondary_income::NUMERIC ELSE 0 END AS secondary_inc,
        CASE WHEN original_loan_to_value::VARCHAR ~ '^[-+]?[0-9]*\.?[0-9]+$' THEN original_loan_to_value::NUMERIC ELSE 0 END AS ltv
    FROM credit_risk_playground.stg_mrt_neo_esme_raw
    WHERE pool_cut_off_date::DATE > '2026-01-31'
),
distributions AS (
    -- Primary Income Distribution
    SELECT 
        'primary_income' AS column_name,
        CASE 
            WHEN primary_inc = 0 THEN '00. 0 (or ND code)'
            WHEN primary_inc < 30000 THEN '01. < 30k'
            WHEN primary_inc < 60000 THEN '02. 30k - 60k'
            WHEN primary_inc < 90000 THEN '03. 60k - 90k'
            WHEN primary_inc < 120000 THEN '04. 90k - 120k'
            ELSE '05. 120k+' 
        END AS bucket,
        COUNT(*) AS volume
    FROM safe_numbers
    GROUP BY 1, 2

    UNION ALL

    -- Secondary Income Distribution
    SELECT 
        'secondary_income' AS column_name,
        CASE 
            WHEN secondary_inc = 0 THEN '00. 0 (or ND code)'
            WHEN secondary_inc < 30000 THEN '01. < 30k'
            WHEN secondary_inc < 60000 THEN '02. 30k - 60k'
            WHEN secondary_inc < 90000 THEN '03. 60k - 90k'
            WHEN secondary_inc < 120000 THEN '04. 90k - 120k'
            ELSE '05. 120k+' 
        END AS bucket,
        COUNT(*) AS volume
    FROM safe_numbers
    GROUP BY 1, 2

    UNION ALL

    -- Original Loan to Value Distribution
    SELECT 
        'original_loan_to_value' AS column_name,
        CASE 
            WHEN ltv = 0 THEN '00. 0.0 (or ND code)'
            WHEN ltv <= 50 THEN '01. 0.0 - 0.5'
            WHEN ltv <= 70 THEN '02. 0.5 - 0.7'
            WHEN ltv <= 80 THEN '03. 0.7 - 0.8'
            WHEN ltv <= 90 THEN '04. 0.8 - 0.9'
            WHEN ltv <= 100 THEN '05. 0.9 - 1.0'
            WHEN ltv <= 10 THEN '06. 1.0 - 1.1'
            ELSE '07. > 1.1' 
        END AS bucket,
        COUNT(*) AS volume
    FROM safe_numbers
    GROUP BY 1, 2
)
SELECT 
    column_name, 
    bucket, 
    volume
FROM distributions
ORDER BY 
    column_name, 
    bucket ASC;
    
    
    
    select phase, reporting_date  from public.early_warning_arrear 
    order by reporting_date desc
    limit 100;
    
    SELECT distinct(itemno) FROM  credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3
    WHERE reportdate = '2026-10-31'
    AND stage = 3
    
    
    
    
    
    



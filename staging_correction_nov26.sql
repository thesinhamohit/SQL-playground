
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
DELETE FROM credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3__
WHERE reportdate = '2026-10-31';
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
	count(distinct itemno) as users,
	round(sum(ead*pd)/sum(ead),4) as pd,
	round(sum(ead*lgd)/sum(ead),4) as lgd,
	round(sum(ead)) as ead,
    round(sum(ecl)) as ecl
from credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3
where 1=1
and reportdate in ('2026-07-31', '2026-06-30', '2026-08-31', '2026-09-30',  '2026-10-31') 
group by 1,2,3
order by 1,2,3;




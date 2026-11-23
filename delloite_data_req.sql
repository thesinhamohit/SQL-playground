    
 SELECT loan_identifier, current_balance, deposit_amount
 FROM credit_risk_playground.stg_mrt_neo_esme_raw
 WHERE pool_cut_off_date = '2026-09-30'
 AND current_balance < 0
 order by current_balance::NUMERIC asc
 
 
    
    
    
 SELECT loan_identifier, current_balance, retained_amount, (current_balance+retained_amount) as total
 FROM credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw
 WHERE pool_cut_off_date = '2026-09-30'
 AND current_balance < 0
 order by current_balance ASC

 select original_balance, pool_identifier, pool_additional_date, current_balance, deposit_amount, loan_origination_date  from credit_risk_playground.stg_mrt_neo_esme_raw
 WHERE pool_cut_off_date = '2026-09-30'
 and loan_identifier_number = 2264423
 
     SELECT nr_lnng, nr_lnngdl, dtm_ing_lnngdl, dtm_eind_lnngdl, lptd_lnngdl, bedr_hfdsm_lnngdl, kd_aflswze_oms, aantl_mnd_rntevst, kd_gar, etl_updated
    FROM bo_loan_management_loan_part 
    WHERE etl_updated::DATE = '2026-09-30'
    and nr_lnng = 2290725
    
    
        SELECT nr_lnng, SUM(bedr_dept) AS bedr_dept
    FROM bo_construction_deposit_available_credit 
    WHERE etl_updated::DATE = '2026-09-30'
    and nr_lnng = 2264423
    GROUP BY nr_lnng
    
    
    select loan_identifier_number, current_balance, account_status   from residential_real_estate_loan_nl
    where SUBSTRING(etl_source_file, 42, 7) = '2026_09'
    and current_balance < 0
    order by current_balance::NUMERIC asc
    
    
        select 
        SUBSTRING(etl_source_file, 42, 7) as pool_date,
        loan_identifier_number, 
        loan_identifier, 
        borrower_identifier,
        current_balance 
--        original_balance, 
--        purpose, 
--        loan_origination_date, 
--        deposit_amount, 
--        account_status   
        from residential_real_estate_loan_nl
    where SUBSTRING(etl_source_file, 42, 7) = '2026_09'
    and current_balance < 0
--    and loan_identifier_number = 2275471
    order by current_balance::NUMERIC asc
    
 select * from credit_risk_playground.stg_mrt_rabobank_raw_temp limit 100;
    
SELECT 
    a.*, 
    COALESCE(b.current_balance::DECIMAL, c.current_balance::DECIMAL) AS current_bal_raw, 
    COALESCE(b.pool_identifier, c.pool_identifier) AS pool_identifier
FROM credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3 a
LEFT JOIN credit_risk_playground.stg_mrt_neo_esme_raw b
    ON a.instrument_id = b.loan_identifier
    AND b.pool_cut_off_date = '2026-06-30'
LEFT JOIN credit_risk_playground.stg_mrt_rabobank_raw_temp c
    ON a.instrument_id = c.loan_identifier
    AND c.pool_cut_off_date = '2026-06-30'
WHERE a.reportdate = '2026-07-31';


SELECT * FROM credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3
    WHERE reportdate = '2026-09-30'
    and itemno = '5446136'
--    and instrument_id LIKE '2274273%'
    
SELECT itemno as borrower_identifier, instrument_id as loan_identifier, LEFT(instrument_id, 7) as loan_number,
on_balance_ead as current_balance, pd
FROM credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3
    WHERE reportdate = '2026-09-30'
    and itemno = '5446136'
    
select pool_cut_off_date, borrower_identifier, loan_identifier, current_balance, arrears_balance, number_months_in_arrears, account_status 
from credit_risk_playground.stg_mrt_neo_esme_raw
where borrower_identifier = '5446136'
and pool_cut_off_date > '2025-05-31'
order by pool_cut_off_date desc

SELECT 
    r.pool_cut_off_date,
    r.borrower_identifier,
    r.loan_identifier,
    LEFT(r.loan_identifier, 7) AS loan_number,
    r.current_balance AS current_balance,
    r.arrears_balance,
--    r.number_months_in_arrears,
    r.account_status,
    c.consecutive_months_in_arrears,
    c.arrears_balance_ratio,
    v3.pd,
    v3.stage
FROM credit_risk_playground.stg_mrt_neo_esme_raw r
LEFT JOIN credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3 v3
    ON v3.itemno = r.borrower_identifier
    AND v3.instrument_id = r.loan_identifier
    AND r.pool_cut_off_date::DATE = v3.calc_date::DATE
LEFT JOIN credit_risk_playground.stg_mrt_neo_credit_risk_calculations_with_scenarios c
    ON c.borrower_identifier = r.borrower_identifier
    AND c.loan_identifier = r.loan_identifier
    AND c.pool_cut_off_date::DATE = r.pool_cut_off_date::DATE
WHERE r.pool_cut_off_date > '2026-01-31'
  AND r.pool_cut_off_date < '2026-09-30'
  AND r.borrower_identifier = '5446136'
ORDER BY 
    r.pool_cut_off_date, 
    r.loan_identifier;
    
    
SELECT 
    COUNT(DISTINCT borrower_identifier) 
FROM credit_risk_playground.stg_mrt_neo_arrears_list
WHERE pool_cut_off_date::DATE >= ('2026-09-30'::DATE - INTERVAL '3 years')
  AND pool_cut_off_date::DATE <= '2026-09-30'::DATE
  AND LOWER(months_in_arrears::VARCHAR) LIKE '%default%';
    
    
    select * from credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3
    where reportdate = '2026-09-30'
    and itemno in (
--    '9000901545',
--	'9000818802',
--	'9000811728',
--	'9001105863'
	'5476850'
    )
    
    select * from credit_risk_playground.stg_mrt_neo_esme_raw
    where pool_cut_off_date = '2026-08-31'
    and borrower_identifier in ('5446136', '5476850')
    
    
    select borrower_identifier, loan_identifier, loan_origination_date, original_balance
    from credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw
    where pool_cut_off_date = '2026-08-31'
    and loan_origination_date::DATE >= '01-01-2026'::DATE;
    
    
    WITH combined_data AS (
    SELECT 
    	'Vista' AS business_line,
        pool_cut_off_date,
        pool_identifier,
        loan_identifier,
		current_balance_adj as current_balance
    FROM credit_risk_playground.stg_mrt_rabobank_raw_temp
    
    UNION ALL
    
    SELECT 
    	'Neo' AS business_line,
        pool_cut_off_date,
        pool_identifier,
        loan_identifier,
        current_balance
    FROM credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw
)
SELECT 
	business_line,
    pool_cut_off_date, 
    pool_identifier,
    COUNT(DISTINCT loan_identifier) AS num_loan_parts, 
    SUM(current_balance) AS sum_curr_bal_adj
FROM combined_data
GROUP BY pool_cut_off_date, business_line, pool_identifier
ORDER BY pool_cut_off_date desc, business_line DESC;


select reportdate, calc_date, pool_identifier, instrument_id, user_id, business_line, current_balance, current_bal_raw, current_loan_to_value, currentrating 
from credit_risk_playground.stg_mrt_Mortgage_loan_tape_2026_07_31
    

WITH combined_data AS (
    SELECT 
        'Vista' AS business_line,
        r.pool_cut_off_date,
        r.pool_identifier,
        rc.borrower_identifier,
        r.loan_identifier,
        r.current_balance_adj AS current_balance,
        rc.current_loan_to_value,
        rc.pd_pit_class AS currentrating
    FROM credit_risk_playground.stg_mrt_rabobank_raw_temp r
    LEFT JOIN credit_risk_playground.stg_mrt_rabobank_credit_risk_calculations rc
        ON r.loan_identifier = rc.loan_identifier
        AND r.pool_cut_off_date = rc.pool_cut_off_date
    WHERE r.pool_cut_off_date = '2026-06-30'
    
    UNION ALL
    
    SELECT 
        'Neo' AS business_line,
        n.pool_cut_off_date,
        n.pool_identifier,
        nc.borrower_identifier,
        n.loan_identifier,
        n.current_balance,
        nc.current_loan_to_value,
        nc.pd_pit_class AS currentrating
    FROM credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw n
    LEFT JOIN credit_risk_playground.stg_mrt_neo_credit_risk_calculations nc
        ON n.loan_identifier = nc.loan_identifier
        AND n.pool_cut_off_date = nc.pool_cut_off_date
    WHERE n.pool_cut_off_date = '2026-06-30'
)
SELECT 
    business_line,
    pool_cut_off_date, 
    pool_identifier,
    borrower_identifier,
    loan_identifier,
    currentrating,
    current_loan_to_value,
    COUNT(DISTINCT loan_identifier) AS num_loan_parts, 
    SUM(current_balance) AS sum_curr_bal_adj
FROM combined_data
GROUP BY 
    pool_cut_off_date, 
    business_line, 
    pool_identifier,
    borrower_identifier,
    loan_identifier,
    currentrating,
    current_loan_to_value
ORDER BY 
    business_line DESC,
    pool_identifier,
    borrower_identifier,
    loan_identifier;
    
    
select reportdate, calc_date, instrument_id, user_id, business_line, country, repayment_type, 
loan_origination_date, maturitydate, total_committment, current_balance, current_interest_rate, 
interest_rate_reset_interval, months_to_revision_date, remaining_term, currentrating,
rating_date, loan_mananment_stage, forbearance_flag, pd, lgd, ecl
from credit_risk_playground.stg_mrt_Mortgage_loan_tape_2026_09_30
LIMIT 100;




with temp_tabl as (
SELECT DISTINCT
    LEFT(loan_identifier, 7) AS loan_number, 
--    RIGHT(loan_identifier, 1) as app_number,
    borrower_identifier, 
    property_identifier, 
    valuation_date, 
    current_valuation_date, 
    current_valuation_type, 
    original_valuation_type, 
    MIN(loan_origination_date) OVER (PARTITION BY borrower_identifier) AS first_loan_orig
FROM credit_risk_playground.stg_mrt_neo_esme_raw
WHERE current_valuation_type = 'FIEI'
  AND original_valuation_type = 'FIEI'
  AND current_valuation_date <> valuation_date 
  AND LEFT(current_valuation_date, 4) = '2026'
  AND account_status <> 'RDMD'
order by 8
),
max_etl_app AS (
    -- Step 1a: Determine max ETL timestamp for applications
    SELECT MAX(etl_updated) AS max_etl
    FROM mo_mortgage_application_and_offer_application
),
target_applications AS (
    -- Step 2: Extract latest application details filtered by date
    SELECT 
        loannumber_clean,
        application_date,
        applicationindexnumber,
        application_type
    FROM (
        SELECT 
            TRIM(a.loannumber::varchar) AS loannumber_clean,
            TRY_CAST(a.applicationdate AS DATE) AS application_date,
            a.applicationindexnumber,
            COALESCE(NULLIF(TRIM(a.oldofkaapplicationtype::varchar), ''), 'Unknown') AS application_type,
            ROW_NUMBER() OVER (
                PARTITION BY a.loannumber, a.applicationindexnumber 
                ORDER BY a.etl_updated DESC
            ) AS rn
        FROM mo_mortgage_application_and_offer_application a
        CROSS JOIN max_etl_app m
        WHERE a.etl_updated = m.max_etl
          AND TRY_CAST(a.applicationdate AS DATE) >= DATE '2023-01-01'
    )
    WHERE rn = 1
)
select a.*, b.application_date, b.application_type
from temp_tabl a
left join target_applications b
on a.loan_number = b.loannumber_clean and a.app_number = b.applicationindexnumber 
order by a.loan_number, a.app_number 



select loan_identifier, purpose, loan_origination_date, current_valuation_date, current_valuation_type
--borrower_identifier, property_identifier, valuation_date, current_valuation_date, current_valuation_type, original_valuation_type, 
FROM credit_risk_playground.stg_mrt_neo_esme_raw
where borrower_identifier in (
--'5395932',
--'5399525',
'5395047'
--'5418421'
)
group by 1,2,3,4,5
order by 1 desc
order by 3, 1 desc





select col.nr_lnng, val.*
from bo_collateral_loan_collateral col
left join bo_collaterals_collateral_valuation val on col.vlgnr_ondrpnd = val.vlgnr_ondrpnd 
where col.etl_updated = (select max(etl_updated) from bo_collateral_loan_collateral)
and col.nr_lnng = 2296830

select * from bo_collateral_loan_collateral
where nr_lnng = 2296830



--- > New loans


WITH max_etl_app AS (
    -- Step 1a: Determine max ETL timestamp for applications
    SELECT MAX(etl_updated) AS max_etl
    FROM mo_mortgage_application_and_offer_application
),

max_etl_lp AS (
    -- Step 1b: Determine max ETL timestamp for loan parts
    SELECT MAX(etl_updated) AS max_etl
    FROM mo_loan_application_in_process_loan_part
),

target_applications AS (
    -- Step 2: Extract latest application details filtered by date
    SELECT 
        loannumber_clean,
        application_date,
        applicationindexnumber,
        application_type
    FROM (
        SELECT 
            TRIM(a.loannumber::varchar) AS loannumber_clean,
            TRY_CAST(a.applicationdate AS DATE) AS application_date,
            a.applicationindexnumber,
            COALESCE(NULLIF(TRIM(a.oldofkaapplicationtype::varchar), ''), 'Unknown') AS application_type,
            ROW_NUMBER() OVER (
                PARTITION BY a.loannumber, a.applicationindexnumber 
                ORDER BY a.etl_updated DESC
            ) AS rn
        FROM mo_mortgage_application_and_offer_application a
        CROSS JOIN max_etl_app m
        WHERE a.etl_updated = m.max_etl
          AND TRY_CAST(a.applicationdate AS DATE) >= DATE '2026-07-01'
    )
    WHERE rn = 1
),

aggregated_loan_parts AS (
    -- Step 3: Aggregate loan parts by loannumber and index
    SELECT 
        TRIM(lp.loannumber::varchar) AS loannumber_clean,
        lp.applicationindexnumber,
        SUM(
            COALESCE(
                TRY_CAST(
                    REGEXP_REPLACE(REPLACE(lp.creditamount::varchar, ',', '.'), '[^0-9\.]', '') 
                    AS NUMERIC(18, 2)
                ), 
                0
            )
        ) AS total_creditamount
    FROM mo_loan_application_in_process_loan_part lp
    CROSS JOIN max_etl_lp m
    WHERE lp.etl_updated = m.max_etl
      AND LOWER(TRIM(COALESCE(lp.origin::varchar, ''))) != 'existing'
      AND TRY_CAST(lp.startdateloanpart AS DATE) >= DATE '2026-07-01' 
    GROUP BY 1, 2
),

existing_output as (
SELECT 
    app.loannumber_clean             AS nr_lnng,
    app.application_date             AS application_date,
    app.applicationindexnumber       AS application_index_number,
    app.application_type,
    COALESCE(lp.total_creditamount, 0) AS total_credit_amount
FROM target_applications app
INNER JOIN aggregated_loan_parts lp 
    ON app.loannumber_clean = lp.loannumber_clean
   AND app.applicationindexnumber = lp.applicationindexnumber
ORDER BY application_date ASC, total_credit_amount DESC, nr_lnng ASC),

status as (
        select 
           a.loannumber,
           a.applicationindexnumber,
           a.internal as current_status, 
           to_date(a.changedate, 'YYYY-MM-DD') as status_last_updated
        from mo_mortgage_application_and_offer_status as a
        inner join 
         (
            select
                loannumber,
                applicationindexnumber,
                etl_updated,
                max(number) as updates_same_date,
                max(changedate) as current_status_date
        from mo_mortgage_application_and_offer_status
        where etl_updated = (select max(etl_updated) from mo_mortgage_application_and_offer_status)
        group by 1,2,3
        order by loannumber
      ) b
      on a.loannumber = b.loannumber
      and a.changedate = b.current_status_date
      and a.number = b.updates_same_date
      where  a.etl_updated = (select max(etl_updated) from mo_mortgage_application_and_offer_status)
      order by loannumber
    ),


augment_data as (

   select
		borrower_identifier,
		loan_identifier_number,
		loan_identifier,
		original_balance as original_balance ,
		current_balance as current_balance,
		loan_origination_date,
		date_of_loan_maturity
    from credit_risk_playground.stg_mrt_neo_esme_raw
	where pool_cut_off_date = (select max(pool_cut_off_date) from credit_risk_playground.stg_mrt_neo_esme_raw)
	---and loan_origination_date BETWEEN  '2026-0701' and '2026-09-15'
),

total_bal as (

select 
		borrower_identifier,
		sum(current_balance) as total_current_balance
from augment_data
group by borrower_identifier
)

select * from existing_output  as d1
left join status as d2
on d1.nr_lnng = d2.loannumber
and d1.application_index_number  = d2.applicationindexnumber
left join augment_data as d3
on d2.loannumber = d3.loan_identifier_number 
and d2.applicationindexnumber = substring(d3.loan_identifier, 10,10)
left join total_bal as d4
on d3.borrower_identifier = d4.borrower_identifier
where application_date BETWEEN '2023-01-01'::date and '2026-09-23'::date
order by  application_date ASC, total_credit_amount DESC, nr_lnng asc




WITH target_borrowers AS (
    -- Step 1: Isolate the 55 borrowers who had a restructuring in 2026
    SELECT DISTINCT borrower_identifier
    FROM credit_risk_playground.stg_mrt_neo_esme_raw
    WHERE current_valuation_type = 'FIEI'
      AND original_valuation_type = 'FIEI'
      AND current_valuation_date <> valuation_date 
      AND LEFT(current_valuation_date, 4) = '2026'
      AND account_status <> 'RDMD'
),

borrower_history AS (
    -- Step 2: Extract the full timeline data ONLY for those 55 borrowers
    SELECT 
        r.pool_cut_off_date,
        r.borrower_identifier,
        r.loan_identifier,
        r.property_identifier,
        r.valuation_date,
        r.current_valuation_date,
        r.loan_origination_date
    FROM credit_risk_playground.stg_mrt_neo_esme_raw r
    INNER JOIN target_borrowers tb 
        ON r.borrower_identifier = tb.borrower_identifier
),

loan_timeline_tracking AS (
    -- Step 3: Use window functions to track valuation changes and loan births
    SELECT 
        *,
        -- Look at this specific loan's valuation date in the previous reporting month
        LAG(current_valuation_date) OVER (
            PARTITION BY borrower_identifier, loan_identifier 
            ORDER BY pool_cut_off_date
        ) AS prev_month_val_date,
        
        -- Identify the very first reporting month this specific loan appeared in the dataset
        MIN(pool_cut_off_date) OVER (
            PARTITION BY borrower_identifier, loan_identifier
        ) AS loan_first_seen_date
    FROM borrower_history
)

-- Step 4: Filter down to the exact loan and month where the event triggered
SELECT 
    pool_cut_off_date AS change_detected_month,
    borrower_identifier,
    loan_identifier,
    property_identifier,
    valuation_date AS original_valuation_date,
    prev_month_val_date,
    current_valuation_date AS new_valuation_date,
    loan_origination_date,
    
    -- Categorize HOW this loan caused the restructuring
    CASE 
        WHEN prev_month_val_date IS NULL THEN 'New Loan Added (Trigger)'
        WHEN prev_month_val_date <> current_valuation_date THEN 'Existing Loan Modified (Trigger)'
        ELSE 'Unknown'
    END AS restructuring_reason

FROM loan_timeline_tracking
WHERE 
    -- Ensure we are only looking at the 2026 restructuring state
    current_valuation_date <> valuation_date
    AND LEFT(current_valuation_date, 4) = '2026'
    
    -- AND we only pull the EXACT month the transition happened for the loan
    AND (
        -- Condition A: The loan existed last month, but its valuation date just changed
        (prev_month_val_date IS NOT NULL AND prev_month_val_date <> current_valuation_date)
        
        OR 
        
        -- Condition B: This is a brand new loan appearing for the first time, bringing the new valuation
        (prev_month_val_date IS NULL AND pool_cut_off_date = loan_first_seen_date)
    )
ORDER BY 
    borrower_identifier, 
    change_detected_month;
        
 
WITH ranked_restructurings AS (
    -- Step 1: Isolate the first restructure month and grab the highest loan_identifier
    SELECT 
        borrower_identifier,
        pool_cut_off_date,
        loan_identifier,
        current_valuation_date,
        current_valuation_type,
        purpose, 
        ROW_NUMBER() OVER (
            PARTITION BY borrower_identifier 
            ORDER BY pool_cut_off_date ASC, loan_identifier DESC
        ) AS rn
    FROM credit_risk_playground.stg_mrt_neo_esme_raw
    WHERE current_valuation_type = 'FIEI'
      AND original_valuation_type = 'FIEI'
      AND current_valuation_date <> valuation_date 
      AND LEFT(current_valuation_date, 4) = '2026'
      AND account_status <> 'RDMD'
),

max_etl_app AS (
    -- Step 2: Identify the latest ETL batch for applications
    SELECT MAX(etl_updated) AS max_etl
    FROM mo_mortgage_application_and_offer_application
),

target_applications AS (
    -- Step 3: Extract deduplicated application types and construct the join key
    SELECT 
        loannumber_clean || '10' || TRIM(applicationindexnumber::varchar) AS join_loan_id,
        application_type
    FROM (
        SELECT 
            TRIM(a.loannumber::varchar) AS loannumber_clean,
            a.applicationindexnumber,
            COALESCE(NULLIF(TRIM(a.oldofkaapplicationtype::varchar), ''), 'Unknown') AS application_type,
            ROW_NUMBER() OVER (
                PARTITION BY a.loannumber, a.applicationindexnumber 
                ORDER BY a.etl_updated DESC
            ) AS app_rn
        FROM mo_mortgage_application_and_offer_application a
        CROSS JOIN max_etl_app m
        WHERE a.etl_updated = m.max_etl
    )
    WHERE app_rn = 1
)

-- Step 4: Final output joining the 55 borrowers to their application types
SELECT 
    r.borrower_identifier,
    r.pool_cut_off_date,
    r.loan_identifier AS loan_id,
    r.current_valuation_date,
    r.current_valuation_type,
    r.purpose,
    a.application_type
FROM ranked_restructurings r
LEFT JOIN target_applications a
    ON r.loan_identifier = a.join_loan_id
WHERE r.rn = 1
ORDER BY r.borrower_identifier;


WITH ranked_restructurings AS (
    -- Step 1: Isolate the first restructure month and grab the highest loan_identifier
    SELECT 
        borrower_identifier,
        pool_cut_off_date,
        loan_identifier,
        current_valuation_date,
        current_valuation_type,
        purpose,
        loan_origination_date, 
        ROW_NUMBER() OVER (
            PARTITION BY borrower_identifier 
            ORDER BY pool_cut_off_date ASC, loan_identifier DESC
        ) AS rn
    FROM credit_risk_playground.stg_mrt_neo_esme_raw
    WHERE current_valuation_type = 'FIEI'
      AND original_valuation_type = 'FIEI'
      AND current_valuation_date <> valuation_date 
      AND LEFT(current_valuation_date, 4) = '2026'
      AND account_status <> 'RDMD'
),

target_loans AS (
    -- Filter down to our exact 55 base rows
    SELECT * FROM ranked_restructurings WHERE rn = 1
),

max_etl_app AS (
    -- Step 2: Identify the latest ETL batch for applications
    SELECT MAX(etl_updated) AS max_etl
    FROM mo_mortgage_application_and_offer_application
),

dedup_applications AS (
    -- Step 3: Extract deduplicated applications with both matching keys ready
    SELECT 
        loannumber_clean,
        join_loan_id,
        application_date,
        application_type
    FROM (
        SELECT 
            TRIM(a.loannumber::varchar) AS loannumber_clean,
            TRIM(a.loannumber::varchar) || '10' || TRIM(a.applicationindexnumber::varchar) AS join_loan_id,
            TRY_CAST(a.applicationdate AS DATE) AS application_date,
            COALESCE(NULLIF(TRIM(a.oldofkaapplicationtype::varchar), ''), 'Unknown') AS application_type,
            ROW_NUMBER() OVER (
                PARTITION BY a.loannumber, a.applicationindexnumber 
                ORDER BY a.etl_updated DESC
            ) AS app_rn
        FROM mo_mortgage_application_and_offer_application a
        CROSS JOIN max_etl_app m
        WHERE a.etl_updated = m.max_etl
    )
    WHERE app_rn = 1
),

scored_matches AS (
    -- Step 4: Join on the base 7-digit loan number and score the match quality
    SELECT 
        t.borrower_identifier,
        t.pool_cut_off_date,
        t.loan_identifier,
        t.current_valuation_date,
        t.current_valuation_type,
        t.purpose,
        a.application_type,
        a.application_date,
        -- Ensure loan_origination_date is explicitly cast to DATE for the math operations
        CASE 
            WHEN a.join_loan_id = t.loan_identifier THEN 1
            WHEN a.application_date BETWEEN DATEADD('month', -4, TRY_CAST(t.loan_origination_date AS DATE)) 
                                        AND TRY_CAST(t.loan_origination_date AS DATE) THEN 2
            ELSE 3 
        END AS match_rank
    FROM target_loans t
    LEFT JOIN dedup_applications a
        ON a.loannumber_clean = LEFT(t.loan_identifier, 7)
),

ranked_matches AS (
    -- Step 5: Pick the single best match per borrower
    SELECT 
        *,
        ROW_NUMBER() OVER (
            PARTITION BY borrower_identifier 
            ORDER BY 
                match_rank ASC,               
                application_date DESC         
        ) AS final_match_rn
    FROM scored_matches
)

-- Step 6: Final Output
SELECT 
    borrower_identifier,
    pool_cut_off_date,
    loan_identifier AS loan_id,
    current_valuation_date,
    current_valuation_type,
    purpose,
    CASE 
        WHEN match_rank IN (1, 2) THEN application_type 
        ELSE NULL 
    END AS application_type,
    CASE 
        WHEN match_rank = 1 THEN 'Exact Match (join_loan_id)'
        WHEN match_rank = 2 THEN 'Fallback Match (Latest in 3-mo window)'
        ELSE 'No Valid Application Found'
    END AS application_match_method
FROM ranked_matches
WHERE final_match_rn = 1
ORDER BY borrower_identifier;

WITH ranked_restructurings AS (
    -- Step 1: Isolate the first restructure month and grab the highest loan_identifier
    SELECT 
        borrower_identifier,
        pool_cut_off_date,
        loan_identifier,
        current_valuation_date,
        current_valuation_type,
        purpose,
        loan_origination_date, 
        ROW_NUMBER() OVER (
            PARTITION BY borrower_identifier 
            ORDER BY pool_cut_off_date ASC, loan_identifier DESC
        ) AS rn
    FROM credit_risk_playground.stg_mrt_neo_esme_raw
    WHERE current_valuation_type = 'FIEI'
      AND original_valuation_type = 'FIEI'
      AND current_valuation_date <> valuation_date 
      AND LEFT(current_valuation_date, 4) = '2026'
      AND account_status <> 'RDMD'
),

target_loans AS (
    -- Filter down to our exact 55 base rows
    SELECT * FROM ranked_restructurings WHERE rn = 1
),

borrower_month_totals AS (
    -- Step 2: Sum the valuation amounts across ALL loan parts for the borrower in that specific month
    SELECT 
        t.borrower_identifier,
        t.pool_cut_off_date,
        -- Using safe casting to handle potential string formats or nulls
        SUM(COALESCE(NULLIF(TRIM(REPLACE(r.current_valuation_amount::varchar, ',', '.')), '')::NUMERIC, 0)) AS total_current_valuation_amount,
        SUM(COALESCE(NULLIF(TRIM(REPLACE(r.valuation_amount::varchar, ',', '.')), '')::NUMERIC, 0)) AS total_valuation_amount
    FROM target_loans t
    INNER JOIN credit_risk_playground.stg_mrt_neo_esme_raw r
        ON t.borrower_identifier = r.borrower_identifier
       AND t.pool_cut_off_date = r.pool_cut_off_date
    GROUP BY 
        t.borrower_identifier,
        t.pool_cut_off_date
),

max_etl_app AS (
    -- Step 3: Identify the latest ETL batch for applications
    SELECT MAX(etl_updated) AS max_etl
    FROM mo_mortgage_application_and_offer_application
),

dedup_applications AS (
    -- Step 4: Extract deduplicated applications with both matching keys ready
    SELECT 
        loannumber_clean,
        join_loan_id,
        application_date,
        application_type
    FROM (
        SELECT 
            TRIM(a.loannumber::varchar) AS loannumber_clean,
            TRIM(a.loannumber::varchar) || '10' || TRIM(a.applicationindexnumber::varchar) AS join_loan_id,
            TRY_CAST(a.applicationdate AS DATE) AS application_date,
            COALESCE(NULLIF(TRIM(a.oldofkaapplicationtype::varchar), ''), 'Unknown') AS application_type,
            ROW_NUMBER() OVER (
                PARTITION BY a.loannumber, a.applicationindexnumber 
                ORDER BY a.etl_updated DESC
            ) AS app_rn
        FROM mo_mortgage_application_and_offer_application a
        CROSS JOIN max_etl_app m
        WHERE a.etl_updated = m.max_etl
    )
    WHERE app_rn = 1
),

scored_matches AS (
    -- Step 5: Join on the base 7-digit loan number and score the match quality
    SELECT 
        t.borrower_identifier,
        t.pool_cut_off_date,
        t.loan_identifier,
        t.current_valuation_date,
        t.current_valuation_type,
        t.purpose,
        v.total_current_valuation_amount,
        v.total_valuation_amount,
        a.application_type,
        a.application_date,
        CASE 
            WHEN a.join_loan_id = t.loan_identifier THEN 1
            WHEN a.application_date BETWEEN DATEADD('month', -4, TRY_CAST(t.loan_origination_date AS DATE)) 
                                        AND TRY_CAST(t.loan_origination_date AS DATE) THEN 2
            ELSE 3 
        END AS match_rank
    FROM target_loans t
    -- Join our new aggregated totals
    INNER JOIN borrower_month_totals v
        ON t.borrower_identifier = v.borrower_identifier
    LEFT JOIN dedup_applications a
        ON a.loannumber_clean = LEFT(t.loan_identifier, 7)
),

ranked_matches AS (
    -- Step 6: Pick the single best match per borrower
    SELECT 
        *,
        ROW_NUMBER() OVER (
            PARTITION BY borrower_identifier 
            ORDER BY 
                match_rank ASC,               
                application_date DESC         
        ) AS final_match_rn
    FROM scored_matches
)

-- Step 7: Final Output
SELECT 
    borrower_identifier,
    pool_cut_off_date,
    loan_identifier AS loan_id,
    current_valuation_date,
    total_current_valuation_amount, 
    total_valuation_amount,         
    current_valuation_type,
    purpose,
    CASE 
        WHEN match_rank IN (1, 2) THEN application_type 
        ELSE NULL 
    END AS application_type,
    CASE 
        WHEN match_rank = 1 THEN 'Exact Match (join_loan_id)'
        WHEN match_rank = 2 THEN 'Fallback Match (Latest in 3-mo window)'
        ELSE 'No Valid Application Found'
    END AS application_match_method
FROM ranked_matches
WHERE final_match_rn = 1
ORDER BY borrower_identifier;

select * from credit_risk_playground.stg_mrt_neo_esme_raw
where borrower_identifier = '5673507'
order by pool_cut_off_date, borrower_identifier, loan_identifier 


select * from mo_mortgage_application_and_offer_application
where loannumber = 2216410
and etl_updated = (select max(etl_updated) from mo_mortgage_application_and_offer_application where loannumber = 2216410)



with temp_tbl as (
    select 
        last_day(application_date)::date as application_date,
        case 
           when application_status = 'denied' then 'rejected'
           when application_status = 'active' then 'pipeline'
           else 'accepted'
        end as application_status,
        count(distinct loannumber)::numeric as applicants
    from credit_risk_playground.stg_mrt_neo_pipeline
    group by 1,2
    order by 1,2 
),

temp_tabl2 as (   
    select 
        last_day(application_date)::date as application_date,
         count(distinct loannumber::numeric) as total_applicants
    from credit_risk_playground.stg_mrt_neo_pipeline
    group by 1
    order by 1
)

select 
    to_char(application_date,'YYYY-MM') as application_date,
    application_status,
    applicants,
    total_applicants,
    100 * applicants / total_applicants  as application_status_perc
from temp_tbl
inner join temp_tabl2
using(application_date)
order by  application_status, application_date



select loan_identifier, borrowers_employment_status, debt_to_income, primary_income, secondary_income, original_balance   FROM credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw
WHERE 1=1
AND pool_cut_off_date = '2026-08-31'
--and loan_origination_date::date > '2025-11-01'::date
AND account_status <> 'RDMD'
  AND (
    (
        LOWER(borrowers_employment_status) = '8' 
        AND (debt_to_income) > 7
    )
    OR (
        (LOWER(borrowers_employment_status) <> '8' OR borrowers_employment_status IS NULL)
        AND (debt_to_income) > 6
    )
  );


select *
FROM credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw
WHERE 1=1
AND pool_cut_off_date = '2026-08-31'
and left(loan_identifier, 7) = '2267374'


select *
from mo_income_data_person_employment_contract
where loannumber = 2267374
and etl_updated = (select max(etl_updated) from mo_income_data_person_employment_contract where loannumber = 2267374)

(select 
	reportdate,
	case when stage in (1,2) then 'gllp' else 'sllp' end as segment,
	sum(ecl) as ecl,
	sum(ead) as ead
    
from credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3 
where reportdate in ('2026-06-30', '2026-03-31')
group by 1,2 
order by 1,2) union all (


select 
	reportdate,
	'total' as segment,
	sum(ecl)  as ecl,
	sum(ead)  as ead
    
from credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3 
where reportdate in ('2026-06-30', '2026-03-31')
group by 1
order by 1
)
order by 1,2


SELECT LEFT(loan_identifier, 7), property_identifier, loan_origination_date::DATE 
FROM credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw
WHERE pool_cut_off_date = '2026-09-30'
  AND LEFT(loan_identifier, 7) IN ('2193541', '2199015', '2206205')
group by 1,2,3
order by 1;





SELECT *
FROM credit_risk_playground.stg_mrt_neo_esme_raw
WHERE pool_cut_off_date = '2026-09-30'
  AND LEFT(loan_identifier, 7) IN ('2193541')
order by property_identifier;

select * from mo_collateral_collateral
where loannumber = 2206205
and ismaincollateral = 'T'
and etl_updated = (select min(etl_updated) from mo_collateral_collateral where loannumber = 2206205)
limit 100;



select *  from credit_risk_playground.stg_mrt_neo_credit_risk_calculations
where pool_cut_off_date = '2026-08-31'
limit 100;


SELECT 
    loannumber,
    person_identifier,
    -- Sum of all specific variable components
    COALESCE(compensationovertime, 0) + 
--    COALESCE(commission, 0) + 
    COALESCE(compensationirregularity, 0) + 
    COALESCE(flexworkincomeaverage, 0) AS total_variable_income,
    
    -- Flag if they have variable components
    CASE 
        WHEN COALESCE(compensationovertime, 0) > 0 THEN 'Yes'
--        WHEN COALESCE(commission, 0) > 0 THEN 'Yes'
        WHEN COALESCE(compensationirregularity, 0) > 0 THEN 'Yes'
        WHEN COALESCE(flexworkincomeaverage, 0) > 0 THEN 'Yes'
        WHEN type IN ('Flexwerker', 'Oproepkracht', 'Uitzendkracht') THEN 'Yes'
        ELSE 'No'
    END AS has_variable_income

FROM etl_reporting.mo_income_data_person_employment_contract
WHERE applicationindexnumber = 1

select * from mo_income_data_person_employment_contract 
where person_identifier = 5424553
and etl_updated = (select max(etl_updated) from mo_income_data_person_employment_contract where person_identifier = 5424553)
limit 100;

with temp as (
select *, ROW_NUMBER() OVER (
            PARTITION BY loannumber, indexnumber 
            ORDER BY etl_updated DESC
        ) AS rn from mo_income_data_person_employment_contract
where loannumber in (
'2223112',
'2233438',
'2233438',
'2332160'
)
)
select * from temp where rn = 1
order by 2,4

WITH temp_tbl AS (
    SELECT
        borrower_identifier,
        loan_identifier_number,
        loan_identifier,
        loan_origination_date
    FROM credit_risk_playground.stg_mrt_neo_esme_raw
    WHERE loan_origination_date BETWEEN '2026-03-31' AND '2026-09-30'
    GROUP BY 
        borrower_identifier, 
        loan_identifier_number, 
        loan_identifier, 
        loan_origination_date
),

latest_employment_data AS (
    SELECT 
        *,
        -- Construct the join_loan_id using Redshift string concatenation
        TRIM(loannumber::varchar) || '10' || TRIM(indexnumber::varchar) AS join_loan_id,
        
        -- Use ROW_NUMBER to get the max etl_updated per person AND loan part
        ROW_NUMBER() OVER (
            PARTITION BY loannumber, indexnumber 
            ORDER BY etl_updated DESC
        ) AS rn
    FROM mo_income_data_person_employment_contract
)

SELECT 
    t.borrower_identifier AS original_borrower,
    t.loan_identifier_number,
    t.loan_identifier,
    t.loan_origination_date,
    
    -- Returns the person_identifier from the employment table (which may now differ from original_borrower)
    e.person_identifier AS employment_person_identifier,
    
    -- Bring in the rest of the employment columns
    e.* 
    
FROM temp_tbl t
LEFT JOIN latest_employment_data e
    ON t.loan_identifier = e.join_loan_id
   AND e.rn = 1 -- Ensures we only get the latest ETL record for whoever is on this loan part

ORDER BY 
    t.borrower_identifier, 
    t.loan_identifier_number, 
    t.loan_identifier, 
    t.loan_origination_date;


select pool_cut_off_date, sum(current_balance - (case 
			when retained_amount is null then 0
			else retained_amount::float
		end)) as curr_bal
from credit_risk_playground.stg_mrt_rabobank_raw
group by 1
order by 1


SELECT count(*)
FROM credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw
WHERE 1=1
AND pool_cut_off_date = '2026-08-31'
and loan_origination_date::date > '2025-11-01'::date
AND account_status <> 'RDMD'
  AND (
    (
        LOWER(borrowers_employment_status) = '8' 
        AND (debt_to_income) > 7
    )
    OR (
        (LOWER(borrowers_employment_status) <> '8' OR borrowers_employment_status IS NULL)
        AND (debt_to_income) > 6
    )
  );



SELECT borrowers_employment_status, count(*)
--borrower_identifier, debt_to_income 
FROM credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw
WHERE 1=1
AND pool_cut_off_date = '2026-08-31'
and loan_origination_date::date > '2025-11-01'::date
AND account_status <> 'RDMD'
and debt_to_income > 7
group by 1

7, 4

SELECT *
--min(loan_origination_date::DATE)
--borrower_identifier, debt_to_income 
FROM credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw
WHERE 1=1
AND pool_cut_off_date = '2026-08-31'
--and LEFT(loan_identifier, 7) = '2303727'
and borrower_identifier = '5474526'


WITH max_etl_status AS (
    SELECT MAX(etl_updated) as max_etl FROM mo_mortgage_application_and_offer_status
),
max_etl_offer AS (
    SELECT MAX(etl_updated) as max_etl FROM mo_mortgage_application_and_offer_application
),
max_etl_lp AS (
    SELECT MAX(etl_updated) as max_etl FROM mo_loan_application_in_process_loan_part
),

-- 1. Extract deduplicated latest status per application
latest_status AS (
    SELECT 
        loannumber, 
        applicationindexnumber, 
        internal AS current_status,
        changedate
    FROM (
        SELECT 
            loannumber, 
            applicationindexnumber, 
            internal,
            changedate,
            ROW_NUMBER() OVER (
                PARTITION BY loannumber, applicationindexnumber 
                ORDER BY changedate DESC, number DESC
            ) as rn
        FROM mo_mortgage_application_and_offer_status
        CROSS JOIN max_etl_status m
        WHERE etl_updated = m.max_etl
    ) 
    WHERE rn = 1
),

-- 2. Extract deduplicated latest offer/application dates
latest_offer AS (
    SELECT 
        loannumber, 
        applicationindexnumber, 
        applicationdate::DATE AS application_date
    FROM (
        SELECT 
            loannumber, 
            applicationindexnumber, 
            applicationdate,
            ROW_NUMBER() OVER (
                PARTITION BY loannumber, applicationindexnumber 
                ORDER BY etl_updated ASC
            ) as rn
        FROM mo_mortgage_application_and_offer_application
        CROSS JOIN max_etl_offer m
        WHERE etl_updated = m.max_etl
    ) 
    WHERE rn = 1
),

-- 3. Extract deduplicated loan parts
latest_loan_part AS (
    SELECT 
        loannumber, 
        applicationindexnumber, 
        numberexternal AS loan_part
    FROM (
        SELECT 
            loannumber, 
            applicationindexnumber, 
            numberexternal,
            ROW_NUMBER() OVER (
                PARTITION BY loannumber, applicationindexnumber, numberexternal 
                ORDER BY etl_updated DESC
            ) as rn
        FROM mo_loan_application_in_process_loan_part
        CROSS JOIN max_etl_lp m
        WHERE etl_updated = m.max_etl
    ) 
    WHERE rn = 1
),

-- 4. Combine sources to recreate the relevant pipeline logic and resolve application_status
mapped_applications AS (
    SELECT 
        TRIM(lp.loannumber::VARCHAR) || TRIM(lp.loan_part::VARCHAR) AS join_loan_id,
        o.application_date,
        CASE 
            WHEN s.current_status IN ('ApplicationRejected', 'ApplicationRejectedAutomatic', 'ApplicationTerminated', 'OfferRejected', 'OfferCancelled', 'OfferTerminated') THEN 'denied'
            WHEN s.current_status IN ('LoanActivated', 'TurnedOverToBackOffice') THEN 'granted'
            ELSE 'active'
        END AS application_status,
        
        -- Safeguard: If an application was submitted multiple times for the same loan part, take the latest one
        ROW_NUMBER() OVER (
            PARTITION BY TRIM(lp.loannumber::VARCHAR) || TRIM(lp.loan_part::VARCHAR) 
            ORDER BY s.changedate DESC
        ) AS dedup_rn
    FROM latest_loan_part lp
    INNER JOIN latest_offer o 
        ON lp.loannumber = o.loannumber 
        AND lp.applicationindexnumber = o.applicationindexnumber
    INNER JOIN latest_status s 
        ON lp.loannumber = s.loannumber 
        AND lp.applicationindexnumber = s.applicationindexnumber
),

final AS (
    SELECT 
        r.*,
        a.application_date,
        a.application_status,
        -- Window function to calculate the earliest application date across the borrower's entire loan portfolio
        MIN(a.application_date::DATE) OVER (PARTITION BY r.borrower_identifier) AS min_borrower_app_date
    FROM credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw r
    LEFT JOIN mapped_applications a
        ON r.loan_identifier = a.join_loan_id
       AND a.dedup_rn = 1
    WHERE r.pool_cut_off_date = '2026-08-31'
)

SELECT 
    pool_cut_off_date, 
    pool_identifier, 
    loan_identifier, 
    borrower_identifier, 
    original_balance, 
    current_balance, 
    loan_term, 
    loan_origination_date, 
    account_status, 
    application_date, 
    application_status
FROM final
-- Filter on the borrower-level minimum application date computed in the CTE
WHERE min_borrower_app_date > '2025-10-08';
LIMIT 100;



WITH max_etl_app AS (
    SELECT MAX(etl_updated) AS max_etl 
    FROM mo_mortgage_application_and_offer_application
),

min_app_dates AS (
    -- Get the earliest application date per base loan number
    SELECT 
        TRIM(loannumber::VARCHAR) AS loannumber,
        MIN(applicationdate::DATE) AS min_application_date_cust_level
    FROM mo_mortgage_application_and_offer_application
    WHERE etl_updated = (SELECT max_etl FROM max_etl_app)
    GROUP BY TRIM(loannumber::VARCHAR)
)

SELECT 
    r.*, 
    a.min_application_date_cust_level
FROM credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw r
LEFT JOIN min_app_dates a
    ON LEFT(r.loan_identifier, 7) = a.loannumber
WHERE r.pool_cut_off_date = '2026-08-31'
  -- Filter for rows where this minimum date is after October 8, 2025
  AND a.min_application_date_cust_level > '2025-10-08';


WITH max_etl_app AS (
    SELECT MAX(etl_updated) AS max_etl 
    FROM mo_mortgage_application_and_offer_application
),
max_etl_status AS (
    SELECT MAX(etl_updated) AS max_etl 
    FROM mo_mortgage_application_and_offer_status
),

-- 1. Get the earliest application per base loan number (this replaces the GROUP BY)
earliest_app AS (
    SELECT 
        TRIM(loannumber::VARCHAR) AS loannumber,
        applicationindexnumber,
        applicationdate::DATE AS application_date,
        type AS application_purpose,
        ROW_NUMBER() OVER (
            PARTITION BY TRIM(loannumber::VARCHAR) 
            ORDER BY applicationdate::DATE ASC
        ) AS rn
    FROM mo_mortgage_application_and_offer_application
    WHERE etl_updated = (SELECT max_etl FROM max_etl_app)
),

-- 2. Get the latest status for applications
latest_status AS (
    SELECT 
        TRIM(loannumber::VARCHAR) AS loannumber, 
        applicationindexnumber, 
        internal AS current_status,
        ROW_NUMBER() OVER (
            PARTITION BY loannumber, applicationindexnumber 
            ORDER BY changedate DESC, number DESC
        ) AS rn
    FROM mo_mortgage_application_and_offer_status
    WHERE etl_updated = (SELECT max_etl FROM max_etl_status)
),

-- 3. Combine the earliest application with its status
app_details AS (
    SELECT 
        a.loannumber,
        a.application_date,
        a.application_purpose,
        CASE 
            WHEN s.current_status IN ('ApplicationRejected', 'ApplicationRejectedAutomatic', 'ApplicationTerminated', 'OfferRejected', 'OfferCancelled', 'OfferTerminated') THEN 'denied'
            WHEN s.current_status IN ('LoanActivated', 'TurnedOverToBackOffice') THEN 'granted'
            ELSE 'active'
        END AS application_status
    FROM earliest_app a
    LEFT JOIN latest_status s 
        ON a.loannumber = s.loannumber 
        AND a.applicationindexnumber = s.applicationindexnumber 
        AND s.rn = 1
    WHERE a.rn = 1 -- Only keep the row with the minimum application date
)

-- 4. Final Output matching your exact structure
SELECT 
    r.pool_cut_off_date, 
    r.pool_identifier, 
    r.loan_identifier, 
    r.borrower_identifier, 
    r.original_balance, 
    r.current_balance, 
    r.loan_term, 
    r.loan_origination_date, 
    r.account_status, 
    a.application_date, 
    a.application_status,
    a.application_purpose
FROM credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw r
LEFT JOIN app_details a
    ON LEFT(r.loan_identifier, 7) = a.loannumber
WHERE r.pool_cut_off_date = '2026-08-31'
  -- Filter for rows where this minimum date is after October 8, 2025
  AND a.application_date > '2025-10-08';



WITH max_etl_app AS (
    SELECT MAX(etl_updated) AS max_etl 
    FROM mo_mortgage_application_and_offer_application
),
max_etl_status AS (
    SELECT MAX(etl_updated) AS max_etl 
    FROM mo_mortgage_application_and_offer_status
),

-- 1. Get the earliest application per base loan number
earliest_app AS (
    SELECT 
        TRIM(loannumber::VARCHAR) AS loannumber,
        applicationindexnumber,
        applicationdate::DATE AS application_date,
        type AS application_purpose,
        ROW_NUMBER() OVER (
            PARTITION BY TRIM(loannumber::VARCHAR) 
            ORDER BY applicationdate::DATE ASC
        ) AS rn
    FROM mo_mortgage_application_and_offer_application
    WHERE etl_updated = (SELECT max_etl FROM max_etl_app)
),

-- 2. Get the latest status for applications
latest_status AS (
    SELECT 
        TRIM(loannumber::VARCHAR) AS loannumber, 
        applicationindexnumber, 
        internal AS current_status,
        ROW_NUMBER() OVER (
            PARTITION BY loannumber, applicationindexnumber 
            ORDER BY changedate DESC, number DESC
        ) AS rn
    FROM mo_mortgage_application_and_offer_status
    WHERE etl_updated = (SELECT max_etl FROM max_etl_status)
),

-- 3. Combine the earliest application with its status
app_details AS (
    SELECT 
        a.loannumber,
        a.application_date,
        a.application_purpose,
        CASE 
            WHEN s.current_status IN ('ApplicationRejected', 'ApplicationRejectedAutomatic', 'ApplicationTerminated', 'OfferRejected', 'OfferCancelled', 'OfferTerminated') THEN 'denied'
            WHEN s.current_status IN ('LoanActivated', 'TurnedOverToBackOffice') THEN 'granted'
            ELSE 'active'
        END AS application_status
    FROM earliest_app a
    LEFT JOIN latest_status s 
        ON a.loannumber = s.loannumber 
        AND a.applicationindexnumber = s.applicationindexnumber 
        AND s.rn = 1
    WHERE a.rn = 1 -- Only keep the row with the minimum application date
),

-- 4. Join to tape and calculate the MIN date at the borrower level
joined_tape AS (
    SELECT 
        r.pool_cut_off_date, 
        r.pool_identifier, 
        r.loan_identifier, 
        r.borrower_identifier, 
        r.original_balance, 
        r.current_balance, 
        r.loan_term, 
        r.loan_origination_date, 
        r.account_status, 
        a.application_date, 
        a.application_status,
        a.application_purpose,
        -- Calculate the absolute earliest application date for this specific borrower
        MIN(a.application_date) OVER (PARTITION BY r.borrower_identifier) AS min_borrower_app_date
    FROM credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw r
    LEFT JOIN app_details a
        ON LEFT(r.loan_identifier, 7) = a.loannumber
    WHERE r.pool_cut_off_date = '2026-08-31'
)

-- 5. Final Output filtered by the borrower-level minimum date
SELECT 
    pool_cut_off_date, 
    pool_identifier, 
    loan_identifier, 
    borrower_identifier, 
    original_balance, 
    current_balance, 
    loan_term, 
    loan_origination_date, 
    account_status, 
    application_date as loan_application_date,
    application_status,
    application_purpose,
    min_borrower_app_date as borrower_min_application_date
FROM joined_tape
order by min_borrower_app_date DESC
WHERE min_borrower_app_date::DATE > '2025-10-08';


select count(* from credit_risk_playground.stg_mrt_neo_pipeline_2025_10_07 limit 100;

select * from credit_risk_playground.stg_mrt_risk_model_parameters

select * from credit_risk_playground.stg_mrt_fitch_ff_baseline

select * from credit_risk_playground.stg_mrt_neo_pipeline limit 100;


SELECT *
FROM credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw
WHERE 1=1
AND pool_cut_off_date = '2026-08-31'
and borrower_identifier = '5603210'

select * from mo_mortgage_application_and_offer_application
where loannumber = 2320383
order by etl_updated desc, applicationindexnumber 


select * from credit_risk_playground.mrt_forbearance_records

select a.*, b.stage
from credit_risk_playground.mrt_forbearance_records a
left join credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3 b on a.loan_identifier = b.instrument_id
where b.reportdate = '2026-09-30'



SELECT reportdate, LEFT(instrument_id, 7) AS loan_id, itemno, stage
FROM credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3
WHERE reportdate >= '2026-08-31'
AND stage = 2
and instrument_id not like '%-%'
GROUP BY 1,2,3,4
order by 1,2

select * from credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3 limit 100;


SELECT DISTINCT(borrower_identifier) FROM credit_risk_playground.stg_mrt_neo_arrears_list
WHERE pool_cut_off_Date = '2026-09-30'
and months_in_arrears  = 'default'
order by 1


select borrower_identifier, pool_cut_off_Date, loan_identifier, account_status, arrears_balance, current_balance 
FROM credit_risk_playground.stg_mrt_neo_esma_to_ecb_raw
WHERE borrower_identifier IN ('5389716', '5638173', '5580361')
ORDER BY borrower_identifier, pool_cut_off_date










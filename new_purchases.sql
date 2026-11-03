

 WITH latest_cut_off AS (
    -- Step 1: Determine the latest cut_off_date from the LP table
    SELECT MAX(CAST(cut_off_date AS DATE)) AS max_date
    FROM pooldownload_lp_310
),

target_risk_cut_off AS (
    -- Step 2: Go back 1 calendar month and take the last day of that month
    SELECT
        LAST_DAY(DATEADD(month, -1, max_date)) AS risk_reporting_date
    FROM latest_cut_off
),

ranked_loan_parts AS (
    -- Step 3: Rank each loan part per main loan number (1, 2, 3...)
    SELECT
        lp.*,
        ROW_NUMBER() OVER (
            PARTITION BY lp.loannumber
            ORDER BY lp.loanpartnumber ASC
        ) AS lp_rank
    FROM pooldownload_lp_310 lp
    INNER JOIN target_risk_cut_off r
        ON CAST(lp.cut_off_date AS DATE) = r.risk_reporting_date
),

clean_loan_level_data AS (
    -- Step 4: Clean deposits and extra fields from LN 310
    SELECT
        TRIM(ln.loannumber::varchar) AS loannumber,
        CAST(ln.cut_off_date AS DATE) AS cut_off_date,
       
        -- Deposits
        COALESCE(NULLIF(TRIM(REPLACE(ln.construction_deposit::varchar, ',', '.')), '')::numeric, 0) AS construction_deposit,
        COALESCE(NULLIF(TRIM(REPLACE(ln.sustainability_deposit::varchar, ',', '.')), '')::numeric, 0) AS sustainability_deposit,
       
        -- Extra gevraagde kolommen uit LN 310
        ln.guarantor_type_loan,
        TRY_CAST(NULLIF(TRIM(REPLACE(ln.latest_loan_to_market_value_balance::varchar, ',', '.')), '') AS NUMERIC) AS latest_loan_to_market_value_balance,
        TRY_CAST(NULLIF(TRIM(REPLACE(ln.latest_loan_to_income_balance::varchar, ',', '.')), '') AS NUMERIC) AS latest_loan_to_income_balance,
        TRY_CAST(NULLIF(TRIM(REPLACE(ln.arrears_amount::varchar, ',', '.')), '') AS NUMERIC) AS arrears_amount

    FROM pooldownload_ln_310 ln
    INNER JOIN target_risk_cut_off r
        ON CAST(ln.cut_off_date AS DATE) = r.risk_reporting_date
)

-- Step 5: Final output (net_loan removed, savings_value & insurance_company excluded)
SELECT
    p.loannumber,
    p.loanpartnumber,
    p.cut_off_date,
    p.lp_rank,
   
    TRY_CAST(NULLIF(TRIM(REPLACE(p.balance::varchar, ',', '.')), '') AS NUMERIC) AS balance,
   
    -- Depots toegewezen aan 1e leningdeel
    CASE
        WHEN p.lp_rank = 1 THEN COALESCE(ln.construction_deposit, 0)
        ELSE 0
    END AS construction_deposit_allocated,
   
    CASE
        WHEN p.lp_rank = 1 THEN COALESCE(ln.sustainability_deposit, 0)
        ELSE 0
    END AS sustainability_deposit_allocated,

    -- Extra velden uit LN 310
    ln.guarantor_type_loan,
    ln.latest_loan_to_market_value_balance,
    ln.latest_loan_to_income_balance,
    ln.arrears_amount

FROM ranked_loan_parts p
LEFT JOIN clean_loan_level_data ln
    ON TRIM(p.loannumber::varchar) = ln.loannumber
   AND CAST(p.cut_off_date AS DATE) = ln.cut_off_date;





WITH latest_cut_off AS (
    -- Step 1: Determine the latest cut_off_date from the LP table
    SELECT MAX(CAST(cut_off_date AS DATE)) AS max_date
    FROM pooldownload_lp_310
),

target_risk_cut_off AS (
    -- Step 2: Go back 1 calendar month and take the last day of that month
    SELECT
        LAST_DAY(DATEADD(month, -1, max_date)) AS risk_reporting_date
    FROM latest_cut_off
),

ranked_loan_parts AS (
    -- Step 3: Rank each loan part per main loan number (1, 2, 3...)
    SELECT
        lp.*,
        ROW_NUMBER() OVER (
            PARTITION BY lp.loannumber
            ORDER BY lp.loanpartnumber ASC
        ) AS lp_rank
    FROM pooldownload_lp_310 lp
    INNER JOIN target_risk_cut_off r
        ON CAST(lp.cut_off_date AS DATE) = r.risk_reporting_date
),

clean_loan_level_data AS (
    -- Step 4: Clean deposits and extra fields from LN 310
    SELECT
        TRIM(ln.loannumber::varchar) AS loannumber,
        CAST(ln.cut_off_date AS DATE) AS cut_off_date,
       
        -- Deposits
        COALESCE(NULLIF(TRIM(REPLACE(ln.construction_deposit::varchar, ',', '.')), '')::numeric, 0) AS construction_deposit,
        COALESCE(NULLIF(TRIM(REPLACE(ln.sustainability_deposit::varchar, ',', '.')), '')::numeric, 0) AS sustainability_deposit,
       
        -- Extra gevraagde kolommen uit LN 310
        ln.guarantor_type_loan,
        TRY_CAST(NULLIF(TRIM(REPLACE(ln.latest_loan_to_market_value_balance::varchar, ',', '.')), '') AS NUMERIC) AS latest_loan_to_market_value_balance,
        TRY_CAST(NULLIF(TRIM(REPLACE(ln.latest_loan_to_income_balance::varchar, ',', '.')), '') AS NUMERIC) AS latest_loan_to_income_balance,
        TRY_CAST(NULLIF(TRIM(REPLACE(ln.arrears_amount::varchar, ',', '.')), '') AS NUMERIC) AS arrears_amount

    FROM pooldownload_ln_310 ln
    INNER JOIN target_risk_cut_off r
        ON CAST(ln.cut_off_date AS DATE) = r.risk_reporting_date
),

-- Step 5: Wrap the final output into a CTE and add the 'PR_' prefixes
pool_download_processed AS (
    SELECT
        -- Reconstruct loan_id by concatenating loannumber and loanpartnumber
        TRIM(p.loannumber::varchar) || TRIM(p.loanpartnumber::varchar) AS join_loan_id,
        
        TRY_CAST(NULLIF(TRIM(REPLACE(p.balance::varchar, ',', '.')), '') AS NUMERIC) AS PR_balance,
       
        -- Depots toegewezen aan 1e leningdeel met PR_ prefix
        CASE WHEN p.lp_rank = 1 THEN COALESCE(ln.construction_deposit, 0) ELSE 0 END AS PR_construction_deposit,
        CASE WHEN p.lp_rank = 1 THEN COALESCE(ln.sustainability_deposit, 0) ELSE 0 END AS PR_sustainability_deposit,

        -- Extra velden uit LN 310 met PR_ prefix
        ln.guarantor_type_loan AS PR_guarantor_type_loan,
        ln.latest_loan_to_market_value_balance AS PR_latest_loan_to_market_value_balance,
        ln.latest_loan_to_income_balance AS PR_latest_loan_to_income_balance,
        ln.arrears_amount AS PR_arrears_amount

    FROM ranked_loan_parts p
    LEFT JOIN clean_loan_level_data ln
        ON TRIM(p.loannumber::varchar) = ln.loannumber
       AND CAST(p.cut_off_date AS DATE) = ln.cut_off_date
)

-- Step 6: Join everything together to the pool selection table
SELECT 
    stg.*,
    
    -- Extract and prefix V3 variables
    v3.pd AS CR_pd,
    v3.stage AS CR_stage,
    v3.dpd AS CR_dpd,
    
    -- Extract and prefix processed pool variables
    pr.PR_balance,
    pr.PR_construction_deposit,
    pr.PR_sustainability_deposit,
    pr.PR_guarantor_type_loan,
    pr.PR_latest_loan_to_market_value_balance,
    pr.PR_latest_loan_to_income_balance,
    pr.PR_arrears_amount

FROM credit_risk_playground.stg_pool_selection stg

-- Join to the IFRS9 V3 table for CR_ variables
LEFT JOIN credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3 v3
    ON stg.loan_id = v3.instrument_id
    AND v3.reportdate = '2026-09-30'

-- Join to the processed pool download data for PR_ variables
LEFT JOIN pool_download_processed pr
    ON stg.loan_id = pr.join_loan_id;


select * from credit_risk_playground.stg_mrt_neo_esme_raw
where pool_cut_off_date = '2026-08-31'
and loan_identifier = '2209846102'


WITH latest_cut_off AS (
    SELECT MAX(CAST(cut_off_date AS DATE)) AS max_date
    FROM pooldownload_lp_310
),

target_risk_cut_off AS (
    SELECT LAST_DAY(DATEADD(month, -1, max_date)) AS risk_reporting_date
    FROM latest_cut_off
),

ranked_loan_parts AS (
    SELECT
        lp.*,
        ROW_NUMBER() OVER (
            PARTITION BY lp.loannumber
            ORDER BY lp.loanpartnumber ASC
        ) AS lp_rank
    FROM pooldownload_lp_310 lp
    INNER JOIN target_risk_cut_off r
        ON CAST(lp.cut_off_date AS DATE) = r.risk_reporting_date
),

clean_loan_level_data AS (
    SELECT
        TRIM(ln.loannumber::varchar) AS loannumber,
        CAST(ln.cut_off_date AS DATE) AS cut_off_date,
        COALESCE(NULLIF(TRIM(REPLACE(ln.construction_deposit::varchar, ',', '.')), '')::numeric, 0) AS construction_deposit,
        COALESCE(NULLIF(TRIM(REPLACE(ln.sustainability_deposit::varchar, ',', '.')), '')::numeric, 0) AS sustainability_deposit
    FROM pooldownload_ln_310 ln
    INNER JOIN target_risk_cut_off r
        ON CAST(ln.cut_off_date AS DATE) = r.risk_reporting_date
),

pool_download_processed AS (
    SELECT
        TRIM(p.loannumber::varchar) || TRIM(p.loanpartnumber::varchar) AS join_loan_id,
        CASE WHEN p.lp_rank = 1 THEN COALESCE(ln.construction_deposit, 0) ELSE 0 END AS PR_construction_deposit,
        CASE WHEN p.lp_rank = 1 THEN COALESCE(ln.sustainability_deposit, 0) ELSE 0 END AS PR_sustainability_deposit
    FROM ranked_loan_parts p
    LEFT JOIN clean_loan_level_data ln
        ON TRIM(p.loannumber::varchar) = ln.loannumber
       AND CAST(p.cut_off_date AS DATE) = ln.cut_off_date
)

SELECT 
    stg.client_id,
    SUM(COALESCE(stg.retained::NUMERIC, 0)) AS sum_retained_amount,
    SUM(COALESCE(pr.PR_construction_deposit, 0) + COALESCE(pr.PR_sustainability_deposit, 0)) AS sum_pr_deposits,
     ABS(
        SUM(COALESCE(stg.retained::NUMERIC, 0)) - 
        SUM(COALESCE(pr.PR_construction_deposit, 0) + COALESCE(pr.PR_sustainability_deposit, 0))
FROM credit_risk_playground.stg_pool_selection stg
LEFT JOIN pool_download_processed pr
    ON stg.loan_id = pr.join_loan_id
GROUP BY 
    stg.client_id
ORDER BY 
    ABS(
        SUM(COALESCE(stg.retained::NUMERIC, 0)) - 
        SUM(COALESCE(pr.PR_construction_deposit, 0) + COALESCE(pr.PR_sustainability_deposit, 0))
    ) DESC;


select * from credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3_Sept26
where 1=1
and itemno = '5627062'
and reportdate = '2026-09-30'
limit 100;


select * from credit_risk_playground.stg_mrt_neo_esme_raw
where 1=1
--pool_cut_off_date = '2026-08-31'
--and left(loan_identifier, 4) = '2269766'
and borrower_identifier = '5627062'
order by pool_cut_off_date

select * from credit_risk_playground.stg_mrt_neo_credit_risk_calculations_with_scenarios_Oct26 
where 1=1
--pool_cut_off_date = '2026-08-31'
--and left(loan_identifier, 4) = '2269766'
and borrower_identifier = '5627062'
order by pool_cut_off_date

select * from credit_risk_playground.stg_mrt_neo_credit_risk_calculations
where 1=1
--pool_cut_off_date = '2026-08-31'
--and left(loan_identifier, 4) = '2269766'
and borrower_identifier = '5627062'
order by pool_cut_off_date, loan_identifier

SELECT * FROM credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios_Oct26
where 1=1
--pool_cut_off_date = '2026-08-31'
--and left(loan_identifier, 4) = '2269766'
and borrower_identifier = '5627062'
order by reporting_date, loan_identifier

select a.borrower_identifier, a.loan_term, a.loan_identifier, a.initial_ltpd, a.current_ltpd, a.stage as old_stage, b.stage as new_stage
from credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios_Sept26 a
left join credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios_Oct26 b
on a.reporting_date = b.reporting_date and a.loan_identifier = b.loan_identifier
where a.reporting_date = '2026-08-31'
and a.stage <> b.stage
order by 1,3





SELECT 
    borrower_identifier,
	loan_identifier, 
	loan_term,
	current_ltpd,
	initial_ltpd,
    ifrs_stage ,
    ifrs_stage_reason
FROM 
    credit_risk_playground.stg_mrt_neo_ifrs9_ecl_reporting_with_scenarios_Oct26 
WHERE 
    reporting_date = '2026-08-31'
    and borrower_identifier in (
'5481195',
'5554557',
'5465521',
'5496210',
'5573582',
'5595972',
'5571081',
'5571081'
    )
    
    
    AND loan_identifier IN (
        '2170772104', '2170856104', '2173981103', '2174754104', '2175510103', 
        '2179811103', '2183599103', '2185022102', '2194149105', '2199152103', 
        '2200016102', '2203338102', '2206173102', '2206875107', '2209846102', 
        '2210711104', '2210915103', '2216049108', '2216410106', '2216410107', 
        '2221838102', '2223112106', '2224841101', '2224841102', '2233438104', 
        '2233438105', '2239241107', '2240378102', '2241834102', '2243519102', 
        '2243637104', '2243637105', '2243637106', '2244340102', '2246409102', 
        '2247243102', '2248083102', '2251859107', '2251859108', '2252128102', 
        '2252454108', '2252454109', '2256346105', '2257174102', '2257343104', 
        '2263216103', '2263216104', '2268410101', '2269766101', '2269766102', 
        '2269782103', '2269782104', '2270069102', '2270772107', '2274361106', 
        '2275733105', '2275867101', '2275912103', '2276581101', '2276581102', 
        '2277298103', '2283330106', '2285255107', '2285255108', '2286681104', 
        '2288141104', '2288815102', '2289473103', '2290012101', '2292422101', 
        '2292422102', '2292422103', '2292422104', '2292929104', '2296108101', 
        '2296108102', '2296108103', '2296131105', '2296830102', '2299984101', 
        '2299984102', '2300066101', '2300066102', '2300337101', '2300337102', 
        '2303727101', '2303727102', '2303727103', '2303850101', '2304161101', 
        '2304161102', '2317210106', '2317210107', '2317210108', '2317210109', 
        '2317210110', '2317210111', '2317210112', '2320383105', '2320383106', 
        '2320383107', '2320979105', '2320979106', '2320979107', '2321015102', 
        '2321015103', '2332160103', '2332160106', '2332160107', '2332160108', 
        '2332903103', '2333088103', '2333088104', '2333088105', '2333088106', 
        '2334999102', '2334999103', '2334999104', '2334999105', '2337501102', 
        '2337501103', '2337501104', '2342439103', '2342439104', '2342439105', 
        '2342439106', '2345544105', '2345544107', '2345544108', '2345544109', 
        '2345544110'
    );
    
    
SELECT 
    borrower_identifier, 
    COUNT(loan_identifier) AS total_loans,
    SUM(CASE WHEN pool_identifier = '316' THEN 1 ELSE 0 END) AS pool_316_count,
    CASE WHEN SUM(CASE WHEN pool_identifier = '316' THEN 1 ELSE 0 END) > 0 THEN 'Yes' ELSE 'No' END AS has_pool_316
FROM 
    credit_risk_playground.stg_mrt_neo_esme_raw
WHERE 1=1
    AND pool_cut_off_date = '2026-08-31'
    AND borrower_identifier IN (
        '5388157', '5395047', '5395932', '5418421', '5421740', '5424553', 
        '5443269', '5443950', '5457357', '5459190', '5473932', '5483320', 
        '5483774', '5483909', '5496210', '5497062', '5513046', '5517147', 
        '5537819', '5547883', '5551819', '5562249', '5562553', '5571081', 
        '5571449', '5571529', '5573582', '5582922', '5583623', '5584429', 
        '5593802', '5595972', '5596396', '5603210', '5610528', '5612518', 
        '5627062', '5627095', '5627823', '5629522', '5641771', '5642225', 
        '5643869', '5645625', '5646367', '5660121', '5664839', '5668281', 
        '5671863', '5673507', '5675038', '5682092', '5690744', '5690796', 
        '5692493', '5692499', '5693309', '5700048', '5700670', '5712535', 
        '5712804', '5713476'
    )
GROUP BY 
    borrower_identifier
ORDER BY 
    borrower_identifier;

SELECT 
    borrower_identifier, 
    CASE 
        WHEN SUM(CASE WHEN pool_identifier = '316' THEN 1 ELSE 0 END) > 0 THEN 'Yes' 
        ELSE 'No' 
    END AS has_pool_316
FROM 
    credit_risk_playground.stg_mrt_neo_esme_raw
WHERE 1=1
    AND pool_cut_off_date = '2026-08-31'
    AND borrower_identifier IN (
        '5388157', '5388373', '5395047', '5395932', '5397737', '5399525', 
        '5418421', '5421740', '5424553', '5443269', '5443950', '5451229', 
        '5455286', '5457357', '5459190', '5465521', '5472237', '5473932', 
        '5481195', '5483320', '5483774', '5483909', '5496210', '5497062', 
        '5510006', '5513046', '5517147', '5537819', '5547883', '5551819', 
        '5554557', '5562249', '5562553', '5564345', '5569537', '5571081', 
        '5571449', '5571529', '5573582', '5582922', '5583623', '5584429', 
        '5593802', '5595972', '5596396', '5603210', '5610528', '5612518', 
        '5612689', '5623595', '5627062', '5627095', '5627823', '5629522', 
        '5641771', '5642119', '5642225', '5643869', '5645625', '5646367', 
        '5660121', '5664839', '5668281', '5671863', '5673507', '5675038', 
        '5676351', '5682092', '5683286', '5690744', '5690796', '5692493', 
        '5692499', '5693309', '5700048', '5700670', '5712535', '5712804', 
        '5713476'
    )
GROUP BY 
    borrower_identifier
ORDER BY 
    borrower_identifier;

SELECT 
    borrower_identifier, 
    COUNT(loan_identifier) AS total_loans,
    COUNT(pool_identifier) AS non_null_pool_count,
    CASE WHEN COUNT(pool_identifier) > 0 THEN 'Yes' ELSE 'No' END AS has_at_least_one_pool
FROM 
    credit_risk_playground.stg_mrt_neo_esme_raw
WHERE 1=1
    AND pool_cut_off_date = '2026-08-31'
    AND borrower_identifier IN (
        '5388157', '5395047', '5395932', '5418421', '5421740', '5424553', 
        '5443269', '5443950', '5457357', '5459190', '5473932', '5483320', 
        '5483774', '5483909', '5496210', '5497062', '5513046', '5517147', 
        '5537819', '5547883', '5551819', '5562249', '5562553', '5571081', 
        '5571449', '5571529', '5573582', '5582922', '5583623', '5584429', 
        '5593802', '5595972', '5596396', '5603210', '5610528', '5612518', 
        '5627062', '5627095', '5627823', '5629522', '5641771', '5642225', 
        '5643869', '5645625', '5646367', '5660121', '5664839', '5668281', 
        '5671863', '5673507', '5675038', '5682092', '5690744', '5690796', 
        '5692493', '5692499', '5693309', '5700048', '5700670', '5712535', 
        '5712804', '5713476'
    )
GROUP BY 
    borrower_identifier
ORDER BY 
    borrower_identifier;

select * from credit_risk_playground.mrt_insurance_flag
where nr_pers = '5617637'


select distinct nr_pers from credit_risk_playground.mrt_insurance_flag
where as_of_date < '2026-06-30'
and provided not like '%Yes%'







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





WITH report_dates AS (
    -- Set the single report date here. All tables will use this exact date.
    SELECT '2026-10-31'::DATE AS target_date
),

base_selection AS (
    -- Replaces stg_pool_selection with the specific columns from the raw tape
    SELECT 
        pool_cut_off_date, 
        loan_identifier AS loan_id, -- Aliased to link with V3 and PR downstream
        borrower_identifier, 
        pool_identifier, 
        account_status, 
        arrears_balance, 
        number_months_in_arrears, 
        current_balance, 
        deposit_amount
    FROM credit_risk_playground.stg_mrt_neo_esme_raw
    WHERE pool_cut_off_date::DATE = (SELECT target_date FROM report_dates)
    AND pool_identifier = '310'
),

ranked_loan_parts AS (
    -- Step 1: Rank each loan part per main loan number (1, 2, 3...)
    SELECT
        lp.*,
        ROW_NUMBER() OVER (
            PARTITION BY lp.loannumber
            ORDER BY lp.loanpartnumber ASC
        ) AS lp_rank
    FROM pooldownload_lp_310 lp
    WHERE CAST(lp.cut_off_date AS DATE) = (SELECT target_date FROM report_dates)
),

clean_loan_level_data AS (
    -- Step 2: Clean deposits and extra fields from LN 310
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
    WHERE CAST(ln.cut_off_date AS DATE) = (SELECT target_date FROM report_dates)
),

-- Step 3: Wrap the final output into a CTE and add the 'PR_' prefixes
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

-- Step 4: Join everything together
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

FROM base_selection stg

-- Join to the IFRS9 V3 table for CR_ variables
LEFT JOIN credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3 v3
    ON stg.loan_id = v3.instrument_id
    AND v3.reportdate = (SELECT target_date FROM report_dates)

-- Join to the processed pool download data for PR_ variables
LEFT JOIN pool_download_processed pr
    ON stg.loan_id = pr.join_loan_id;


select * from credit_risk_playground.stg_mrt_neo_esme_raw
where pool_cut_off_date = '2026-08-31'
and loan_identifier = '2209846102'

SELECT MAX(CAST(cut_off_date AS DATE)) AS max_date
    FROM pooldownload_lp_310

select * from pooldownload_ln_310 
where cut_off_date = '2026-08-31'
limit 100;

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


select etl_updated from public.pooldownload_lp_310 
GROUP BY 1
ORDER BY 1 DESC
limit 100;

SELECT * FROM public.pooldownload_ln_310 
order by etl_updated desc
LIMIT 100;


select report_date, sum(ecl) as ecl from dbt_pii.ecl_analytics
where portfolio = 'mortgage'
group by 1
order by 1 desc
limit 100;


select reportdate, sum(ecl) as ecl 
from credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3
where 1=1
--and itemno = '5517147'
--and reportdate = '2026-10-31'
group by 1
order by 1 desc
limit 100;


2026-10-31	710352.3899999995
2026-09-30	726565.1800000003
2026-08-31	713056.2799999999
2026-07-31	702363.9899999999
2026-06-30	683797.2099999995
2026-05-31	727161.86
2026-04-30	728862.2399999999
2026-03-31	813933.4899999999






select * from credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3_Nov26
where 1=1
and itemno = '5517147'
and reportdate = '2026-10-31'
limit 100;


select * from credit_risk_playground.stg_mrt_neo_esme_raw
where 1=1
--pool_cut_off_date = '2026-08-31'
--and left(loan_identifier, 4) = '2269766'
--and borrower_identifier = '5627062'
and loan_identifier IN (
    '2349114104',
    '2349114105',
    '2349114106',
    '2349114107',
    '2349114108',
    '2349114109',
    '2349114110',
    '2350633103',
    '2350633104',
    '2350633105',
    '2350633106',
    '2344544104',
    '2344544105',
    '2344947103',
    '2344947104',
    '2344947105',
    '2344947106',
    '2334077104',
    '2334077105',
    '2334077106',
    '2334077107',
    '2334077108',
    '2334077109',
    '2299178104',
    '2299802105',
    '2299802106',
    '2299802107',
    '2284832103',
    '2284832104',
    '2267663104',
    '2210848103',
    '2181883102'
)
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


SELECT distinct pool_cut_off_date FROM credit_risk_playground.stg_mrt_rabobank_raw
ORDER BY 1



WITH target_dates AS (
    -- Data mapped directly from your provided image
    SELECT 2211956 AS nr_lnng, '2024-11-07'::DATE AS target_start_date UNION ALL
    SELECT 2215891, '2024-09-10'::DATE UNION ALL
    SELECT 2256776, '2025-01-29'::DATE UNION ALL
    SELECT 2265888, '2025-06-19'::DATE UNION ALL
    SELECT 2180117, '2023-12-27'::DATE UNION ALL
    SELECT 2180224, '2024-02-15'::DATE UNION ALL
    SELECT 2246134, '2024-12-16'::DATE UNION ALL
    SELECT 2262207, '2025-02-17'::DATE UNION ALL
    SELECT 2264321, '2025-04-11'::DATE UNION ALL
    SELECT 2277158, '2025-09-24'::DATE UNION ALL
    SELECT 2295590, '2025-09-05'::DATE
)
SELECT 
    t.nr_lnng,
    t.target_start_date,
    
    -- Candidate 1: Deposit Term table (Most likely)
    term.dtm_ing_dept::DATE AS candidate_1_dtm_ing_dept,
    
    -- Candidate 2: Provisional Credit table (First payout date)
    prov.dtm_1e_uitbet_bk::DATE AS candidate_2_1e_uitbet_bk,
    
    -- Candidate 3: Available Credit table (Booking period)
    cred.min_per_bkng::DATE AS candidate_3_per_bkng

FROM target_dates t
LEFT JOIN bo_construction_deposit_deposit_term term 
    ON t.nr_lnng = term.nr_lnng 
   AND term.etl_updated::DATE BETWEEN '2026-07-13' AND '2026-07-15'

LEFT JOIN bo_construction_deposit_provisionally_available_credit prov 
    ON t.nr_lnng = prov.nr_lnng 
   AND prov.etl_updated::DATE BETWEEN '2026-07-13' AND '2026-07-15'

LEFT JOIN (
    -- Grab the earliest booking period for the deposit
    SELECT nr_lnng, MIN(per_bkng::DATE) AS min_per_bkng 
    FROM bo_construction_deposit_available_credit 
    WHERE etl_updated::DATE BETWEEN '2026-07-13' AND '2026-07-15'
    GROUP BY nr_lnng
) cred ON t.nr_lnng = cred.nr_lnng

ORDER BY t.target_start_date;




select distinct nr_lnng from bo_construction_deposit_deposit_term 
where 1=1 
--etl_updated::DATE > '2026-01-01'::DATE
and nr_lnng IN (
    2198159,
    2219915,
    2251151,
    2294804,
    2202847,
    2240804,
    2228098,
    2263593,
    2224841,
    2194931,
    2249468,
    2231333,
    2207244,
    2261016
)
order by etl_updated desc


select * from bo_construction_deposit_available_credit
where nr_lnng = 2219915
order by etl_updated desc




WITH report_dates AS (
    -- Set the single report date here. All tables will use this exact date.
    SELECT '2026-10-31'::DATE AS target_date
),

base_selection AS (
    -- Replaces stg_pool_selection with the specific columns from the raw tape
    SELECT
        pool_cut_off_date,
        loan_identifier AS loan_id, -- Aliased to link with V3 and PR downstream
        borrower_identifier,
        pool_identifier,
        account_status,
        arrears_balance,
        number_months_in_arrears,
        current_balance,
        deposit_amount
    FROM credit_risk_playground.stg_mrt_neo_esme_raw
    WHERE pool_cut_off_date::DATE = (SELECT target_date FROM report_dates)
      AND pool_identifier = '310'
),

ranked_loan_parts AS (
    -- Step 1: Rank each loan part per main loan number using exact CSV headers
    SELECT
        lp.*,
        ROW_NUMBER() OVER (
            PARTITION BY lp."Loannumber"
            ORDER BY lp."Loanpartnumber" ASC
        ) AS lp_rank
    FROM credit_risk_playground.pooldownload_lp_310_oct26 lp
    WHERE CAST(lp."Cut off date" AS DATE) = (SELECT target_date FROM report_dates)
),

clean_loan_level_data AS (
    -- Step 2: Clean deposits and extra fields using exact CSV headers with explicit decimal scale
    SELECT
        TRIM(ln."Loannumber"::VARCHAR) AS loannumber,
        CAST(ln."Cut off date" AS DATE) AS cut_off_date,

        -- Deposits (preserve decimals)
        COALESCE(
            TRY_CAST(NULLIF(TRIM(REPLACE(ln."Construction deposit"::VARCHAR, ',', '.')), '') AS DECIMAL(18, 4)),
            0::DECIMAL(18, 4)
        ) AS construction_deposit,
        COALESCE(
            TRY_CAST(NULLIF(TRIM(REPLACE(ln."Sustainability deposit"::VARCHAR, ',', '.')), '') AS DECIMAL(18, 4)),
            0::DECIMAL(18, 4)
        ) AS sustainability_deposit,

        -- Extra LN 310 columns
        ln."Guarantor type loan" AS guarantor_type_loan,
        TRY_CAST(NULLIF(TRIM(REPLACE(ln."Latest loan to market value(Balance)"::VARCHAR, ',', '.')), '') AS DECIMAL(18, 4)) AS latest_loan_to_market_value_balance,
        TRY_CAST(NULLIF(TRIM(REPLACE(ln."Latest loan to income(Balance)"::VARCHAR, ',', '.')), '') AS DECIMAL(18, 4)) AS latest_loan_to_income_balance,
        TRY_CAST(NULLIF(TRIM(REPLACE(ln."Arrears amount"::VARCHAR, ',', '.')), '') AS DECIMAL(18, 4)) AS arrears_amount

    FROM credit_risk_playground.pooldownload_ln_310_oct26 ln
    WHERE CAST(ln."Cut off date" AS DATE) = (SELECT target_date FROM report_dates)
),

-- Step 3: Wrap the final output into a CTE and add the 'PR_' prefixes
pool_download_processed AS (
    SELECT
        -- Reconstruct loan_id by concatenating loannumber and loanpartnumber
        TRIM(p."Loannumber"::VARCHAR) || TRIM(p."Loanpartnumber"::VARCHAR) AS join_loan_id,

        TRY_CAST(NULLIF(TRIM(REPLACE(p."Balance"::VARCHAR, ',', '.')), '') AS DECIMAL(18, 4)) AS PR_balance,

        -- Deposits assigned to 1st loan part with PR_ prefix
        CASE WHEN p.lp_rank = 1 THEN COALESCE(ln.construction_deposit, 0::DECIMAL(18, 4)) ELSE 0::DECIMAL(18, 4) END AS PR_construction_deposit,
        CASE WHEN p.lp_rank = 1 THEN COALESCE(ln.sustainability_deposit, 0::DECIMAL(18, 4)) ELSE 0::DECIMAL(18, 4) END AS PR_sustainability_deposit,

        -- Extra fields from LN 310 with PR_ prefix
        ln.guarantor_type_loan AS PR_guarantor_type_loan,
        ln.latest_loan_to_market_value_balance AS PR_latest_loan_to_market_value_balance,
        ln.latest_loan_to_income_balance AS PR_latest_loan_to_income_balance,
        ln.arrears_amount AS PR_arrears_amount

    FROM ranked_loan_parts p
    LEFT JOIN clean_loan_level_data ln
        ON TRIM(p."Loannumber"::VARCHAR) = ln.loannumber
       AND CAST(p."Cut off date" AS DATE) = ln.cut_off_date
)

-- Step 4: Join everything together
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

FROM base_selection stg

-- Join to the IFRS9 V3 table for CR_ variables
LEFT JOIN credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3 v3
    ON stg.loan_id = v3.instrument_id
   AND v3.reportdate = (SELECT target_date FROM report_dates)

-- Join to the processed pool download data for PR_ variables
LEFT JOIN pool_download_processed pr
    ON stg.loan_id = pr.join_loan_id;






select * from credit_risk_playground.pooldownload_lp_310_oct26 limit 100;

select * from pooldownload_lp_310 where cut_off_date = '2026-11-30'

drop table credit_risk_playground.pooldownload_lp_310_oct26;




-- code with correct

WITH report_dates AS (
    -- Set the single report date here. All tables will use this exact date.
    SELECT '2026-11-30'::DATE AS target_date
),

base_selection AS (
    -- Replaces stg_pool_selection with the specific columns from the raw tape
    SELECT
        pool_cut_off_date,
        loan_identifier AS loan_id, -- Aliased to link with V3 and PR downstream
        borrower_identifier,
        pool_identifier,
        account_status,
        arrears_balance,
        number_months_in_arrears,
        current_balance,
        deposit_amount
    FROM credit_risk_playground.stg_mrt_neo_esme_raw
    WHERE pool_cut_off_date::DATE = (SELECT target_date FROM report_dates)
      AND pool_identifier = '310'
),

ranked_loan_parts AS (
    -- Step 1: Rank each loan part per main loan number
    SELECT
        lp.*,
        ROW_NUMBER() OVER (
            PARTITION BY lp.loannumber
            ORDER BY lp.loanpartnumber ASC
        ) AS lp_rank
    FROM pooldownload_lp_310 lp
    WHERE CAST(lp.cut_off_date AS DATE) = (SELECT target_date FROM report_dates)
),

clean_loan_level_data AS (
    -- Step 2: Clean deposits and extra fields with explicit decimal scale
    SELECT
        TRIM(ln.loannumber::VARCHAR) AS loannumber,
        CAST(ln.cut_off_date AS DATE) AS cut_off_date,

        -- Deposits (preserve decimals)
        COALESCE(
            TRY_CAST(NULLIF(TRIM(REPLACE(ln.construction_deposit::VARCHAR, ',', '.')), '') AS DECIMAL(18, 4)),
            0::DECIMAL(18, 4)
        ) AS construction_deposit,
        COALESCE(
            TRY_CAST(NULLIF(TRIM(REPLACE(ln.sustainability_deposit::VARCHAR, ',', '.')), '') AS DECIMAL(18, 4)),
            0::DECIMAL(18, 4)
        ) AS sustainability_deposit,

        -- Extra LN 310 columns
        ln.guarantor_type_loan,
        TRY_CAST(NULLIF(TRIM(REPLACE(ln.latest_loan_to_market_value_balance::VARCHAR, ',', '.')), '') AS DECIMAL(18, 4)) AS latest_loan_to_market_value_balance,
        TRY_CAST(NULLIF(TRIM(REPLACE(ln.latest_loan_to_income_balance::VARCHAR, ',', '.')), '') AS DECIMAL(18, 4)) AS latest_loan_to_income_balance,
        TRY_CAST(NULLIF(TRIM(REPLACE(ln.arrears_amount::VARCHAR, ',', '.')), '') AS DECIMAL(18, 4)) AS arrears_amount

    FROM pooldownload_ln_310 ln
    WHERE CAST(ln.cut_off_date AS DATE) = (SELECT target_date FROM report_dates)
),

-- Step 3: Wrap the final output into a CTE and add the 'PR_' prefixes
pool_download_processed AS (
    SELECT
        -- Reconstruct loan_id by concatenating loannumber and loanpartnumber
        TRIM(p.loannumber::VARCHAR) || TRIM(p.loanpartnumber::VARCHAR) AS join_loan_id,

        TRY_CAST(NULLIF(TRIM(REPLACE(p.balance::VARCHAR, ',', '.')), '') AS DECIMAL(18, 4)) AS PR_balance,

        -- Deposits assigned to 1st loan part with PR_ prefix
        CASE WHEN p.lp_rank = 1 THEN COALESCE(ln.construction_deposit, 0::DECIMAL(18, 4)) ELSE 0::DECIMAL(18, 4) END AS PR_construction_deposit,
        CASE WHEN p.lp_rank = 1 THEN COALESCE(ln.sustainability_deposit, 0::DECIMAL(18, 4)) ELSE 0::DECIMAL(18, 4) END AS PR_sustainability_deposit,

        -- Extra fields from LN 310 with PR_ prefix
        ln.guarantor_type_loan AS PR_guarantor_type_loan,
        ln.latest_loan_to_market_value_balance AS PR_latest_loan_to_market_value_balance,
        ln.latest_loan_to_income_balance AS PR_latest_loan_to_income_balance,
        ln.arrears_amount AS PR_arrears_amount

    FROM ranked_loan_parts p
    LEFT JOIN clean_loan_level_data ln
        ON TRIM(p.loannumber::VARCHAR) = ln.loannumber
       AND CAST(p.cut_off_date AS DATE) = ln.cut_off_date
)

-- Step 4: Join everything together
SELECT
    stg.*,

    -- Extract and prefix V3 variables
    v3.pd AS CR_pd,
    v3.stage AS CR_stage,
    v3.ifrs_stage_reason,
    v3.dpd AS CR_dpd,

    -- Extract and prefix processed pool variables
    pr.PR_balance,
    pr.PR_construction_deposit,
    pr.PR_sustainability_deposit,
    pr.PR_guarantor_type_loan,
    pr.PR_latest_loan_to_market_value_balance,
    pr.PR_latest_loan_to_income_balance,
    pr.PR_arrears_amount

FROM base_selection stg

-- Join to the IFRS9 V3 table for CR_ variables
LEFT JOIN credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3 v3
    ON stg.loan_id = v3.instrument_id
   AND v3.reportdate = (SELECT target_date FROM report_dates)

-- Join to the processed pool download data for PR_ variables
LEFT JOIN pool_download_processed pr
    ON stg.loan_id = pr.join_loan_id;

where v3.ifrs_stage_reason = 'Lifetime PD 3 times initial';


select pool_cut_off_date, borrower_identifier,loan_identifier, baseline_ff, loan_term
from credit_risk_playground.stg_mrt_neo_credit_risk_calculations_with_scenarios 
where borrower_identifier IN (
    '5395047',
    '5418421',
    '5443269',
    '5465521',
    '5481195',
    '5483320',
    '5496210',
    '5571081',
    '5573582',
    '5584429',
    '5595972',
    '5712535'
)
and pool_cut_off_date > '2026-08-31'
order by 1,2

select reportdate, instrument_id, stage, ifrs_stage_reason, pd
from credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3
where reportdate > '2026-09-30'
and instrument_id IN (
    '2179811103',
    '2183599103',
    '2194149105',
    '2203338102',
    '2209846102',
    '2210711104',
    '2216049108',
    '2248083102',
    '2252454108',
    '2252454109',
    '2257174102',
    '2303727101',
    '2303727102',
    '2303727103',
    '2337501103',
    '2337501104'
)

WITH v3_metrics AS (
    SELECT
        CAST(ROUND(AVG(lgd)::DECIMAL(18, 6), 2) AS DECIMAL(18, 2)) AS avg_lgd,
        CAST(ROUND(AVG(pd)::DECIMAL(18, 6), 2) AS DECIMAL(18, 2)) AS avg_pd,
        CAST(ROUND((SUM(ecl)::DECIMAL(18, 6) / NULLIF(SUM(ead)::DECIMAL(18, 6), 0)), 2) AS DECIMAL(18, 2)) AS ecl_to_ead_ratio,
        CAST(ROUND(SUM(ead)::DECIMAL(18, 6), 2) AS DECIMAL(18, 2)) AS tot_bal,
        COUNT(DISTINCT itemno) AS distinct_itemno_count
    FROM credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3
    WHERE reportdate = '2026-11-30'
      AND instrument_id IN (
          '2170772104', '2170856104', '2173981103', '2174754104', '2175510103', '2181883102',
          '2185022102', '2199152103', '2200016102', '2206173102', '2206875107', '2210848103',
          '2210915103', '2216410106', '2216410107', '2221838102', '2223112106', '2224841101',
          '2233438104', '2233438105', '2239241107', '2240378102', '2243519102', '2243637104',
          '2243637105', '2243637106', '2244340102', '2246409102', '2247243102', '2251859107',
          '2251859108', '2252128102', '2256346105', '2257343104', '2263216103', '2263216104',
          '2267663104', '2268410101', '2269766101', '2269782103', '2269782104', '2270069102',
          '2270772107', '2274361106', '2275733105', '2275867101', '2275912103', '2277298103',
          '2283330106', '2284832103', '2284832104', '2285255107', '2285255108', '2286681104',
          '2288141104', '2288815102', '2289473103', '2290012101', '2292422101', '2292422102',
          '2292422103', '2292929104', '2296108101', '2296108102', '2296830102', '2299178104',
          '2299802105', '2299802106', '2299802107', '2299984101', '2300066101', '2300066102',
          '2300337101', '2300337102', '2303850101', '2304161101', '2304161102', '2317210107',
          '2317210109', '2320383105', '2320383106', '2320383107', '2320979106', '2320979107',
          '2321015103', '2332903103', '2334077104', '2334077105', '2334077106', '2334077107',
          '2334077108', '2334077109', '2334999103', '2334999104', '2334999105', '2342439104',
          '2342439105', '2342439106', '2344544105', '2344947104', '2344947105', '2344947106',
          '2345544107', '2345544108', '2345544109', '2345544110', '2349114104', '2349114105',
          '2349114106', '2349114107', '2349114108', '2349114109', '2349114110', '2350633104',
          '2350633105', '2350633106'
      )
),
esme_metrics AS (
    SELECT
        CAST(ROUND(AVG(current_loan_to_value)::DECIMAL(18, 6), 2) AS DECIMAL(18, 2)) AS cltv,
        COUNT(DISTINCT loan_identifier_old) AS num_loans
    FROM credit_risk_playground.stg_mrt_neo_esme_raw
    WHERE pool_cut_off_date = '2026-10-31'
      AND loan_identifier_old IN (
          '2170772104', '2170856104', '2173981103', '2174754104', '2175510103', '2181883102',
          '2185022102', '2199152103', '2200016102', '2206173102', '2206875107', '2210848103',
          '2210915103', '2216410106', '2216410107', '2221838102', '2223112106', '2224841101',
          '2233438104', '2233438105', '2239241107', '2240378102', '2243519102', '2243637104',
          '2243637105', '2243637106', '2244340102', '2246409102', '2247243102', '2251859107',
          '2251859108', '2252128102', '2256346105', '2257343104', '2263216103', '2263216104',
          '2267663104', '2268410101', '2269766101', '2269782103', '2269782104', '2270069102',
          '2270772107', '2274361106', '2275733105', '2275867101', '2275912103', '2277298103',
          '2283330106', '2284832103', '2284832104', '2285255107', '2285255108', '2286681104',
          '2288141104', '2288815102', '2289473103', '2290012101', '2292422101', '2292422102',
          '2292422103', '2292929104', '2296108101', '2296108102', '2296830102', '2299178104',
          '2299802105', '2299802106', '2299802107', '2299984101', '2300066101', '2300066102',
          '2300337101', '2300337102', '2303850101', '2304161101', '2304161102', '2317210107',
          '2317210109', '2320383105', '2320383106', '2320383107', '2320979106', '2320979107',
          '2321015103', '2332903103', '2334077104', '2334077105', '2334077106', '2334077107',
          '2334077108', '2334077109', '2334999103', '2334999104', '2334999105', '2342439104',
          '2342439105', '2342439106', '2344544105', '2344947104', '2344947105', '2344947106',
          '2345544107', '2345544108', '2345544109', '2345544110', '2349114104', '2349114105',
          '2349114106', '2349114107', '2349114108', '2349114109', '2349114110', '2350633104',
          '2350633105', '2350633106'
      )
)
SELECT
    v.avg_lgd,
    v.avg_pd,
    v.ecl_to_ead_ratio,
    v.tot_bal,
    v.distinct_itemno_count,
    e.cltv,
    e.num_loans
FROM v3_metrics v
CROSS JOIN esme_metrics e;


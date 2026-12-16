SELECT * FROM credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3
WHERE reportdate = '2026-11-30'
LIMIT 100;



select * from residential_real_estate_loan_nl
where substring(etl_source_file, 42, 7)::text = '2026_11'
limit 10;

select * from residential_real_estate_customer_nl
where substring(etl_source_file, 42, 7)::text = '2026_11'
limit 10;


select * from etl_reporting.rabobank_mortgages limit 10;


select * from treasury_vista_rrec
where SUBSTRING(etl_source_file, 1, 6) = '202611'
limit 100;

select loan_identifier_old
from credit_risk_playground.stg_mrt_neo_esme_raw
group by 1
having count(distinct valuation_date) > 1

WITH cleaned_raw AS (
    SELECT
        pool_cut_off_date,
        borrower_identifier,
        loan_identifier,
        valuation_date,
        original_valuation_type,
        valuation_amount,
        current_valuation_date,
        current_valuation_type,
        current_valuation_amount,
        CASE
            WHEN TRIM(CAST(pool_cut_off_date AS VARCHAR)) ~ '^\d{4}-\d{2}-\d{2}$'
            THEN CAST(TRIM(CAST(pool_cut_off_date AS VARCHAR)) AS DATE)
        END AS pool_cut_off_dt,
        CASE
            WHEN TRIM(CAST(current_valuation_date AS VARCHAR)) ~ '^\d{4}-\d{2}-\d{2}$'
            THEN CAST(TRIM(CAST(current_valuation_date AS VARCHAR)) AS DATE)
        END AS curr_val_dt
    FROM credit_risk_playground.stg_mrt_neo_esme_raw
    WHERE pool_identifier = '316'
      AND current_valuation_type IS NOT NULL
),
ranked_valuations AS (
    SELECT
        pool_cut_off_date,
        borrower_identifier,
        loan_identifier,
        valuation_date,
        original_valuation_type,
        valuation_amount,
        current_valuation_date,
        current_valuation_type,
        current_valuation_amount,
        pool_cut_off_dt,
        curr_val_dt,
        FIRST_VALUE(TRIM(CAST(current_valuation_type AS VARCHAR))) OVER (
            PARTITION BY borrower_identifier, loan_identifier
            ORDER BY pool_cut_off_dt ASC NULLS LAST, curr_val_dt ASC NULLS LAST
            ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING
        ) AS first_curr_val_type,
        FIRST_VALUE(curr_val_dt) OVER (
            PARTITION BY borrower_identifier, loan_identifier
            ORDER BY pool_cut_off_dt ASC NULLS LAST, curr_val_dt ASC NULLS LAST
            ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING
        ) AS first_curr_val_date
    FROM cleaned_raw
    WHERE pool_cut_off_dt IS NOT NULL
      AND curr_val_dt IS NOT NULL
),
flagged_entities AS (
    SELECT DISTINCT
        borrower_identifier,
        loan_identifier
    FROM ranked_valuations
    WHERE first_curr_val_type = 'FIEI'
      AND (
          TRIM(CAST(current_valuation_type AS VARCHAR)) <> first_curr_val_type
          OR curr_val_dt <> first_curr_val_date
      )
)
SELECT
    r.pool_cut_off_date,
    r.borrower_identifier,
    r.loan_identifier,
    r.valuation_date,
    r.original_valuation_type,
    r.valuation_amount,
    r.current_valuation_date,
    r.current_valuation_type,
    r.current_valuation_amount
FROM ranked_valuations r
INNER JOIN flagged_entities f
    ON r.borrower_identifier = f.borrower_identifier
   AND r.loan_identifier = f.loan_identifier
ORDER BY
    r.borrower_identifier,
    r.loan_identifier,
    r.pool_cut_off_dt,
    r.curr_val_dt;


select loan_identifier_old
from credit_risk_playground.stg_mrt_neo_esme_raw
group by 1
having count(distinct valuation_date) > 1

WITH fiei_pairs AS (
    SELECT DISTINCT
        loan_identifier_old,
        current_valuation_type,
        current_valuation_date
    FROM credit_risk_playground.stg_mrt_neo_esme_raw
    WHERE current_valuation_type = 'FIEI'
    and current_valuation_date <> 'ND5'
)
SELECT
    loan_identifier_old
FROM fiei_pairs
GROUP BY
    1
HAVING
    COUNT(*) > 1;

select pool_cut_off_date, valuation_date, borrower_identifier, original_valuation_type, valuation_amount, current_valuation_date, current_valuation_type, current_valuation_amount from credit_risk_playground.stg_mrt_neo_esme_raw
where 1=1
--and pool_cut_off_date = '2026-11-30'
and loan_identifier_old = '2243637102'
--and borrower_identifier = '5684864'
order by pool_cut_off_date
limit 100;

WITH target_loans AS (
    SELECT
        loan_identifier_old
    FROM (
        SELECT DISTINCT
            loan_identifier_old,
            current_valuation_type,
            current_valuation_date
        FROM credit_risk_playground.stg_mrt_neo_esme_raw
        WHERE current_valuation_type = 'FIEI'
          AND current_valuation_date <> 'ND5'
          AND loan_identifier_old IS NOT NULL
    ) fiei_pairs
    GROUP BY
        loan_identifier_old
    HAVING
        COUNT(*) > 1
),
loan_snapshots AS (
    SELECT DISTINCT
        r.loan_identifier_old,
        TRIM(CAST(r.pool_cut_off_date AS VARCHAR)) AS pool_cut_off_date,
        TRIM(CAST(r.current_valuation_date AS VARCHAR)) AS current_valuation_date,
        TRIM(CAST(r.current_valuation_type AS VARCHAR)) AS current_valuation_type,
        r.current_valuation_amount
    FROM credit_risk_playground.stg_mrt_neo_esme_raw r
    INNER JOIN target_loans tl
        ON r.loan_identifier_old = tl.loan_identifier_old
    WHERE r.current_valuation_type IN ('FIEI', 'IDXD')
      AND r.current_valuation_date <> 'ND5'
      AND r.current_valuation_date IS NOT NULL
      AND r.pool_cut_off_date IS NOT NULL
),
first_fiei AS (
    SELECT
        loan_identifier_old,
        MIN(current_valuation_date) AS first_fiei_val_date
    FROM loan_snapshots
    WHERE current_valuation_type = 'FIEI'
    GROUP BY
        loan_identifier_old
),
transitions AS (
    SELECT
        s.loan_identifier_old,
        s.pool_cut_off_date,
        LAG(s.current_valuation_date) OVER (
            PARTITION BY s.loan_identifier_old
            ORDER BY s.pool_cut_off_date, s.current_valuation_type, s.current_valuation_date
        ) AS prev_val_date,
        LAG(s.current_valuation_type) OVER (
            PARTITION BY s.loan_identifier_old
            ORDER BY s.pool_cut_off_date, s.current_valuation_type, s.current_valuation_date
        ) AS prev_val_type,
        LAG(s.current_valuation_amount) OVER (
            PARTITION BY s.loan_identifier_old
            ORDER BY s.pool_cut_off_date, s.current_valuation_type, s.current_valuation_date
        ) AS prev_val_amount,
        s.current_valuation_date AS curr_val_date,
        s.current_valuation_type AS curr_val_type,
        s.current_valuation_amount AS curr_val_amount,
        ff.first_fiei_val_date
    FROM loan_snapshots s
    INNER JOIN first_fiei ff
        ON s.loan_identifier_old = ff.loan_identifier_old
)
SELECT
    loan_identifier_old,
    pool_cut_off_date,
    prev_val_date AS current_valuation_date_init,
    prev_val_type AS current_valuation_type_init,
    prev_val_amount AS current_valuation_amount_init,
    curr_val_date AS current_valuation_date_nxt,
    curr_val_type AS current_valuation_type_nxt,
    curr_val_amount AS current_valuation_amount_nxt
FROM transitions
WHERE (
        (prev_val_type = 'FIEI' AND curr_val_type = 'IDXD' AND prev_val_date > first_fiei_val_date)
     OR (prev_val_type = 'IDXD' AND curr_val_type = 'FIEI' AND curr_val_date > first_fiei_val_date)
      )
ORDER BY
    loan_identifier_old,
    pool_cut_off_date;
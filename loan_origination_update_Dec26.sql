WITH loan AS (
    SELECT
        etl_updated::DATE AS etl_date,
        nr_lnng,
        bedr_cnsmptf
    FROM bo_loan_management_loan
    WHERE nr_lnng = '2284720'
      AND EXTRACT(DAY FROM etl_updated) = 1
      AND etl_updated >= DATEADD(month, -11, DATE_TRUNC('month', CURRENT_DATE))
      order by 1
),
collateral AS (
    SELECT
        etl_updated::DATE AS etl_date,
        nr_lnng,
        vlgnr_ondrpnd
    FROM bo_collateral_loan_collateral
    WHERE nr_lnng = '2284720'
      AND EXTRACT(DAY FROM etl_updated) = 1
      AND etl_updated >= DATEADD(month, -11, DATE_TRUNC('month', CURRENT_DATE))
      order by 1
),
valuation AS (
    SELECT
        etl_updated::DATE AS etl_date,
        vlgnr_ondrpnd,
        bedr_vov
    FROM bo_collaterals_collateral_valuation
    WHERE vlgnr_ondrpnd = '3922138'
      and EXTRACT(DAY FROM etl_updated) = 1
      AND etl_updated >= DATEADD(month, -11, DATE_TRUNC('month', CURRENT_DATE))
      order by 1
)
SELECT DISTINCT
    l.etl_date,
    l.nr_lnng,
    l.bedr_cnsmptf,
    v.bedr_vov
FROM loan AS l
LEFT JOIN collateral AS c
    ON l.nr_lnng = c.nr_lnng
   AND l.etl_date = c.etl_date
LEFT JOIN valuation AS v
    ON c.vlgnr_ondrpnd = v.vlgnr_ondrpnd
   AND c.etl_date = v.etl_date
ORDER BY
    l.etl_date;

    SELECT
*
    FROM bo_collaterals_collateral_valuation
    WHERE vlgnr_ondrpnd = '3922138'
--      and EXTRACT(DAY FROM etl_updated) = 1
--      AND etl_updated >= DATEADD(month, -11, DATE_TRUNC('month', CURRENT_DATE))
      order by etl_updated

      SELECT
*
    FROM bo_loan_management_loan
    WHERE nr_lnng = '2284720'
--      AND EXTRACT(DAY FROM etl_updated) = 1
--      AND etl_updated >= DATEADD(month, -11, DATE_TRUNC('month', CURRENT_DATE))
      order by etl_updated
      
      
      
      
      
      
SELECT etl_source_file, etl_updated, count(*) FROM public.neomortgages_climate_risk_assessment 
group by 1,2
LIMIT 100;
      
      
      
      
      
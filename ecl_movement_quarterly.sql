with tmp_tbl1 as (

select 
	reportdate, 
	instrument_id, 
	ead as ead_fin, 
	ecl as ecl_fin, 
	case when stage in (1,2) then 'gllp' else 'sllp' end as segment_fin
	from credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3 
	where reportdate in ('2026-09-30')

),

tmp_tbl2 as (

select 
    reportdate,
	instrument_id, 
	stage, 
	ead as ead_init, 
	ecl as ecl_init,
	case when stage in (1,2) then 'gllp' else 'sllp' end as segment_init
from credit_risk_playground.stg_mrt_ifrs9_ecl_regReporting_V3 
where reportdate in ('2026-06-30')
),

tmp_tbl3 as (

select *, coalesce(ecl_fin,0) - coalesce(ecl_init,0) as diff_ecl  from tmp_tbl1 full outer join tmp_tbl2 using(instrument_id)
)

select 
    
    segment_init,
    segment_fin,
    sum(ecl_init) as ecl_init,
    sum(ecl_fin) as ecl_fin,
    sum(ecl_fin - ecl_init) as diff_ecl,
	sum(case when diff_ecl > 0 then coalesce(diff_ecl,0) end)  as ecl_inc,
	sum(case when diff_ecl < 0 then coalesce(diff_ecl,0) end)  as ecl_decr
from tmp_tbl3
group by segment_init, segment_fin

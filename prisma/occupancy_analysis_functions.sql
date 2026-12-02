-- ====================================================================================
-- Function: public.fn_project_occupancy_analysis_from_reports
-- Description: Unified DB function that merges Occupancy Analysis projection logic
--              from BOTH public.property_box_score_monthly (summarize_by = 'property_name')
--              and public.property_resident_retention_monthly into
--              public.occupancy_transaction and public.occupancy_transaction_detail.
--
-- Usage (optional / on-demand):
--   Single property:
--     SELECT * FROM public.fn_project_occupancy_analysis_from_reports(
--       '<company_id>'::uuid,
--       '<organisation_id>'::uuid,
--       '<property_id>'::uuid,
--       2026
--     );
--
--   All active properties for a company/organisation:
--     SELECT * FROM public.fn_project_occupancy_analysis_from_reports(
--       '<company_id>'::uuid,
--       '<organisation_id>'::uuid,
--       NULL::uuid,
--       2026
--     );
-- ====================================================================================

CREATE OR REPLACE FUNCTION public.fn_project_occupancy_analysis_from_reports(
    p_company_id uuid,
    p_organisation_id uuid,
    p_property_id uuid DEFAULT NULL::uuid,
    p_budget_year integer DEFAULT NULL::integer
)
RETURNS TABLE(
    property_id uuid,
    budget_year integer,
    occupancy_transaction_id uuid,
    projected_rows integer,
    skipped_rows integer,
    total_master_rows integer
)
LANGUAGE plpgsql
AS $function$
#variable_conflict use_column
DECLARE
    v_now timestamptz := CURRENT_TIMESTAMP;
    v_prop RECORD;
    v_budget_year integer;
    v_start_month integer;
    v_tx_id uuid;
    v_total_master_rows integer := 0;
    v_projected_rows integer := 0;
    v_mapped_count integer := 0;
BEGIN
    SELECT COUNT(*)::integer
    INTO v_total_master_rows
    FROM public.occupancy_master;

    FOR v_prop IN
        SELECT
            p.id,
            p."budgetYear" AS prop_budget_year,
            p.fiscal_year_start_month
        FROM public.properties p
        WHERE p.company_id = p_company_id
          AND p.organisation_id = p_organisation_id
          AND (p_property_id IS NULL OR p.id = p_property_id)
          AND p.is_disabled = false
        ORDER BY p.id
    LOOP
        v_budget_year := COALESCE(
            p_budget_year,
            v_prop.prop_budget_year,
            EXTRACT(YEAR FROM CURRENT_DATE)::integer
        );

        v_start_month := CASE
            WHEN v_prop.fiscal_year_start_month BETWEEN 1 AND 12 THEN v_prop.fiscal_year_start_month
            ELSE 1
        END;

        -- 1. Upsert occupancy_transaction header
        INSERT INTO public.occupancy_transaction (
            property_id,
            budget_year,
            created_at,
            updated_at
        )
        VALUES (
            v_prop.id,
            v_budget_year::text,
            v_now,
            v_now
        )
        ON CONFLICT (property_id, budget_year)
        DO UPDATE SET
            updated_at = v_now
        RETURNING id INTO v_tx_id;

        -- 2. Ensure all occupancy_master rows exist in occupancy_transaction_detail
        INSERT INTO public.occupancy_transaction_detail (
            occupancy_transaction_id,
            occupancy_master_id,
            method,
            jan, feb, mar, apr, may, jun,
            jul, aug, sep, oct, nov, "dec",
            full_year
        )
        SELECT
            v_tx_id,
            om.id,
            'manual',
            NULL, NULL, NULL, NULL, NULL, NULL,
            NULL, NULL, NULL, NULL, NULL, NULL,
            NULL
        FROM public.occupancy_master om
        ON CONFLICT (occupancy_transaction_id, occupancy_master_id)
        DO NOTHING;

        -- 3. Merge Box Score + Resident Retention across the 12 fiscal slots and upsert details
        WITH fiscal_slots AS (
            SELECT
                gs AS slot_no,
                make_date(
                    v_budget_year + (((v_start_month - 1) + (gs - 1)) / 12),
                    (((v_start_month - 1) + (gs - 1)) % 12) + 1,
                    1
                ) AS cur_month,
                make_date(
                    (v_budget_year - 1) + (((v_start_month - 1) + (gs - 1)) / 12),
                    (((v_start_month - 1) + (gs - 1)) % 12) + 1,
                    1
                ) AS prior_month,
                (
                    make_date(
                        v_budget_year + (((v_start_month - 1) + (gs - 1)) / 12),
                        (((v_start_month - 1) + (gs - 1)) % 12) + 1,
                        1
                    ) - INTERVAL '1 month'
                )::date AS prev_month
            FROM generate_series(1, 12) AS gs
        ),
        date_bounds AS (
            SELECT
                LEAST(MIN(prior_month), MIN(prev_month)) AS min_month,
                MAX(cur_month) AS max_month
            FROM fiscal_slots
        ),
        box_by_month AS (
            SELECT DISTINCT ON (pbs.report_month)
                pbs.report_month,
                pbs.total_rentable_units,
                pbs.occupied_units,
                pbs.move_ins,
                pbs.move_outs,
                COALESCE(pbs.unique_visits_tours, pbs.visit_tour, pbs.new_leads) AS traffic,
                pbs.lease_completed,
                pbs.leases_expiring,
                pbs.renewals,
                CASE
                    WHEN pbs.skips IS NULL AND pbs.evictions_completed IS NULL THEN NULL
                    ELSE COALESCE(pbs.skips, 0) + COALESCE(pbs.evictions_completed, 0)
                END AS skips_evictions
            FROM public.property_box_score_monthly pbs
            CROSS JOIN date_bounds db
            WHERE pbs.company_id = p_company_id
              AND pbs.organisation_id = p_organisation_id
              AND pbs.property_id = v_prop.id
              AND lower(COALESCE(pbs.summarize_by, '')) = 'property_name'
              AND pbs.report_month >= db.min_month
              AND pbs.report_month <= db.max_month
            ORDER BY pbs.report_month, pbs.updated_at DESC
        ),
        retention_by_month AS (
            SELECT DISTINCT ON (prr.report_month)
                prr.report_month,
                prr.expiring_leases,
                prr.ntv,
                prr.renewals,
                CASE
                    WHEN prr.renewal_percentage IS NULL THEN NULL
                    WHEN ABS(prr.renewal_percentage) <= 1 THEN prr.renewal_percentage * 100
                    ELSE prr.renewal_percentage
                END AS renewal_pct
            FROM public.property_resident_retention_monthly prr
            CROSS JOIN date_bounds db
            WHERE prr.company_id = p_company_id
              AND prr.organisation_id = p_organisation_id
              AND prr.property_id = v_prop.id
              AND prr.report_month >= db.min_month
              AND prr.report_month <= db.max_month
            ORDER BY prr.report_month, prr.updated_at DESC
        ),
        slot_data AS (
            SELECT
                fs.slot_no,
                -- Current period Box Score
                cb.total_rentable_units AS cur_rentable_units,
                cb.occupied_units AS cur_occupied_units,
                cb.move_ins AS cur_move_ins,
                cb.move_outs AS cur_move_outs,
                cb.traffic AS cur_traffic,
                cb.lease_completed AS cur_lease_completed,
                cb.skips_evictions AS cur_skips_evictions,
                -- Previous month Box Score (for Beginning Occupancy)
                prevb.occupied_units AS prev_occupied_units,
                prevb.total_rentable_units AS prev_rentable_units,
                -- Prior year Box Score
                pb.total_rentable_units AS prior_rentable_units,
                pb.move_ins AS prior_move_ins,
                pb.move_outs AS prior_move_outs,
                pb.traffic AS prior_traffic,
                pb.lease_completed AS prior_lease_completed,
                pb.skips_evictions AS prior_skips_evictions,
                -- Current period Resident Retention (with Box Score fallback where appropriate)
                COALESCE(cr.expiring_leases, cb.leases_expiring) AS cur_expiring_leases,
                cr.renewal_pct AS cur_renewal_pct,
                cr.ntv AS cur_ntv,
                COALESCE(cr.renewals, cb.renewals) AS cur_renewals,
                -- Prior year Resident Retention
                COALESCE(pr.expiring_leases, pb.leases_expiring) AS prior_expiring_leases,
                pr.renewal_pct AS prior_renewal_pct
            FROM fiscal_slots fs
            LEFT JOIN box_by_month cb ON cb.report_month = fs.cur_month
            LEFT JOIN box_by_month prevb ON prevb.report_month = fs.prev_month
            LEFT JOIN box_by_month pb ON pb.report_month = fs.prior_month
            LEFT JOIN retention_by_month cr ON cr.report_month = fs.cur_month
            LEFT JOIN retention_by_month pr ON pr.report_month = fs.prior_month
        ),
        slot_metrics AS (
            SELECT
                sd.slot_no,
                sd.cur_rentable_units AS total_units,
                CASE
                    WHEN sd.prev_occupied_units IS NULL OR sd.prev_rentable_units IS NULL OR sd.prev_rentable_units = 0 THEN NULL
                    ELSE (sd.prev_occupied_units / sd.prev_rentable_units) * 100
                END AS beginning_occ_pct,
                sd.prev_occupied_units AS beginning_occ_units,
                sd.cur_move_ins AS move_ins,
                sd.cur_move_outs AS move_outs,
                sd.cur_occupied_units AS ending_occ_units,
                CASE
                    WHEN sd.cur_occupied_units IS NULL OR sd.cur_rentable_units IS NULL OR sd.cur_rentable_units = 0 THEN NULL
                    ELSE (sd.cur_occupied_units / sd.cur_rentable_units) * 100
                END AS ending_occ_pct,
                sd.cur_traffic AS traffic,
                CASE
                    WHEN sd.cur_lease_completed IS NULL OR sd.cur_traffic IS NULL OR sd.cur_traffic = 0 THEN NULL
                    ELSE (sd.cur_lease_completed / sd.cur_traffic) * 100
                END AS net_closing_pct,
                CASE
                    WHEN sd.cur_move_ins IS NULL OR sd.cur_rentable_units IS NULL OR sd.cur_rentable_units = 0 THEN NULL
                    ELSE (sd.cur_move_ins / sd.cur_rentable_units) * 100
                END AS pct_total_move_ins,
                sd.cur_expiring_leases AS lease_expirations,
                sd.prior_expiring_leases AS ly_lease_expirations,
                sd.cur_renewal_pct AS renewal_pct,
                sd.cur_ntv AS non_renewals,
                sd.cur_skips_evictions AS skips_evictions_other,
                CASE
                    WHEN sd.cur_move_outs IS NULL OR sd.cur_rentable_units IS NULL OR sd.cur_rentable_units = 0 THEN NULL
                    ELSE (sd.cur_move_outs / sd.cur_rentable_units) * 100
                END AS pct_total_move_outs,
                -- Cumulative YTD Turnover % (Budget Year)
                CASE
                    WHEN SUM(sd.cur_move_outs) OVER (ORDER BY sd.slot_no ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) IS NULL
                      OR AVG(sd.cur_rentable_units) OVER (ORDER BY sd.slot_no ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) IS NULL
                      OR AVG(sd.cur_rentable_units) OVER (ORDER BY sd.slot_no ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) = 0
                    THEN NULL
                    ELSE (
                        SUM(sd.cur_move_outs) OVER (ORDER BY sd.slot_no ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)
                        / AVG(sd.cur_rentable_units) OVER (ORDER BY sd.slot_no ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)
                    ) * 100
                END AS turnover_budget_year,
                -- Cumulative YTD Turnover % (Prior Year)
                CASE
                    WHEN SUM(sd.prior_move_outs) OVER (ORDER BY sd.slot_no ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) IS NULL
                      OR AVG(sd.prior_rentable_units) OVER (ORDER BY sd.slot_no ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) IS NULL
                      OR AVG(sd.prior_rentable_units) OVER (ORDER BY sd.slot_no ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) = 0
                    THEN NULL
                    ELSE (
                        SUM(sd.prior_move_outs) OVER (ORDER BY sd.slot_no ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)
                        / AVG(sd.prior_rentable_units) OVER (ORDER BY sd.slot_no ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)
                    ) * 100
                END AS turnover_prior_year,
                sd.cur_renewals AS renewals,
                sd.prior_move_ins AS ly_actual_move_ins,
                sd.prior_move_outs AS ly_actual_move_outs,
                sd.prior_skips_evictions AS prior_skips_evictions,
                sd.prior_traffic AS prior_traffic,
                CASE
                    WHEN sd.prior_lease_completed IS NULL OR sd.prior_traffic IS NULL OR sd.prior_traffic = 0 THEN NULL
                    ELSE (sd.prior_lease_completed / sd.prior_traffic) * 100
                END AS prior_net_closing_pct,
                sd.prior_renewal_pct AS prior_renewal_pct
            FROM slot_data sd
        ),
        unpivoted_metrics AS (
            SELECT slot_no, metric_name, metric_val, fy_strategy
            FROM slot_metrics sm
            CROSS JOIN LATERAL (
                VALUES
                    -- Occupancy Summary
                    ('total units',                           sm.total_units,            'avg'),
                    ('beginning occ. - %',                    sm.beginning_occ_pct,      'avg'),
                    ('beginning occ. - units input',          sm.beginning_occ_units,    'avg'),
                    ('beginning occ. - units',                sm.beginning_occ_units,    'avg'),
                    ('move-ins',                              sm.move_ins,               'sum'),
                    ('move-outs',                             sm.move_outs,              'sum'),
                    ('ending occupancy - units',              sm.ending_occ_units,       'avg'),
                    ('ending occupancy - %',                  sm.ending_occ_pct,         'avg'),
                    -- Move-In Detail
                    ('traffic',                               sm.traffic,                'sum'),
                    ('net closing %',                         sm.net_closing_pct,        'avg'),
                    ('total move-ins',                        sm.move_ins,               'sum'),
                    ('% total move-ins',                      sm.pct_total_move_ins,     'avg'),
                    ('ly actual move-ins',                    sm.ly_actual_move_ins,     'sum'),
                    -- Move-Out Detail
                    ('lease expirations',                     sm.lease_expirations,      'sum'),
                    ('ly lease expirations',                  sm.ly_lease_expirations,   'sum'),
                    ('ly actual lease expiration',            sm.ly_lease_expirations,   'sum'),
                    ('% renewals',                            sm.renewal_pct,            'avg'),
                    ('renewal %',                             sm.renewal_pct,            'avg'),
                    ('ly actual % renewals',                  sm.prior_renewal_pct,      'avg'),
                    ('non-renewals',                          sm.non_renewals,           'sum'),
                    ('skips, evictions and others',           sm.skips_evictions_other,  'sum'),
                    ('skips, evictions, other',               sm.skips_evictions_other,  'sum'),
                    ('ly actual skips, evictions and others', sm.prior_skips_evictions,  'sum'),
                    ('ly actual move-outs',                   sm.ly_actual_move_outs,    'sum'),
                    ('total move-outs',                       sm.move_outs,              'sum'),
                    ('% total move-outs',                     sm.pct_total_move_outs,    'avg'),
                    ('turnover % - budget year',              sm.turnover_budget_year,   'last'),
                    ('turnover % - prior year',               sm.turnover_prior_year,    'last'),
                    -- Historical Comparison
                    ('renewals',                              sm.renewals,               'sum'),
                    ('skips, evictions - budget year',        sm.skips_evictions_other,  'sum'),
                    ('skips, evictions - prior year',         sm.prior_skips_evictions,  'sum'),
                    ('traffic - budget year',                 sm.traffic,                'sum'),
                    ('traffic - prior year',                  sm.prior_traffic,          'sum'),
                    ('net closing % - budget year',           sm.net_closing_pct,        'avg'),
                    ('net closing % - prior year',            sm.prior_net_closing_pct,  'avg'),
                    ('lease expirations - budget year',       sm.lease_expirations,      'sum'),
                    ('lease expirations - prior year',        sm.ly_lease_expirations,   'sum'),
                    ('renewal % - budget year',               sm.renewal_pct,            'avg'),
                    ('renewal % - prior year',                sm.prior_renewal_pct,      'avg')
            ) AS v(metric_name, metric_val, fy_strategy)
        ),
        pivoted_metrics AS (
            SELECT
                um.metric_name,
                ROUND(MAX(um.metric_val) FILTER (WHERE um.slot_no = 1),  4)::numeric(18, 4) AS jan,
                ROUND(MAX(um.metric_val) FILTER (WHERE um.slot_no = 2),  4)::numeric(18, 4) AS feb,
                ROUND(MAX(um.metric_val) FILTER (WHERE um.slot_no = 3),  4)::numeric(18, 4) AS mar,
                ROUND(MAX(um.metric_val) FILTER (WHERE um.slot_no = 4),  4)::numeric(18, 4) AS apr,
                ROUND(MAX(um.metric_val) FILTER (WHERE um.slot_no = 5),  4)::numeric(18, 4) AS may,
                ROUND(MAX(um.metric_val) FILTER (WHERE um.slot_no = 6),  4)::numeric(18, 4) AS jun,
                ROUND(MAX(um.metric_val) FILTER (WHERE um.slot_no = 7),  4)::numeric(18, 4) AS jul,
                ROUND(MAX(um.metric_val) FILTER (WHERE um.slot_no = 8),  4)::numeric(18, 4) AS aug,
                ROUND(MAX(um.metric_val) FILTER (WHERE um.slot_no = 9),  4)::numeric(18, 4) AS sep,
                ROUND(MAX(um.metric_val) FILTER (WHERE um.slot_no = 10), 4)::numeric(18, 4) AS oct,
                ROUND(MAX(um.metric_val) FILTER (WHERE um.slot_no = 11), 4)::numeric(18, 4) AS nov,
                ROUND(MAX(um.metric_val) FILTER (WHERE um.slot_no = 12), 4)::numeric(18, 4) AS "dec",
                ROUND(
                    CASE MIN(um.fy_strategy)
                        WHEN 'avg'  THEN AVG(um.metric_val)
                        WHEN 'last' THEN (ARRAY_AGG(um.metric_val ORDER BY um.slot_no DESC) FILTER (WHERE um.metric_val IS NOT NULL))[1]
                        ELSE SUM(um.metric_val)
                    END,
                    4
                )::numeric(18, 4) AS full_year
            FROM unpivoted_metrics um
            GROUP BY um.metric_name
        ),
        upserted AS (
            INSERT INTO public.occupancy_transaction_detail (
                occupancy_transaction_id,
                occupancy_master_id,
                method,
                jan, feb, mar, apr, may, jun,
                jul, aug, sep, oct, nov, "dec",
                full_year
            )
            SELECT
                v_tx_id,
                om.id,
                'manual',
                pm.jan, pm.feb, pm.mar, pm.apr, pm.may, pm.jun,
                pm.jul, pm.aug, pm.sep, pm.oct, pm.nov, pm."dec",
                pm.full_year
            FROM pivoted_metrics pm
            INNER JOIN public.occupancy_master om
                ON lower(trim(om.description_name)) = pm.metric_name
            ON CONFLICT (occupancy_transaction_id, occupancy_master_id)
            DO UPDATE SET
                method = 'manual',
                jan = EXCLUDED.jan,
                feb = EXCLUDED.feb,
                mar = EXCLUDED.mar,
                apr = EXCLUDED.apr,
                may = EXCLUDED.may,
                jun = EXCLUDED.jun,
                jul = EXCLUDED.jul,
                aug = EXCLUDED.aug,
                sep = EXCLUDED.sep,
                oct = EXCLUDED.oct,
                nov = EXCLUDED.nov,
                "dec" = EXCLUDED."dec",
                full_year = EXCLUDED.full_year
            RETURNING occupancy_master_id
        )
        SELECT COUNT(*)::integer INTO v_projected_rows FROM upserted;

        v_mapped_count := GREATEST(v_total_master_rows - v_projected_rows, 0);

        property_id := v_prop.id;
        budget_year := v_budget_year;
        occupancy_transaction_id := v_tx_id;
        projected_rows := v_projected_rows;
        skipped_rows := v_mapped_count;
        total_master_rows := v_total_master_rows;
        RETURN NEXT;
    END LOOP;

    RETURN;
END;
$function$;

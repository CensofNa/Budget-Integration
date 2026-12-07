-- ======================================================================================
-- ENTRATA BUDGET EXPORT & UPDATE FUNCTIONS
-- Supports budget scopes: 'OPERATING' (default), 'CAPEX', 'ALL'
-- ======================================================================================

CREATE OR REPLACE FUNCTION public.fn_get_entrata_budget_common_data(
    p_property_id uuid,
    p_fiscal_year integer,
    p_format text DEFAULT 'CREATE',
    p_budget_scope text DEFAULT 'OPERATING'
)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_result jsonb;
BEGIN
    WITH property_info AS (
      SELECT 
        p.id AS property_id,
        p.company_id,
        p.organisation_id,
        COALESCE(p.property_code, '') AS property_code,
        p.property_name,
        COALESCE(p.owner_name, '') AS owner_name,
        p.coa_template_id,
        pb.fiscal_year AS budget_fiscal_year,
        pb.source_budget_id,
        pb.budget_name,
        pb.budget_status_type_id,
        pb.is_default,
        pb.fiscal_start_date,
        pb.fiscal_end_date
      FROM public.properties p
      LEFT JOIN LATERAL (
        SELECT pb_inner.*
        FROM public.property_budgets pb_inner
        WHERE pb_inner.property_id = p.id
        ORDER BY CASE WHEN pb_inner.fiscal_year = p_fiscal_year THEN 0 ELSE 1 END, pb_inner.fiscal_year DESC
        LIMIT 1
      ) pb ON true
      WHERE p.id = p_property_id
      LIMIT 1
    ),
    property_rehab AS (
      SELECT 
        ru.rehab_month,
        COALESCE(ru.rehab_increase_rent, 0)::numeric AS increase_rent,
        COALESCE(ru.jan_units, 0) AS u1,
        COALESCE(ru.feb_units, 0) AS u2,
        COALESCE(ru.mar_units, 0) AS u3,
        COALESCE(ru.apr_units, 0) AS u4,
        COALESCE(ru.may_units, 0) AS u5,
        COALESCE(ru.jun_units, 0) AS u6,
        COALESCE(ru.jul_units, 0) AS u7,
        COALESCE(ru.aug_units, 0) AS u8,
        COALESCE(ru.sep_units, 0) AS u9,
        COALESCE(ru.oct_units, 0) AS u10,
        COALESCE(ru.nov_units, 0) AS u11,
        COALESCE(ru.dec_units, 0) AS u12
      FROM public.rehab_units ru
      JOIN property_info pi ON pi.property_id = ru.property_id
      JOIN public.properties p ON p.id = pi.property_id
      WHERE ru.fiscal_year = p_fiscal_year
        AND p.property_operating_type::text <> 'LEASE_UP'
    ),
    rehab_cohorts AS (
      SELECT 
        increase_rent,
        -- Month 1 (Jan): cohorts where start + rehab_month <= 1
        (CASE WHEN 1 >= 1 + rehab_month THEN u1 ELSE 0 END) AS c1,
        -- Month 2 (Feb): cohorts where start + rehab_month <= 2
        (CASE WHEN 2 >= 1 + rehab_month THEN u1 ELSE 0 END +
         CASE WHEN 2 >= 2 + rehab_month THEN u2 ELSE 0 END) AS c2,
        -- Month 3 (Mar)
        (CASE WHEN 3 >= 1 + rehab_month THEN u1 ELSE 0 END +
         CASE WHEN 3 >= 2 + rehab_month THEN u2 ELSE 0 END +
         CASE WHEN 3 >= 3 + rehab_month THEN u3 ELSE 0 END) AS c3,
        -- Month 4 (Apr)
        (CASE WHEN 4 >= 1 + rehab_month THEN u1 ELSE 0 END +
         CASE WHEN 4 >= 2 + rehab_month THEN u2 ELSE 0 END +
         CASE WHEN 4 >= 3 + rehab_month THEN u3 ELSE 0 END +
         CASE WHEN 4 >= 4 + rehab_month THEN u4 ELSE 0 END) AS c4,
        -- Month 5 (May)
        (CASE WHEN 5 >= 1 + rehab_month THEN u1 ELSE 0 END +
         CASE WHEN 5 >= 2 + rehab_month THEN u2 ELSE 0 END +
         CASE WHEN 5 >= 3 + rehab_month THEN u3 ELSE 0 END +
         CASE WHEN 5 >= 4 + rehab_month THEN u4 ELSE 0 END +
         CASE WHEN 5 >= 5 + rehab_month THEN u5 ELSE 0 END) AS c5,
        -- Month 6 (Jun)
        (CASE WHEN 6 >= 1 + rehab_month THEN u1 ELSE 0 END +
         CASE WHEN 6 >= 2 + rehab_month THEN u2 ELSE 0 END +
         CASE WHEN 6 >= 3 + rehab_month THEN u3 ELSE 0 END +
         CASE WHEN 6 >= 4 + rehab_month THEN u4 ELSE 0 END +
         CASE WHEN 6 >= 5 + rehab_month THEN u5 ELSE 0 END +
         CASE WHEN 6 >= 6 + rehab_month THEN u6 ELSE 0 END) AS c6,
        -- Month 7 (Jul)
        (CASE WHEN 7 >= 1 + rehab_month THEN u1 ELSE 0 END +
         CASE WHEN 7 >= 2 + rehab_month THEN u2 ELSE 0 END +
         CASE WHEN 7 >= 3 + rehab_month THEN u3 ELSE 0 END +
         CASE WHEN 7 >= 4 + rehab_month THEN u4 ELSE 0 END +
         CASE WHEN 7 >= 5 + rehab_month THEN u5 ELSE 0 END +
         CASE WHEN 7 >= 6 + rehab_month THEN u6 ELSE 0 END +
         CASE WHEN 7 >= 7 + rehab_month THEN u7 ELSE 0 END) AS c7,
        -- Month 8 (Aug)
        (CASE WHEN 8 >= 1 + rehab_month THEN u1 ELSE 0 END +
         CASE WHEN 8 >= 2 + rehab_month THEN u2 ELSE 0 END +
         CASE WHEN 8 >= 3 + rehab_month THEN u3 ELSE 0 END +
         CASE WHEN 8 >= 4 + rehab_month THEN u4 ELSE 0 END +
         CASE WHEN 8 >= 5 + rehab_month THEN u5 ELSE 0 END +
         CASE WHEN 8 >= 6 + rehab_month THEN u6 ELSE 0 END +
         CASE WHEN 8 >= 7 + rehab_month THEN u7 ELSE 0 END +
         CASE WHEN 8 >= 8 + rehab_month THEN u8 ELSE 0 END) AS c8,
        -- Month 9 (Sep)
        (CASE WHEN 9 >= 1 + rehab_month THEN u1 ELSE 0 END +
         CASE WHEN 9 >= 2 + rehab_month THEN u2 ELSE 0 END +
         CASE WHEN 9 >= 3 + rehab_month THEN u3 ELSE 0 END +
         CASE WHEN 9 >= 4 + rehab_month THEN u4 ELSE 0 END +
         CASE WHEN 9 >= 5 + rehab_month THEN u5 ELSE 0 END +
         CASE WHEN 9 >= 6 + rehab_month THEN u6 ELSE 0 END +
         CASE WHEN 9 >= 7 + rehab_month THEN u7 ELSE 0 END +
         CASE WHEN 9 >= 8 + rehab_month THEN u8 ELSE 0 END +
         CASE WHEN 9 >= 9 + rehab_month THEN u9 ELSE 0 END) AS c9,
        -- Month 10 (Oct)
        (CASE WHEN 10 >= 1 + rehab_month THEN u1 ELSE 0 END +
         CASE WHEN 10 >= 2 + rehab_month THEN u2 ELSE 0 END +
         CASE WHEN 10 >= 3 + rehab_month THEN u3 ELSE 0 END +
         CASE WHEN 10 >= 4 + rehab_month THEN u4 ELSE 0 END +
         CASE WHEN 10 >= 5 + rehab_month THEN u5 ELSE 0 END +
         CASE WHEN 10 >= 6 + rehab_month THEN u6 ELSE 0 END +
         CASE WHEN 10 >= 7 + rehab_month THEN u7 ELSE 0 END +
         CASE WHEN 10 >= 8 + rehab_month THEN u8 ELSE 0 END +
         CASE WHEN 10 >= 9 + rehab_month THEN u9 ELSE 0 END +
         CASE WHEN 10 >= 10 + rehab_month THEN u10 ELSE 0 END) AS c10,
        -- Month 11 (Nov)
        (CASE WHEN 11 >= 1 + rehab_month THEN u1 ELSE 0 END +
         CASE WHEN 11 >= 2 + rehab_month THEN u2 ELSE 0 END +
         CASE WHEN 11 >= 3 + rehab_month THEN u3 ELSE 0 END +
         CASE WHEN 11 >= 4 + rehab_month THEN u4 ELSE 0 END +
         CASE WHEN 11 >= 5 + rehab_month THEN u5 ELSE 0 END +
         CASE WHEN 11 >= 6 + rehab_month THEN u6 ELSE 0 END +
         CASE WHEN 11 >= 7 + rehab_month THEN u7 ELSE 0 END +
         CASE WHEN 11 >= 8 + rehab_month THEN u8 ELSE 0 END +
         CASE WHEN 11 >= 9 + rehab_month THEN u9 ELSE 0 END +
         CASE WHEN 11 >= 10 + rehab_month THEN u10 ELSE 0 END +
         CASE WHEN 11 >= 11 + rehab_month THEN u11 ELSE 0 END) AS c11,
        -- Month 12 (Dec)
        (CASE WHEN 12 >= 1 + rehab_month THEN u1 ELSE 0 END +
         CASE WHEN 12 >= 2 + rehab_month THEN u2 ELSE 0 END +
         CASE WHEN 12 >= 3 + rehab_month THEN u3 ELSE 0 END +
         CASE WHEN 12 >= 4 + rehab_month THEN u4 ELSE 0 END +
         CASE WHEN 12 >= 5 + rehab_month THEN u5 ELSE 0 END +
         CASE WHEN 12 >= 6 + rehab_month THEN u6 ELSE 0 END +
         CASE WHEN 12 >= 7 + rehab_month THEN u7 ELSE 0 END +
         CASE WHEN 12 >= 8 + rehab_month THEN u8 ELSE 0 END +
         CASE WHEN 12 >= 9 + rehab_month THEN u9 ELSE 0 END +
         CASE WHEN 12 >= 10 + rehab_month THEN u10 ELSE 0 END +
         CASE WHEN 12 >= 11 + rehab_month THEN u11 ELSE 0 END +
         CASE WHEN 12 >= 12 + rehab_month THEN u12 ELSE 0 END) AS c12
      FROM property_rehab
    ),
    rehab_lift_aggregated AS (
      SELECT 
        '41100'::varchar AS account_code,
        COALESCE(SUM(c1 * increase_rent), 0) AS jan_amount,
        COALESCE(SUM(c2 * increase_rent), 0) AS feb_amount,
        COALESCE(SUM(c3 * increase_rent), 0) AS mar_amount,
        COALESCE(SUM(c4 * increase_rent), 0) AS apr_amount,
        COALESCE(SUM(c5 * increase_rent), 0) AS may_amount,
        COALESCE(SUM(c6 * increase_rent), 0) AS jun_amount,
        COALESCE(SUM(c7 * increase_rent), 0) AS jul_amount,
        COALESCE(SUM(c8 * increase_rent), 0) AS aug_amount,
        COALESCE(SUM(c9 * increase_rent), 0) AS sep_amount,
        COALESCE(SUM(c10 * increase_rent), 0) AS oct_amount,
        COALESCE(SUM(c11 * increase_rent), 0) AS nov_amount,
        COALESCE(SUM(c12 * increase_rent), 0) AS dec_amount,
        COALESCE(SUM((c1 + c2 + c3 + c4 + c5 + c6 + c7 + c8 + c9 + c10 + c11 + c12) * increase_rent), 0) AS full_year_amount
      FROM rehab_cohorts
    ),
    screen_lines AS (
      SELECT
        sl.coa_id,
        COALESCE(root_coa.account_code, sl.account_code)::varchar AS mapped_account_code,
        sl.account_code::varchar AS account_code,
        sl.account_name::varchar AS account_name,
        sl.type_name::varchar AS type_name,
        sl.head_name::varchar AS head_name,
        sl.group_name::varchar AS group_name,
        (COALESCE(sl.jan_amount, 0) + CASE WHEN upper(p_budget_scope) IN ('OPERATING', 'ALL') AND sl.account_code = '41100' THEN COALESCE(rla.jan_amount, 0) ELSE 0 END) AS jan_amount,
        (COALESCE(sl.feb_amount, 0) + CASE WHEN upper(p_budget_scope) IN ('OPERATING', 'ALL') AND sl.account_code = '41100' THEN COALESCE(rla.feb_amount, 0) ELSE 0 END) AS feb_amount,
        (COALESCE(sl.mar_amount, 0) + CASE WHEN upper(p_budget_scope) IN ('OPERATING', 'ALL') AND sl.account_code = '41100' THEN COALESCE(rla.mar_amount, 0) ELSE 0 END) AS mar_amount,
        (COALESCE(sl.apr_amount, 0) + CASE WHEN upper(p_budget_scope) IN ('OPERATING', 'ALL') AND sl.account_code = '41100' THEN COALESCE(rla.apr_amount, 0) ELSE 0 END) AS apr_amount,
        (COALESCE(sl.may_amount, 0) + CASE WHEN upper(p_budget_scope) IN ('OPERATING', 'ALL') AND sl.account_code = '41100' THEN COALESCE(rla.may_amount, 0) ELSE 0 END) AS may_amount,
        (COALESCE(sl.jun_amount, 0) + CASE WHEN upper(p_budget_scope) IN ('OPERATING', 'ALL') AND sl.account_code = '41100' THEN COALESCE(rla.jun_amount, 0) ELSE 0 END) AS jun_amount,
        (COALESCE(sl.jul_amount, 0) + CASE WHEN upper(p_budget_scope) IN ('OPERATING', 'ALL') AND sl.account_code = '41100' THEN COALESCE(rla.jul_amount, 0) ELSE 0 END) AS jul_amount,
        (COALESCE(sl.aug_amount, 0) + CASE WHEN upper(p_budget_scope) IN ('OPERATING', 'ALL') AND sl.account_code = '41100' THEN COALESCE(rla.aug_amount, 0) ELSE 0 END) AS aug_amount,
        (COALESCE(sl.sep_amount, 0) + CASE WHEN upper(p_budget_scope) IN ('OPERATING', 'ALL') AND sl.account_code = '41100' THEN COALESCE(rla.sep_amount, 0) ELSE 0 END) AS sep_amount,
        (COALESCE(sl.oct_amount, 0) + CASE WHEN upper(p_budget_scope) IN ('OPERATING', 'ALL') AND sl.account_code = '41100' THEN COALESCE(rla.oct_amount, 0) ELSE 0 END) AS oct_amount,
        (COALESCE(sl.nov_amount, 0) + CASE WHEN upper(p_budget_scope) IN ('OPERATING', 'ALL') AND sl.account_code = '41100' THEN COALESCE(rla.nov_amount, 0) ELSE 0 END) AS nov_amount,
        (COALESCE(sl.dec_amount, 0) + CASE WHEN upper(p_budget_scope) IN ('OPERATING', 'ALL') AND sl.account_code = '41100' THEN COALESCE(rla.dec_amount, 0) ELSE 0 END) AS dec_amount,
        (COALESCE(sl.full_year_amount, 0) + CASE WHEN upper(p_budget_scope) IN ('OPERATING', 'ALL') AND sl.account_code = '41100' THEN COALESCE(rla.full_year_amount, 0) ELSE 0 END) AS full_year_amount
      FROM property_info pi
      CROSS JOIN LATERAL public.fn_get_profit_loss_screen_lines(
        pi.company_id,
        pi.organisation_id,
        pi.property_id,
        p_fiscal_year,
        'BUDGET',
        true,
        ARRAY['Accounts Receivable', 'Cash', 'Fixed Assets']::text[]
      ) sl
      LEFT JOIN rehab_lift_aggregated rla ON rla.account_code = sl.account_code
      LEFT JOIN public.coa_template_overrides cto
        ON cto.template_id = pi.coa_template_id
       AND (cto.coa_id = sl.coa_id OR cto.account_code = sl.account_code)
       AND cto.is_active = true
       AND cto.mapped_default_coa_id IS NOT NULL
      LEFT JOIN public.chart_of_accounts root_coa
        ON root_coa.coa_id = cto.mapped_default_coa_id
      WHERE (
        upper(p_budget_scope) IN ('OPERATING', 'ALL')
        OR (
          upper(p_budget_scope) = 'CAPEX'
          AND (
            sl.type_name = 'Assets'
            OR sl.group_name IN ('Fixed Assets', 'Cash', 'Accounts Receivable')
          )
        )
      )
    ),
    all_coa_lines AS (
      SELECT 
        COALESCE(ga_direct.account_number, ga_mapped.account_number, sl.account_code) AS account_code,
        COALESCE(ga_direct.account_name, ga_mapped.account_name, sl.account_name) AS account_name,
        COALESCE(ga_direct.source_gl_account_id, ga_mapped.source_gl_account_id) AS source_gl_account_id,
        sl.jan_amount,
        sl.feb_amount,
        sl.mar_amount,
        sl.apr_amount,
        sl.may_amount,
        sl.jun_amount,
        sl.jul_amount,
        sl.aug_amount,
        sl.sep_amount,
        sl.oct_amount,
        sl.nov_amount,
        sl.dec_amount,
        sl.full_year_amount
      FROM screen_lines sl
      CROSS JOIN property_info pi
      LEFT JOIN LATERAL (
        SELECT ga_inner.source_gl_account_id, ga_inner.account_number, ga_inner.account_name
        FROM public.gl_accounts ga_inner
        LEFT JOIN public.gl_trees gt ON gt.id = ga_inner.gl_tree_id
        WHERE ga_inner.company_id = pi.company_id
          AND ga_inner.organisation_id = pi.organisation_id
          AND ga_inner.account_number = sl.account_code
          AND ga_inner.status = 'Enabled'
        ORDER BY 
          CASE
            WHEN LOWER(TRIM(pi.owner_name)) = 'livano' THEN
              CASE
                WHEN gt.tree_name = 'LIV' THEN 0
                WHEN COALESCE(gt.is_master_gl_tree, false) = true OR gt.tree_name = 'Master GL Tree' THEN 1
                ELSE 2
              END
            ELSE
              CASE
                WHEN COALESCE(gt.is_master_gl_tree, false) = true OR gt.tree_name = 'Master GL Tree' THEN 0
                ELSE 1
              END
          END,
          CASE WHEN LOWER(ga_inner.account_name) = LOWER(sl.account_name) THEN 0 ELSE 1 END,
          ga_inner.updated_at DESC
        LIMIT 1
      ) ga_direct ON true
      LEFT JOIN LATERAL (
        SELECT ga_inner.source_gl_account_id, ga_inner.account_number, ga_inner.account_name
        FROM public.gl_accounts ga_inner
        LEFT JOIN public.gl_trees gt ON gt.id = ga_inner.gl_tree_id
        WHERE ga_direct.source_gl_account_id IS NULL
          AND sl.mapped_account_code <> sl.account_code
          AND ga_inner.company_id = pi.company_id
          AND ga_inner.organisation_id = pi.organisation_id
          AND ga_inner.account_number = sl.mapped_account_code
          AND ga_inner.status = 'Enabled'
        ORDER BY 
          CASE
            WHEN LOWER(TRIM(pi.owner_name)) = 'livano' THEN
              CASE
                WHEN gt.tree_name = 'LIV' THEN 0
                WHEN COALESCE(gt.is_master_gl_tree, false) = true OR gt.tree_name = 'Master GL Tree' THEN 1
                ELSE 2
              END
            ELSE
              CASE
                WHEN COALESCE(gt.is_master_gl_tree, false) = true OR gt.tree_name = 'Master GL Tree' THEN 0
                ELSE 1
              END
          END,
          CASE WHEN LOWER(ga_inner.account_name) = LOWER(sl.account_name) THEN 0 ELSE 1 END,
          ga_inner.updated_at DESC
        LIMIT 1
      ) ga_mapped ON true
      WHERE sl.account_code IS NOT NULL 
        AND sl.account_code <> ''
        AND COALESCE(ga_direct.source_gl_account_id, ga_mapped.source_gl_account_id) IS NOT NULL
    ),
    deduped_gl_lines AS (
      SELECT 
        acl.source_gl_account_id,
        (ARRAY_AGG(acl.account_code ORDER BY (acl.full_year_amount <> 0) DESC, acl.account_code ASC))[1] AS account_code,
        (ARRAY_AGG(acl.account_name ORDER BY (acl.full_year_amount <> 0) DESC, acl.account_code ASC))[1] AS account_name,
        SUM(acl.jan_amount) AS jan_amount,
        SUM(acl.feb_amount) AS feb_amount,
        SUM(acl.mar_amount) AS mar_amount,
        SUM(acl.apr_amount) AS apr_amount,
        SUM(acl.may_amount) AS may_amount,
        SUM(acl.jun_amount) AS jun_amount,
        SUM(acl.jul_amount) AS jul_amount,
        SUM(acl.aug_amount) AS aug_amount,
        SUM(acl.sep_amount) AS sep_amount,
        SUM(acl.oct_amount) AS oct_amount,
        SUM(acl.nov_amount) AS nov_amount,
        SUM(acl.dec_amount) AS dec_amount,
        SUM(acl.full_year_amount) AS full_year_amount
      FROM all_coa_lines acl
      GROUP BY acl.source_gl_account_id
    ),
    formatted_gl_accounts AS (
      SELECT 
        jsonb_agg(
          jsonb_build_object(
            'id', 
            CASE 
              WHEN dgl.source_gl_account_id ~ '^[0-9]+$' THEN to_jsonb(dgl.source_gl_account_id::bigint) 
              WHEN dgl.source_gl_account_id IS NOT NULL THEN to_jsonb(dgl.source_gl_account_id) 
              ELSE to_jsonb(dgl.account_code)
            END,
            'accountNumber', dgl.account_code,
            'accountName', dgl.account_name,
            'budgetMonths', 
            CASE 
              WHEN upper(p_format) = 'UPDATE' THEN
                jsonb_build_object(
                  'budgetMonth', jsonb_build_array(
                    jsonb_build_object('month', '01/' || p_fiscal_year, 'amount', dgl.jan_amount),
                    jsonb_build_object('month', '02/' || p_fiscal_year, 'amount', dgl.feb_amount),
                    jsonb_build_object('month', '03/' || p_fiscal_year, 'amount', dgl.mar_amount),
                    jsonb_build_object('month', '04/' || p_fiscal_year, 'amount', dgl.apr_amount),
                    jsonb_build_object('month', '05/' || p_fiscal_year, 'amount', dgl.may_amount),
                    jsonb_build_object('month', '06/' || p_fiscal_year, 'amount', dgl.jun_amount),
                    jsonb_build_object('month', '07/' || p_fiscal_year, 'amount', dgl.jul_amount),
                    jsonb_build_object('month', '08/' || p_fiscal_year, 'amount', dgl.aug_amount),
                    jsonb_build_object('month', '09/' || p_fiscal_year, 'amount', dgl.sep_amount),
                    jsonb_build_object('month', '10/' || p_fiscal_year, 'amount', dgl.oct_amount),
                    jsonb_build_object('month', '11/' || p_fiscal_year, 'amount', dgl.nov_amount),
                    jsonb_build_object('month', '12/' || p_fiscal_year, 'amount', dgl.dec_amount)
                  )
                )
              ELSE
                jsonb_build_array(
                  jsonb_build_object('budgetMonth', '01/' || p_fiscal_year, 'amount', dgl.jan_amount),
                  jsonb_build_object('budgetMonth', '02/' || p_fiscal_year, 'amount', dgl.feb_amount),
                  jsonb_build_object('budgetMonth', '03/' || p_fiscal_year, 'amount', dgl.mar_amount),
                  jsonb_build_object('budgetMonth', '04/' || p_fiscal_year, 'amount', dgl.apr_amount),
                  jsonb_build_object('budgetMonth', '05/' || p_fiscal_year, 'amount', dgl.may_amount),
                  jsonb_build_object('budgetMonth', '06/' || p_fiscal_year, 'amount', dgl.jun_amount),
                  jsonb_build_object('budgetMonth', '07/' || p_fiscal_year, 'amount', dgl.jul_amount),
                  jsonb_build_object('budgetMonth', '08/' || p_fiscal_year, 'amount', dgl.aug_amount),
                  jsonb_build_object('budgetMonth', '09/' || p_fiscal_year, 'amount', dgl.sep_amount),
                  jsonb_build_object('budgetMonth', '10/' || p_fiscal_year, 'amount', dgl.oct_amount),
                  jsonb_build_object('budgetMonth', '11/' || p_fiscal_year, 'amount', dgl.nov_amount),
                  jsonb_build_object('budgetMonth', '12/' || p_fiscal_year, 'amount', dgl.dec_amount)
                )
            END
          )
          ORDER BY dgl.account_code ASC
        ) AS gl_accounts_json,
        COALESCE(SUM(dgl.full_year_amount), 0) AS total_budget_amount
      FROM deduped_gl_lines dgl
    )
    SELECT 
      jsonb_build_object(
        'propertyId', pi.property_id,
        'propertyCode', pi.property_code,
        'propertyName', pi.property_name,
        'fiscalYear', p_fiscal_year,
        'budgetScope', upper(p_budget_scope),
        'budgetName', COALESCE(
          CASE WHEN pi.budget_fiscal_year = p_fiscal_year THEN pi.budget_name ELSE NULL END,
          pi.property_name || ' ' || p_fiscal_year || CASE WHEN upper(p_budget_scope) = 'CAPEX' THEN ' Capex' ELSE '' END
        ),
        'sourceBudgetId', pi.source_budget_id,
        'fiscalStartMonth', '01/' || p_fiscal_year,
        'fiscalEndMonth', '12/' || p_fiscal_year,
        'budgetStatusTypeId', COALESCE(pi.budget_status_type_id::text, '3'),
        'isDefault', COALESCE(pi.is_default::text, '0'),
        'fiscalStartDate', COALESCE(to_char(pi.fiscal_start_date, 'MM/DD/YYYY'), '01/01/' || p_fiscal_year),
        'fiscalEndDate', COALESCE(to_char(pi.fiscal_end_date, 'MM/DD/YYYY'), '12/31/' || p_fiscal_year),
        'budgetTotal', fga.total_budget_amount,
        'glAccounts', fga.gl_accounts_json
      ) INTO v_result
    FROM property_info pi
    CROSS JOIN formatted_gl_accounts fga;

    RETURN v_result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_generate_entrata_send_budgets_json(
    p_property_id uuid,
    p_fiscal_year integer,
    p_include_envelope boolean DEFAULT true,
    p_budget_scope text DEFAULT 'OPERATING'
)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_common jsonb;
    v_budgets_obj jsonb;
    v_result jsonb;
BEGIN
    v_common := public.fn_get_entrata_budget_common_data(p_property_id, p_fiscal_year, 'CREATE', p_budget_scope);
    
    IF v_common IS NULL OR v_common->'glAccounts' IS NULL THEN
        RETURN NULL;
    END IF;

    v_budgets_obj := jsonb_build_object(
      'budgets', jsonb_build_object(
        'budget', jsonb_build_array(
          jsonb_build_object(
            'budgetName', v_common->>'budgetName',
            'fiscalStartMonth', v_common->>'fiscalStartMonth',
            'fiscalEndMonth', v_common->>'fiscalEndMonth',
            'budgetStatusTypeId', v_common->>'budgetStatusTypeId',
            'isDefault', v_common->>'isDefault',
            'fiscalStartDate', v_common->>'fiscalStartDate',
            'fiscalEndDate', v_common->>'fiscalEndDate',
            'fiscalYear', v_common->>'fiscalYear',
            'budgetTotal', v_common->>'budgetTotal',
            'glAccounts', jsonb_build_object(
              'glAccount', v_common->'glAccounts'
            )
          )
        )
      )
    );

    IF p_include_envelope THEN
      v_result := jsonb_build_object(
        'auth', jsonb_build_object('type', 'apikey'),
        'requestId', (v_common->>'propertyCode') || '_' || (EXTRACT(EPOCH FROM clock_timestamp()) * 1000)::bigint::text,
        'method', jsonb_build_object(
          'name', 'sendBudgets',
          'version', 'r1',
          'params', jsonb_build_object(
            'propertyId', v_common->>'propertyCode'
          ) || v_budgets_obj
        )
      );
    ELSE
      v_result := jsonb_build_object(
        'propertyId', v_common->>'propertyCode'
      ) || v_budgets_obj;
    END IF;

    RETURN v_result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_generate_entrata_update_budgets_json(
    p_property_id uuid,
    p_fiscal_year integer,
    p_budget_id text DEFAULT NULL::text,
    p_include_envelope boolean DEFAULT true,
    p_budget_scope text DEFAULT 'OPERATING'
)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_common jsonb;
    v_target_budget_id bigint;
    v_budgets_obj jsonb;
    v_result jsonb;
BEGIN
    v_common := public.fn_get_entrata_budget_common_data(p_property_id, p_fiscal_year, 'UPDATE', p_budget_scope);
    
    IF v_common IS NULL OR v_common->'glAccounts' IS NULL THEN
        RETURN NULL;
    END IF;

    -- Resolve budgetId: prioritize explicit param, then sourceBudgetId from DB, fallback to 9692
    v_target_budget_id := COALESCE(
      NULLIF(p_budget_id, '')::bigint,
      NULLIF(v_common->>'sourceBudgetId', '')::bigint,
      9692
    );

    v_budgets_obj := jsonb_build_object(
      'budgets', jsonb_build_object(
        'budget', jsonb_build_array(
          jsonb_build_object(
            'budgetId', v_target_budget_id,
            'glAccounts', jsonb_build_object(
              'glAccount', v_common->'glAccounts'
            )
          )
        )
      )
    );

    IF p_include_envelope THEN
      v_result := jsonb_build_object(
        'auth', jsonb_build_object('type', 'apikey'),
        'requestId', (v_common->>'propertyCode') || '_' || (EXTRACT(EPOCH FROM clock_timestamp()) * 1000)::bigint::text,
        'method', jsonb_build_object(
          'name', 'updateBudgets',
          'version', 'r1',
          'params', jsonb_build_object(
            'propertyId', v_common->>'propertyCode'
          ) || v_budgets_obj
        )
      );
    ELSE
      v_result := jsonb_build_object(
        'propertyId', v_common->>'propertyCode'
      ) || v_budgets_obj;
    END IF;

    RETURN v_result;
END;
$function$;

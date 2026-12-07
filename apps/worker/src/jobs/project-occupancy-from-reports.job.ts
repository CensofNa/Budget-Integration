import { prisma } from "@budget-integration/database";
import { createLogger } from "@budget-integration/integration-core";

const logger = createLogger("rent-details-service", prisma);

export interface ProjectOccupancyFromReportsInput {
  companyId: string;
  organisationId: string;
  integrationSourceId: string;
  propertyId: string;
  budgetYear: number;
  updateReforecast?: boolean;
  reforecastPostMonth?: string;
  /**
   * Optional flag to project Box Score & Resident Retention data into
   * Occupancy Analysis tables (occupancy_transaction / occupancy_transaction_detail)
   * via public.fn_project_occupancy_analysis_from_reports.
   *
   * Defaults to false (temporarily disabled unless explicitly requested).
   */
  projectOccupancyAnalysis?: boolean;
}

type DbProjectionRow = {
  property_id: string;
  budget_year: number;
  occupancy_transaction_id: string;
  projected_rows: number;
  skipped_rows: number;
  total_master_rows: number;
};

export async function projectOccupancyFromReportsJob(
  input: ProjectOccupancyFromReportsInput,
): Promise<{
  projectedRows: number;
  skippedRows: number;
  totalMasterRows: number;
  occupancyAnalysisProjected: boolean;
}> {
  // 1. Optional: Sync actuals to Occupancy Reforecast via DB function
  if (input.updateReforecast === true) {
    try {
      await prisma.$queryRawUnsafe(
        `SELECT * FROM public.fn_sync_box_score_to_reforecast($1::uuid, $2::uuid, $3::uuid, $4::integer, $5::varchar)`,
        input.companyId,
        input.organisationId,
        input.propertyId,
        input.budgetYear,
        input.reforecastPostMonth ?? null
      );
      await logger.info(
        `Successfully synced actuals to occupancy reforecast via fn_sync_box_score_to_reforecast for property ${input.propertyId}`,
        {
          action: "SYNC_BOX_SCORE_REFORECAST_SUCCESS",
          entityName: "Occupancy",
          companyId: input.companyId,
          organisationId: input.organisationId,
          contextJson: {
            propertyId: input.propertyId,
            budgetYear: input.budgetYear,
            reforecastPostMonth: input.reforecastPostMonth ?? null
          }
        }
      );
    } catch (reforecastErr) {
      await logger.error(
        `Failed to sync actuals to occupancy reforecast for property ${input.propertyId}`,
        reforecastErr,
        {
          action: "SYNC_BOX_SCORE_REFORECAST_FAILED",
          entityName: "Occupancy",
          companyId: input.companyId,
          organisationId: input.organisationId,
          contextJson: {
            propertyId: input.propertyId,
            budgetYear: input.budgetYear
          }
        }
      );
    }
  }

  // 2. Optional: Project into Occupancy Analysis tables via unified DB function
  //    Temporarily stopped by default — only executes when projectOccupancyAnalysis === true.
  if (input.projectOccupancyAnalysis !== true) {
    await logger.info(
      `Skipping Occupancy Analysis projection for property ${input.propertyId} (budgetYear=${input.budgetYear}); projectOccupancyAnalysis is not enabled`,
      {
        action: "PROJECT_OCCUPANCY_ANALYSIS_SKIPPED",
        entityName: "Occupancy",
        companyId: input.companyId,
        organisationId: input.organisationId,
        integrationSourceId: input.integrationSourceId,
        contextJson: {
          propertyId: input.propertyId,
          budgetYear: input.budgetYear,
          projectOccupancyAnalysis: false
        }
      }
    );

    return {
      projectedRows: 0,
      skippedRows: 0,
      totalMasterRows: 0,
      occupancyAnalysisProjected: false
    };
  }

  const rows = await prisma.$queryRawUnsafe<DbProjectionRow[]>(
    `SELECT * FROM public.fn_project_occupancy_analysis_from_reports($1::uuid, $2::uuid, $3::uuid, $4::integer)`,
    input.companyId,
    input.organisationId,
    input.propertyId,
    input.budgetYear
  );

  const summary = rows[0];
  const projectedRows = Number(summary?.projected_rows ?? 0);
  const skippedRows = Number(summary?.skipped_rows ?? 0);
  const totalMasterRows = Number(summary?.total_master_rows ?? 0);

  return {
    projectedRows,
    skippedRows,
    totalMasterRows,
    occupancyAnalysisProjected: true
  };
}

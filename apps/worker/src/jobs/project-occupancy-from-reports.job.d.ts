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
export declare function projectOccupancyFromReportsJob(input: ProjectOccupancyFromReportsInput): Promise<{
    projectedRows: number;
    skippedRows: number;
    totalMasterRows: number;
    occupancyAnalysisProjected: boolean;
}>;
//# sourceMappingURL=project-occupancy-from-reports.job.d.ts.map
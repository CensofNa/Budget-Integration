import { type LogLevel } from "@budget-integration/integration-core";
import { SyncReportDataRequestDto } from "@budget-integration/domain-rent";
export declare class RentDetailsSyncController {
    getHealth(): Promise<{
        status: string;
        service: string;
        domain: string;
        timestamp: string;
    }>;
    getLogs(page?: string, limit?: string, level?: LogLevel, service?: string, entityName?: string, action?: string, search?: string, syncRunId?: string, companyId?: string, startDate?: string, endDate?: string): Promise<import("@budget-integration/integration-core").PaginatedLogsResult<any>>;
    syncBoxScore(body: SyncReportDataRequestDto): Promise<{
        queued: boolean;
        jobId: string | undefined;
        entityName: string;
    }>;
    syncResidentRetention(body: SyncReportDataRequestDto): Promise<{
        queued: boolean;
        jobId: string | undefined;
        entityName: string;
    }>;
    projectOccupancy(body: {
        companyId: string;
        organisationId: string;
        integrationSourceId: string;
        propertyId: string;
        budgetYear: number;
        updateReforecast?: boolean;
        reforecastPostMonth?: string;
        projectOccupancyAnalysis?: boolean;
    }): Promise<{
        queued: boolean;
        jobId: string | undefined;
        entityName: string;
    }>;
    syncBoxScoreDirect(body: SyncReportDataRequestDto, queryAutoTransform?: string, queryChainResidentRetention?: string): Promise<{
        success: boolean;
        reportCode: string;
        syncRunId: string;
        reportRunId: string;
        recordsReceived: number;
        recordsStaged: number;
        recordsPendingTransform: number;
        transformed: boolean;
        transformResult: {
            transformed: number;
            failed: number;
        } | null;
        residentRetentionResult: {
            syncRunId: string;
            reportRunId: string;
            recordsReceived: number;
            recordsStaged: number;
            recordsPendingTransform: number;
            transformResult: {
                transformed: number;
                failed: number;
            } | null;
        } | null;
        occupancyProjections: {
            propertyCode: string;
            propertyId: string;
            budgetYear: number;
            projectedRows: number;
            skippedRows: number;
            totalMasterRows: number;
            occupancyAnalysisProjected: boolean;
        }[];
    }>;
    syncResidentRetentionDirect(body: SyncReportDataRequestDto, queryAutoTransform?: string): Promise<{
        success: boolean;
        reportCode: string;
        syncRunId: string;
        reportRunId: string;
        recordsReceived: number;
        recordsStaged: number;
        recordsPendingTransform: number;
        transformed: boolean;
        transformResult: {
            transformed: number;
            failed: number;
        } | null;
        occupancyProjections: {
            propertyCode: string;
            propertyId: string;
            budgetYear: number;
            projectedRows: number;
            skippedRows: number;
            totalMasterRows: number;
            occupancyAnalysisProjected: boolean;
        }[];
    }>;
    projectOccupancyDirect(body: {
        companyId: string;
        organisationId: string;
        integrationSourceId: string;
        propertyId: string;
        budgetYear: number;
        updateReforecast?: boolean;
        reforecastPostMonth?: string;
        projectOccupancyAnalysis?: boolean;
    }): Promise<{
        projectedRows: number;
        skippedRows: number;
        totalMasterRows: number;
        occupancyAnalysisProjected: boolean;
        success: boolean;
        entityName: string;
        propertyId: string;
        budgetYear: number;
    }>;
}
//# sourceMappingURL=rent-details-sync.controller.d.ts.map
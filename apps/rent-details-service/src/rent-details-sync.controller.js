var __decorate = (this && this.__decorate) || function (decorators, target, key, desc) {
    var c = arguments.length, r = c < 3 ? target : desc === null ? desc = Object.getOwnPropertyDescriptor(target, key) : desc, d;
    if (typeof Reflect === "object" && typeof Reflect.decorate === "function") r = Reflect.decorate(decorators, target, key, desc);
    else for (var i = decorators.length - 1; i >= 0; i--) if (d = decorators[i]) r = (c < 3 ? d(r) : c > 3 ? d(target, key, r) : d(target, key)) || r;
    return c > 3 && r && Object.defineProperty(target, key, r), r;
};
var __metadata = (this && this.__metadata) || function (k, v) {
    if (typeof Reflect === "object" && typeof Reflect.metadata === "function") return Reflect.metadata(k, v);
};
var __param = (this && this.__param) || function (paramIndex, decorator) {
    return function (target, key) { decorator(target, key, paramIndex); }
};
import { Body, Controller, Get, HttpException, HttpStatus, Post, Query } from "@nestjs/common";
import { ApiOperation, ApiQuery, ApiTags } from "@nestjs/swagger";
import { prisma } from "@budget-integration/database";
import { syncReportDataQueue, projectOccupancyFromReportsQueue, createLogger, getPaginatedLogs } from "@budget-integration/integration-core";
import { SyncReportDataRequestDto } from "@budget-integration/domain-rent";
import { syncEntrataReportDataJob } from "../../worker/src/jobs/sync-entrata-report-data.job.js";
import { transformStagedReportDataJob } from "../../worker/src/jobs/transform-staged-report-data.job.js";
import { projectOccupancyFromReportsJob } from "../../worker/src/jobs/project-occupancy-from-reports.job.js";
const logger = createLogger("rent-details-service", prisma);
function extractErrorInfo(error) {
    let statusCode = 500;
    let errorMessage = "Unknown error occurred during sync";
    if (error && typeof error === "object" && "isAxiosError" in error) {
        const axiosErr = error;
        statusCode = axiosErr.response?.status ?? 502;
        errorMessage =
            axiosErr.response?.data?.response?.error?.message ??
                axiosErr.response?.data?.message ??
                axiosErr.message;
    }
    else if (error instanceof Error) {
        errorMessage = error.message;
    }
    return { statusCode, errorMessage };
}
async function runOptionalOccupancyProjections(input) {
    if (input.projectOccupancyAnalysis !== true && input.updateReforecast !== true) {
        return [];
    }
    const results = [];
    for (const propertyCode of input.propertyCodes) {
        const numericId = Number.parseInt(propertyCode, 10);
        const property = await prisma.property.findFirst({
            where: {
                companyId: input.companyId,
                organisationId: input.organisationId,
                isDisabled: false,
                OR: [
                    { code: propertyCode },
                    ...(Number.isInteger(numericId) && numericId > 0 ? [{ externalId: numericId }] : [])
                ]
            },
            select: {
                id: true,
                budgetYear: true
            }
        });
        if (!property)
            continue;
        const budgetYear = input.fiscalYear ?? property.budgetYear ?? new Date().getUTCFullYear();
        const projection = await projectOccupancyFromReportsJob({
            companyId: input.companyId,
            organisationId: input.organisationId,
            integrationSourceId: input.integrationSourceId,
            propertyId: property.id,
            budgetYear,
            ...(input.updateReforecast !== undefined ? { updateReforecast: input.updateReforecast } : {}),
            ...(input.reforecastPostMonth ? { reforecastPostMonth: input.reforecastPostMonth } : {}),
            ...(input.projectOccupancyAnalysis !== undefined
                ? { projectOccupancyAnalysis: input.projectOccupancyAnalysis }
                : {})
        });
        results.push({
            propertyCode,
            propertyId: property.id,
            budgetYear,
            ...projection
        });
    }
    return results;
}
let RentDetailsSyncController = class RentDetailsSyncController {
    async getHealth() {
        await logger.info("Health check ping received", {
            action: "HEALTH_CHECK"
        });
        return {
            status: "ok",
            service: "rent-details-service",
            domain: "RENT_DETAILS_DOMAIN",
            timestamp: new Date().toISOString()
        };
    }
    async getLogs(page, limit, level, service, entityName, action, search, syncRunId, companyId, startDate, endDate) {
        const pageNum = page ? Math.max(1, parseInt(page, 10)) : 1;
        const limitNum = limit ? Math.min(100, Math.max(1, parseInt(limit, 10))) : 20;
        const resolvedService = service && service.toLowerCase() === "all" ? undefined : (service ?? "rent-details-service");
        return getPaginatedLogs(prisma, {
            page: pageNum,
            limit: limitNum,
            ...(level ? { level } : {}),
            ...(resolvedService ? { service: resolvedService } : {}),
            ...(entityName ? { entityName } : {}),
            ...(action ? { action } : {}),
            ...(search ? { search } : {}),
            ...(syncRunId ? { syncRunId } : {}),
            ...(companyId ? { companyId } : {}),
            ...(startDate ? { startDate: new Date(startDate) } : {}),
            ...(endDate ? { endDate: new Date(endDate) } : {})
        });
    }
    async syncBoxScore(body) {
        const propertyCount = body.propertyIds?.length ?? 0;
        await logger.info(`Queueing Entrata Box Score report sync [properties=${propertyCount > 0 ? propertyCount : "all"}]`, {
            action: "SYNC_BOX_SCORE_REQUEST",
            entityName: "ReportData",
            companyId: body.companyId,
            organisationId: body.organisationId,
            integrationSourceId: body.integrationSourceId,
            contextJson: {
                reportCode: "box_score",
                propertyCount,
                ...(body.propertyIds ? { propertyIds: body.propertyIds } : {}),
                ...(body.fiscalYear !== undefined ? { fiscalYear: body.fiscalYear } : {}),
                ...(body.updateReforecast !== undefined ? { updateReforecast: body.updateReforecast } : {}),
                ...(body.reforecastPostMonth ? { reforecastPostMonth: body.reforecastPostMonth } : {}),
                ...(body.projectOccupancyAnalysis !== undefined ? { projectOccupancyAnalysis: body.projectOccupancyAnalysis } : {})
            }
        });
        try {
            const job = await syncReportDataQueue.add("sync-entrata-report-data", {
                companyId: body.companyId,
                organisationId: body.organisationId,
                integrationSourceId: body.integrationSourceId,
                entityName: "ReportData",
                reportCode: "box_score",
                ...(body.reportName ? { reportName: body.reportName } : {}),
                ...(body.reportVersion ? { reportVersion: body.reportVersion } : {}),
                ...(body.methodVersion ? { methodVersion: body.methodVersion } : {}),
                ...(body.filters ? { filters: body.filters } : {}),
                ...(body.propertyIds ? { propertyIds: body.propertyIds } : {}),
                ...(body.fiscalYear ? { fiscalYear: body.fiscalYear } : {}),
                ...(body.includePriorYear !== undefined ? { includePriorYear: body.includePriorYear } : {}),
                ...(body.periodStart ? { periodStart: body.periodStart } : {}),
                ...(body.periodEnd ? { periodEnd: body.periodEnd } : {}),
                ...(body.updateFiscalConfig !== undefined ? { updateFiscalConfig: body.updateFiscalConfig } : {}),
                ...(body.updateReforecast !== undefined ? { updateReforecast: body.updateReforecast } : {}),
                ...(body.reforecastPostMonth ? { reforecastPostMonth: body.reforecastPostMonth } : {}),
                ...(body.projectOccupancyAnalysis !== undefined ? { projectOccupancyAnalysis: body.projectOccupancyAnalysis } : {})
            }, {
                attempts: 3,
                backoff: {
                    type: "exponential",
                    delay: 5000
                },
                removeOnComplete: 100,
                removeOnFail: 1000
            });
            const jobId = job.id ? String(job.id) : undefined;
            await logger.info(`Entrata Box Score sync job queued [jobId=${jobId ?? "none"}]`, {
                action: "SYNC_BOX_SCORE_QUEUED",
                entityName: "ReportData",
                jobId,
                companyId: body.companyId,
                organisationId: body.organisationId,
                integrationSourceId: body.integrationSourceId
            });
            return {
                queued: true,
                jobId,
                entityName: "ReportData"
            };
        }
        catch (error) {
            await logger.error("Failed to enqueue Entrata Box Score sync job", error, {
                action: "SYNC_BOX_SCORE_FAILED",
                entityName: "ReportData",
                companyId: body.companyId,
                organisationId: body.organisationId,
                integrationSourceId: body.integrationSourceId
            });
            throw error;
        }
    }
    async syncResidentRetention(body) {
        const propertyCount = body.propertyIds?.length ?? 0;
        await logger.info(`Queueing Entrata Resident Retention report sync [properties=${propertyCount > 0 ? propertyCount : "all"}]`, {
            action: "SYNC_RESIDENT_RETENTION_REQUEST",
            entityName: "ReportData",
            companyId: body.companyId,
            organisationId: body.organisationId,
            integrationSourceId: body.integrationSourceId,
            contextJson: {
                reportCode: "resident_retention",
                propertyCount,
                ...(body.propertyIds ? { propertyIds: body.propertyIds } : {}),
                ...(body.fiscalYear !== undefined ? { fiscalYear: body.fiscalYear } : {}),
                ...(body.updateReforecast !== undefined ? { updateReforecast: body.updateReforecast } : {}),
                ...(body.reforecastPostMonth ? { reforecastPostMonth: body.reforecastPostMonth } : {}),
                ...(body.projectOccupancyAnalysis !== undefined ? { projectOccupancyAnalysis: body.projectOccupancyAnalysis } : {})
            }
        });
        try {
            const job = await syncReportDataQueue.add("sync-entrata-report-data", {
                companyId: body.companyId,
                organisationId: body.organisationId,
                integrationSourceId: body.integrationSourceId,
                entityName: "ReportData",
                reportCode: "resident_retention",
                ...(body.reportName ? { reportName: body.reportName } : {}),
                ...(body.reportVersion ? { reportVersion: body.reportVersion } : {}),
                ...(body.methodVersion ? { methodVersion: body.methodVersion } : {}),
                ...(body.filters ? { filters: body.filters } : {}),
                ...(body.propertyIds ? { propertyIds: body.propertyIds } : {}),
                ...(body.fiscalYear ? { fiscalYear: body.fiscalYear } : {}),
                ...(body.includePriorYear !== undefined ? { includePriorYear: body.includePriorYear } : {}),
                ...(body.periodStart ? { periodStart: body.periodStart } : {}),
                ...(body.periodEnd ? { periodEnd: body.periodEnd } : {}),
                ...(body.updateFiscalConfig !== undefined ? { updateFiscalConfig: body.updateFiscalConfig } : {}),
                ...(body.updateReforecast !== undefined ? { updateReforecast: body.updateReforecast } : {}),
                ...(body.reforecastPostMonth ? { reforecastPostMonth: body.reforecastPostMonth } : {}),
                ...(body.projectOccupancyAnalysis !== undefined ? { projectOccupancyAnalysis: body.projectOccupancyAnalysis } : {})
            }, {
                attempts: 3,
                backoff: {
                    type: "exponential",
                    delay: 5000
                },
                removeOnComplete: 100,
                removeOnFail: 1000
            });
            const jobId = job.id ? String(job.id) : undefined;
            await logger.info(`Entrata Resident Retention sync job queued [jobId=${jobId ?? "none"}]`, {
                action: "SYNC_RESIDENT_RETENTION_QUEUED",
                entityName: "ReportData",
                jobId,
                companyId: body.companyId,
                organisationId: body.organisationId,
                integrationSourceId: body.integrationSourceId
            });
            return {
                queued: true,
                jobId,
                entityName: "ReportData"
            };
        }
        catch (error) {
            await logger.error("Failed to enqueue Entrata Resident Retention sync job", error, {
                action: "SYNC_RESIDENT_RETENTION_FAILED",
                entityName: "ReportData",
                companyId: body.companyId,
                organisationId: body.organisationId,
                integrationSourceId: body.integrationSourceId
            });
            throw error;
        }
    }
    async projectOccupancy(body) {
        await logger.info(`Queueing occupancy projection for property ${body.propertyId} (budgetYear: ${body.budgetYear})`, {
            action: "PROJECT_OCCUPANCY_REQUEST",
            entityName: "Occupancy",
            companyId: body.companyId,
            organisationId: body.organisationId,
            integrationSourceId: body.integrationSourceId,
            contextJson: {
                propertyId: body.propertyId,
                budgetYear: body.budgetYear,
                projectOccupancyAnalysis: body.projectOccupancyAnalysis ?? false,
                updateReforecast: body.updateReforecast ?? false
            }
        });
        try {
            const job = await projectOccupancyFromReportsQueue.add("project-occupancy-from-reports", {
                companyId: body.companyId,
                organisationId: body.organisationId,
                integrationSourceId: body.integrationSourceId,
                entityName: "Occupancy",
                propertyId: body.propertyId,
                budgetYear: body.budgetYear,
                ...(body.updateReforecast !== undefined ? { updateReforecast: body.updateReforecast } : {}),
                ...(body.reforecastPostMonth ? { reforecastPostMonth: body.reforecastPostMonth } : {}),
                ...(body.projectOccupancyAnalysis !== undefined ? { projectOccupancyAnalysis: body.projectOccupancyAnalysis } : {})
            }, {
                attempts: 3,
                backoff: {
                    type: "exponential",
                    delay: 10000
                },
                removeOnComplete: 100,
                removeOnFail: 1000
            });
            const jobId = job.id ? String(job.id) : undefined;
            await logger.info(`Occupancy projection job queued [jobId=${jobId ?? "none"}]`, {
                action: "PROJECT_OCCUPANCY_QUEUED",
                entityName: "Occupancy",
                jobId,
                companyId: body.companyId,
                organisationId: body.organisationId,
                integrationSourceId: body.integrationSourceId
            });
            return {
                queued: true,
                jobId,
                entityName: "Occupancy"
            };
        }
        catch (error) {
            await logger.error("Failed to enqueue occupancy projection job", error, {
                action: "PROJECT_OCCUPANCY_FAILED",
                entityName: "Occupancy",
                companyId: body.companyId,
                organisationId: body.organisationId,
                integrationSourceId: body.integrationSourceId,
                contextJson: {
                    propertyId: body.propertyId,
                    budgetYear: body.budgetYear
                }
            });
            throw error;
        }
    }
    async syncBoxScoreDirect(body, queryAutoTransform, queryChainResidentRetention) {
        const autoTransform = queryAutoTransform !== "false";
        const chainResidentRetention = queryChainResidentRetention === "true";
        await logger.info("Received request to synchronously sync Entrata box_score", {
            action: "SYNC_BOX_SCORE_DIRECT_REQUEST",
            entityName: "ReportData",
            companyId: body.companyId,
            organisationId: body.organisationId,
            integrationSourceId: body.integrationSourceId,
            contextJson: {
                reportCode: "box_score",
                autoTransform,
                chainResidentRetention,
                propertyCount: body.propertyIds?.length ?? 0,
                ...(body.fiscalYear !== undefined ? { fiscalYear: body.fiscalYear } : {})
            }
        });
        try {
            const syncResult = await syncEntrataReportDataJob({
                companyId: body.companyId,
                organisationId: body.organisationId,
                integrationSourceId: body.integrationSourceId,
                reportCode: "box_score",
                ...(body.filters ? { filters: body.filters } : {}),
                ...(body.propertyIds && body.propertyIds.length > 0 ? { propertyIds: body.propertyIds } : {}),
                ...(body.fiscalYear !== undefined ? { fiscalYear: body.fiscalYear } : {}),
                ...(body.includePriorYear !== undefined ? { includePriorYear: body.includePriorYear } : {}),
                ...(body.periodStart ? { periodStart: body.periodStart } : {}),
                ...(body.periodEnd ? { periodEnd: body.periodEnd } : {}),
                ...(body.updateFiscalConfig !== undefined ? { updateFiscalConfig: body.updateFiscalConfig } : {})
            });
            let transformResult = null;
            if (autoTransform && syncResult.recordsPendingTransform > 0) {
                transformResult = await transformStagedReportDataJob({
                    companyId: syncResult.companyId,
                    organisationId: syncResult.organisationId,
                    integrationSourceId: syncResult.integrationSourceId,
                    syncRunId: syncResult.syncRunId,
                    reportRunId: syncResult.reportRunId,
                    reportCode: syncResult.reportCode,
                    batchSize: syncResult.transformBatchSize
                });
            }
            const resolvedPropertyCodes = syncResult.propertyCodes && syncResult.propertyCodes.length > 0
                ? syncResult.propertyCodes
                : (body.propertyIds ?? []);
            const resolvedFiscalYear = syncResult.fiscalYear ?? body.fiscalYear;
            let residentRetentionResult = null;
            if (chainResidentRetention) {
                const rrSync = await syncEntrataReportDataJob({
                    companyId: body.companyId,
                    organisationId: body.organisationId,
                    integrationSourceId: body.integrationSourceId,
                    reportCode: "resident_retention",
                    ...(resolvedPropertyCodes.length > 0 ? { propertyIds: resolvedPropertyCodes } : {}),
                    ...(resolvedFiscalYear !== undefined ? { fiscalYear: resolvedFiscalYear } : {}),
                    ...(body.includePriorYear !== undefined ? { includePriorYear: body.includePriorYear } : {}),
                    filters: {
                        period: { period_type: "currentfyr" },
                        summarize_by: "month",
                        consolidate_by: "no_consolidation",
                        lease_status: "all",
                        early_move_out_grace_period: "31",
                        drill_in_column: "",
                        unit_type_id: "",
                        property_floorplan_id: "",
                        month_id: "",
                        year_id: "",
                        previous_summarize_by: "",
                        show_drill_ins: "1"
                    }
                });
                let rrTransform = null;
                if (autoTransform && rrSync.recordsPendingTransform > 0) {
                    rrTransform = await transformStagedReportDataJob({
                        companyId: rrSync.companyId,
                        organisationId: rrSync.organisationId,
                        integrationSourceId: rrSync.integrationSourceId,
                        syncRunId: rrSync.syncRunId,
                        reportRunId: rrSync.reportRunId,
                        reportCode: rrSync.reportCode,
                        batchSize: rrSync.transformBatchSize
                    });
                }
                residentRetentionResult = {
                    syncRunId: rrSync.syncRunId,
                    reportRunId: rrSync.reportRunId,
                    recordsReceived: rrSync.recordsReceived,
                    recordsStaged: rrSync.recordsStaged,
                    recordsPendingTransform: rrSync.recordsPendingTransform,
                    transformResult: rrTransform
                };
            }
            const occupancyProjections = await runOptionalOccupancyProjections({
                companyId: body.companyId,
                organisationId: body.organisationId,
                integrationSourceId: body.integrationSourceId,
                propertyCodes: resolvedPropertyCodes,
                ...(resolvedFiscalYear !== undefined ? { fiscalYear: resolvedFiscalYear } : {}),
                ...(body.updateReforecast !== undefined ? { updateReforecast: body.updateReforecast } : {}),
                ...(body.reforecastPostMonth ? { reforecastPostMonth: body.reforecastPostMonth } : {}),
                ...(body.projectOccupancyAnalysis !== undefined
                    ? { projectOccupancyAnalysis: body.projectOccupancyAnalysis }
                    : {})
            });
            await logger.info("Synchronous Entrata box_score sync completed", {
                action: "SYNC_BOX_SCORE_DIRECT_SUCCESS",
                entityName: "ReportData",
                companyId: body.companyId,
                organisationId: body.organisationId,
                integrationSourceId: body.integrationSourceId,
                syncRunId: syncResult.syncRunId,
                contextJson: {
                    recordsReceived: syncResult.recordsReceived,
                    recordsStaged: syncResult.recordsStaged,
                    transformResult,
                    chainResidentRetention,
                    occupancyProjectionsCount: occupancyProjections.length
                }
            });
            return {
                success: true,
                reportCode: "box_score",
                syncRunId: syncResult.syncRunId,
                reportRunId: syncResult.reportRunId,
                recordsReceived: syncResult.recordsReceived,
                recordsStaged: syncResult.recordsStaged,
                recordsPendingTransform: syncResult.recordsPendingTransform,
                transformed: autoTransform,
                transformResult,
                residentRetentionResult,
                occupancyProjections
            };
        }
        catch (error) {
            const { statusCode, errorMessage } = extractErrorInfo(error);
            await logger.error("Synchronous Entrata box_score sync failed", error, {
                action: "SYNC_BOX_SCORE_DIRECT_FAILED",
                entityName: "ReportData",
                companyId: body.companyId,
                organisationId: body.organisationId,
                integrationSourceId: body.integrationSourceId,
                contextJson: { statusCode, errorMessage }
            });
            throw new HttpException({
                success: false,
                reportCode: "box_score",
                statusCode,
                message: errorMessage
            }, statusCode >= 400 && statusCode < 600 ? statusCode : HttpStatus.INTERNAL_SERVER_ERROR);
        }
    }
    async syncResidentRetentionDirect(body, queryAutoTransform) {
        const autoTransform = queryAutoTransform !== "false";
        await logger.info("Received request to synchronously sync Entrata resident_retention", {
            action: "SYNC_RESIDENT_RETENTION_DIRECT_REQUEST",
            entityName: "ReportData",
            companyId: body.companyId,
            organisationId: body.organisationId,
            integrationSourceId: body.integrationSourceId,
            contextJson: {
                reportCode: "resident_retention",
                autoTransform,
                propertyCount: body.propertyIds?.length ?? 0,
                ...(body.fiscalYear !== undefined ? { fiscalYear: body.fiscalYear } : {})
            }
        });
        try {
            const syncResult = await syncEntrataReportDataJob({
                companyId: body.companyId,
                organisationId: body.organisationId,
                integrationSourceId: body.integrationSourceId,
                reportCode: "resident_retention",
                ...(body.filters ? { filters: body.filters } : {}),
                ...(body.propertyIds && body.propertyIds.length > 0 ? { propertyIds: body.propertyIds } : {}),
                ...(body.fiscalYear !== undefined ? { fiscalYear: body.fiscalYear } : {}),
                ...(body.includePriorYear !== undefined ? { includePriorYear: body.includePriorYear } : {}),
                ...(body.periodStart ? { periodStart: body.periodStart } : {}),
                ...(body.periodEnd ? { periodEnd: body.periodEnd } : {}),
                ...(body.updateFiscalConfig !== undefined ? { updateFiscalConfig: body.updateFiscalConfig } : {})
            });
            let transformResult = null;
            if (autoTransform && syncResult.recordsPendingTransform > 0) {
                transformResult = await transformStagedReportDataJob({
                    companyId: syncResult.companyId,
                    organisationId: syncResult.organisationId,
                    integrationSourceId: syncResult.integrationSourceId,
                    syncRunId: syncResult.syncRunId,
                    reportRunId: syncResult.reportRunId,
                    reportCode: syncResult.reportCode,
                    batchSize: syncResult.transformBatchSize
                });
            }
            const resolvedPropertyCodes = syncResult.propertyCodes && syncResult.propertyCodes.length > 0
                ? syncResult.propertyCodes
                : (body.propertyIds ?? []);
            const resolvedFiscalYear = syncResult.fiscalYear ?? body.fiscalYear;
            const occupancyProjections = await runOptionalOccupancyProjections({
                companyId: body.companyId,
                organisationId: body.organisationId,
                integrationSourceId: body.integrationSourceId,
                propertyCodes: resolvedPropertyCodes,
                ...(resolvedFiscalYear !== undefined ? { fiscalYear: resolvedFiscalYear } : {}),
                ...(body.updateReforecast !== undefined ? { updateReforecast: body.updateReforecast } : {}),
                ...(body.reforecastPostMonth ? { reforecastPostMonth: body.reforecastPostMonth } : {}),
                ...(body.projectOccupancyAnalysis !== undefined
                    ? { projectOccupancyAnalysis: body.projectOccupancyAnalysis }
                    : {})
            });
            await logger.info("Synchronous Entrata resident_retention sync completed", {
                action: "SYNC_RESIDENT_RETENTION_DIRECT_SUCCESS",
                entityName: "ReportData",
                companyId: body.companyId,
                organisationId: body.organisationId,
                integrationSourceId: body.integrationSourceId,
                syncRunId: syncResult.syncRunId,
                contextJson: {
                    recordsReceived: syncResult.recordsReceived,
                    recordsStaged: syncResult.recordsStaged,
                    transformResult,
                    occupancyProjectionsCount: occupancyProjections.length
                }
            });
            return {
                success: true,
                reportCode: "resident_retention",
                syncRunId: syncResult.syncRunId,
                reportRunId: syncResult.reportRunId,
                recordsReceived: syncResult.recordsReceived,
                recordsStaged: syncResult.recordsStaged,
                recordsPendingTransform: syncResult.recordsPendingTransform,
                transformed: autoTransform,
                transformResult,
                occupancyProjections
            };
        }
        catch (error) {
            const { statusCode, errorMessage } = extractErrorInfo(error);
            await logger.error("Synchronous Entrata resident_retention sync failed", error, {
                action: "SYNC_RESIDENT_RETENTION_DIRECT_FAILED",
                entityName: "ReportData",
                companyId: body.companyId,
                organisationId: body.organisationId,
                integrationSourceId: body.integrationSourceId,
                contextJson: { statusCode, errorMessage }
            });
            throw new HttpException({
                success: false,
                reportCode: "resident_retention",
                statusCode,
                message: errorMessage
            }, statusCode >= 400 && statusCode < 600 ? statusCode : HttpStatus.INTERNAL_SERVER_ERROR);
        }
    }
    async projectOccupancyDirect(body) {
        try {
            const result = await projectOccupancyFromReportsJob({
                companyId: body.companyId,
                organisationId: body.organisationId,
                integrationSourceId: body.integrationSourceId,
                propertyId: body.propertyId,
                budgetYear: body.budgetYear,
                ...(body.updateReforecast !== undefined ? { updateReforecast: body.updateReforecast } : {}),
                ...(body.reforecastPostMonth ? { reforecastPostMonth: body.reforecastPostMonth } : {}),
                ...(body.projectOccupancyAnalysis !== undefined
                    ? { projectOccupancyAnalysis: body.projectOccupancyAnalysis }
                    : {})
            });
            return {
                success: true,
                entityName: "Occupancy",
                propertyId: body.propertyId,
                budgetYear: body.budgetYear,
                ...result
            };
        }
        catch (error) {
            const { statusCode, errorMessage } = extractErrorInfo(error);
            throw new HttpException({
                success: false,
                entityName: "Occupancy",
                statusCode,
                message: errorMessage
            }, statusCode >= 400 && statusCode < 600 ? statusCode : HttpStatus.INTERNAL_SERVER_ERROR);
        }
    }
};
__decorate([
    Get("health"),
    ApiOperation({ summary: "Health check for Rent Details Domain Service" }),
    __metadata("design:type", Function),
    __metadata("design:paramtypes", []),
    __metadata("design:returntype", Promise)
], RentDetailsSyncController.prototype, "getHealth", null);
__decorate([
    Get("logs"),
    ApiOperation({ summary: "Get paginated integration logs from database" }),
    ApiQuery({ name: "page", required: false, type: Number, description: "Page number (defaults to 1)" }),
    ApiQuery({ name: "limit", required: false, type: Number, description: "Items per page (defaults to 20, max 100)" }),
    ApiQuery({ name: "level", required: false, enum: ["INFO", "WARN", "ERROR"], description: "Filter by log level" }),
    ApiQuery({ name: "service", required: false, type: String, description: "Filter by service name (defaults to rent-details-service)" }),
    ApiQuery({ name: "entityName", required: false, type: String, description: "Filter by entity name (e.g. ReportData, Occupancy)" }),
    ApiQuery({ name: "action", required: false, type: String, description: "Filter by action name" }),
    ApiQuery({ name: "search", required: false, type: String, description: "Search text in message" }),
    ApiQuery({ name: "syncRunId", required: false, type: String, description: "Filter by sync run ID" }),
    ApiQuery({ name: "companyId", required: false, type: String, description: "Filter by company ID" }),
    ApiQuery({ name: "startDate", required: false, type: String, description: "ISO start date" }),
    ApiQuery({ name: "endDate", required: false, type: String, description: "ISO end date" }),
    __param(0, Query("page")),
    __param(1, Query("limit")),
    __param(2, Query("level")),
    __param(3, Query("service")),
    __param(4, Query("entityName")),
    __param(5, Query("action")),
    __param(6, Query("search")),
    __param(7, Query("syncRunId")),
    __param(8, Query("companyId")),
    __param(9, Query("startDate")),
    __param(10, Query("endDate")),
    __metadata("design:type", Function),
    __metadata("design:paramtypes", [String, String, String, String, String, String, String, String, String, String, String]),
    __metadata("design:returntype", Promise)
], RentDetailsSyncController.prototype, "getLogs", null);
__decorate([
    Post("entrata/report-data/box_score"),
    ApiOperation({ summary: "Enqueue Entrata box_score report sync (auto-chains resident_retention; occupancy analysis projection is optional via projectOccupancyAnalysis=true)" }),
    __param(0, Body()),
    __metadata("design:type", Function),
    __metadata("design:paramtypes", [SyncReportDataRequestDto]),
    __metadata("design:returntype", Promise)
], RentDetailsSyncController.prototype, "syncBoxScore", null);
__decorate([
    Post("entrata/report-data/resident_retention"),
    ApiOperation({ summary: "Enqueue Entrata resident_retention report sync" }),
    __param(0, Body()),
    __metadata("design:type", Function),
    __metadata("design:paramtypes", [SyncReportDataRequestDto]),
    __metadata("design:returntype", Promise)
], RentDetailsSyncController.prototype, "syncResidentRetention", null);
__decorate([
    Post("entrata/occupancy/project"),
    ApiOperation({ summary: "Enqueue optional occupancy projection from Box Score & Resident Retention reports (set projectOccupancyAnalysis=true to update Occupancy Analysis)" }),
    __param(0, Body()),
    __metadata("design:type", Function),
    __metadata("design:paramtypes", [Object]),
    __metadata("design:returntype", Promise)
], RentDetailsSyncController.prototype, "projectOccupancy", null);
__decorate([
    Post([
        "entrata/report-data/box_score/sync-direct",
        "entrata/report-data/box_score/sync-now",
        "entrata/report-data/box_score/sync-live"
    ]),
    ApiOperation({
        summary: "Synchronously sync and transform Entrata box_score without queue (optional ?autoTransform=true, ?chainResidentRetention=false)"
    }),
    ApiQuery({ name: "autoTransform", required: false, type: Boolean, description: "Transform staged rows immediately (default: true)" }),
    ApiQuery({ name: "chainResidentRetention", required: false, type: Boolean, description: "Also synchronously sync and transform resident_retention immediately after box_score (default: false)" }),
    __param(0, Body()),
    __param(1, Query("autoTransform")),
    __param(2, Query("chainResidentRetention")),
    __metadata("design:type", Function),
    __metadata("design:paramtypes", [SyncReportDataRequestDto, String, String]),
    __metadata("design:returntype", Promise)
], RentDetailsSyncController.prototype, "syncBoxScoreDirect", null);
__decorate([
    Post([
        "entrata/report-data/resident_retention/sync-direct",
        "entrata/report-data/resident_retention/sync-now",
        "entrata/report-data/resident_retention/sync-live"
    ]),
    ApiOperation({
        summary: "Synchronously sync and transform Entrata resident_retention without queue (optional ?autoTransform=true)"
    }),
    ApiQuery({ name: "autoTransform", required: false, type: Boolean, description: "Transform staged rows immediately (default: true)" }),
    __param(0, Body()),
    __param(1, Query("autoTransform")),
    __metadata("design:type", Function),
    __metadata("design:paramtypes", [SyncReportDataRequestDto, String]),
    __metadata("design:returntype", Promise)
], RentDetailsSyncController.prototype, "syncResidentRetentionDirect", null);
__decorate([
    Post([
        "entrata/occupancy/project-direct",
        "entrata/occupancy/project-now",
        "entrata/occupancy/project-live"
    ]),
    ApiOperation({
        summary: "Synchronously execute occupancy projection (set projectOccupancyAnalysis=true and/or updateReforecast=true)"
    }),
    __param(0, Body()),
    __metadata("design:type", Function),
    __metadata("design:paramtypes", [Object]),
    __metadata("design:returntype", Promise)
], RentDetailsSyncController.prototype, "projectOccupancyDirect", null);
RentDetailsSyncController = __decorate([
    ApiTags("rent-details-sync"),
    Controller("integration-sync")
], RentDetailsSyncController);
export { RentDetailsSyncController };
//# sourceMappingURL=rent-details-sync.controller.js.map
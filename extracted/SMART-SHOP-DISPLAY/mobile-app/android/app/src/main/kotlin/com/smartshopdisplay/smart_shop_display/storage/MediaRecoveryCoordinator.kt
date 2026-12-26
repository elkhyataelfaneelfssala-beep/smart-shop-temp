package com.smartshopdisplay.smart_shop_display.storage

/**
 * Runs the Recovery operations in their fixed, safety-ordered sequence.
 * Construction remains owned by the Android application composition root.
 */
internal class MediaRecoveryCoordinator(
    private val cleanWriteSessions: () -> MediaRecoveryCleaner.Report,
    private val cleanOrphanBlobs: (minimumAgeMillis: Long) -> MediaOrphanBlobCleaner.Report,
    private val markMissingAssets: () -> MediaAssetMissingBlobMarker.Report,
    private val runFinalAudit: () -> MediaRecoveryAuditor.Report,
) {
    data class StepResult<T>(val report: T?, val failure: String?) {
        val succeeded: Boolean get() = failure == null
    }

    data class Report(
        val writeSessionCleanup: StepResult<MediaRecoveryCleaner.Report>,
        val orphanBlobCleanup: StepResult<MediaOrphanBlobCleaner.Report>,
        val missingAssetMarking: StepResult<MediaAssetMissingBlobMarker.Report>,
        val finalAudit: StepResult<MediaRecoveryAuditor.Report>,
    ) {
        val allStepsSucceeded: Boolean
            get() = writeSessionCleanup.succeeded && orphanBlobCleanup.succeeded &&
                missingAssetMarking.succeeded && finalAudit.succeeded
    }

    /** Runs every step in fixed order and never exposes exception text or paths. */
    fun run(minimumOrphanBlobAgeMillis: Long): Report {
        require(minimumOrphanBlobAgeMillis >= 0L) {
            "minimumOrphanBlobAgeMillis must not be negative"
        }
        val sessions = execute(cleanWriteSessions)
        val orphans = execute { cleanOrphanBlobs(minimumOrphanBlobAgeMillis) }
        val assets = execute(markMissingAssets)
        val audit = execute(runFinalAudit)
        return Report(sessions, orphans, assets, audit)
    }

    private fun <T> execute(operation: () -> T): StepResult<T> =
        try {
            StepResult(operation(), null)
        } catch (_: Exception) {
            StepResult(null, STEP_FAILED)
        }

    companion object {
        const val STEP_FAILED = "stepFailed"

        /** Converts the internal report to the counter-only Dart channel shape. */
        fun toWireMap(report: Report): Map<String, Any?> {
            fun <T> step(
                result: StepResult<T>,
                counters: (T) -> Map<String, Any?>,
            ): Map<String, Any?> = mapOf(
                "succeeded" to result.succeeded,
                "failure" to result.failure,
                "report" to result.report?.let(counters),
            )

            return mapOf(
                "allStepsSucceeded" to report.allStepsSucceeded,
                "writeSessionCleanup" to step(report.writeSessionCleanup) {
                    mapOf(
                        "incompleteStagingFilesDeleted" to it.incompleteStagingFilesDeleted,
                        "incompleteSessionRowsDeleted" to it.incompleteSessionRowsDeleted,
                        "committedStagingFilesDeleted" to it.committedStagingFilesDeleted,
                        "incompleteSessionRowsRetained" to it.incompleteSessionRowsRetained,
                        "failedCount" to it.failedCount,
                        "isClean" to it.isClean,
                    )
                },
                "orphanBlobCleanup" to step(report.orphanBlobCleanup) {
                    mapOf(
                        "deletedCount" to it.deletedCount,
                        "retainedForAgeCount" to it.retainedForAgeCount,
                        "registeredPreserved" to it.registeredPreserved,
                        "failedCount" to it.failedCount,
                    )
                },
                "missingAssetMarking" to step(report.missingAssetMarking) {
                    mapOf(
                        "newlyMarkedCount" to it.newlyMarkedCount,
                        "alreadyMarkedCount" to it.alreadyMarkedCount,
                        "totalMissingCount" to it.totalMissingCount,
                    )
                },
                "finalAudit" to step(report.finalAudit) {
                    mapOf(
                        "incompleteWritesWithStaging" to it.incompleteWritesWithStaging.size,
                        "publishedBlobsNotRegistered" to it.publishedBlobsNotRegistered.size,
                        "registeredAssetsWithMissingFile" to it.registeredAssetsWithMissingFile.size,
                        "committedSessionsWithStaging" to it.committedSessionsWithStaging.size,
                        "isClean" to it.isClean,
                    )
                },
            )
        }
    }
}

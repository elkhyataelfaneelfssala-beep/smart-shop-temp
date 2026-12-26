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
                MediaStorageChannelContract.KEY_SUCCEEDED to result.succeeded,
                MediaStorageChannelContract.KEY_FAILURE to result.failure,
                MediaStorageChannelContract.KEY_REPORT to result.report?.let(counters),
            )

            return mapOf(
                MediaStorageChannelContract.KEY_ALL_STEPS_SUCCEEDED to report.allStepsSucceeded,
                MediaStorageChannelContract.KEY_WRITE_SESSION_CLEANUP to step(report.writeSessionCleanup) {
                    mapOf(
                        MediaStorageChannelContract.KEY_INCOMPLETE_STAGING_FILES_DELETED to it.incompleteStagingFilesDeleted,
                        MediaStorageChannelContract.KEY_INCOMPLETE_SESSION_ROWS_DELETED to it.incompleteSessionRowsDeleted,
                        MediaStorageChannelContract.KEY_COMMITTED_STAGING_FILES_DELETED to it.committedStagingFilesDeleted,
                        MediaStorageChannelContract.KEY_INCOMPLETE_SESSION_ROWS_RETAINED to it.incompleteSessionRowsRetained,
                        MediaStorageChannelContract.KEY_FAILED_COUNT to it.failedCount,
                        MediaStorageChannelContract.KEY_IS_CLEAN to it.isClean,
                    )
                },
                MediaStorageChannelContract.KEY_ORPHAN_BLOB_CLEANUP to step(report.orphanBlobCleanup) {
                    mapOf(
                        MediaStorageChannelContract.KEY_DELETED_COUNT to it.deletedCount,
                        MediaStorageChannelContract.KEY_RETAINED_FOR_AGE_COUNT to it.retainedForAgeCount,
                        MediaStorageChannelContract.KEY_REGISTERED_PRESERVED to it.registeredPreserved,
                        MediaStorageChannelContract.KEY_FAILED_COUNT to it.failedCount,
                    )
                },
                MediaStorageChannelContract.KEY_MISSING_ASSET_MARKING to step(report.missingAssetMarking) {
                    mapOf(
                        MediaStorageChannelContract.KEY_NEWLY_MARKED_COUNT to it.newlyMarkedCount,
                        MediaStorageChannelContract.KEY_ALREADY_MARKED_COUNT to it.alreadyMarkedCount,
                        MediaStorageChannelContract.KEY_TOTAL_MISSING_COUNT to it.totalMissingCount,
                    )
                },
                MediaStorageChannelContract.KEY_FINAL_AUDIT to step(report.finalAudit) {
                    mapOf(
                        MediaStorageChannelContract.KEY_INCOMPLETE_WRITES_WITH_STAGING to it.incompleteWritesWithStaging.size,
                        MediaStorageChannelContract.KEY_PUBLISHED_BLOBS_NOT_REGISTERED to it.publishedBlobsNotRegistered.size,
                        MediaStorageChannelContract.KEY_REGISTERED_ASSETS_WITH_MISSING_FILE to it.registeredAssetsWithMissingFile.size,
                        MediaStorageChannelContract.KEY_COMMITTED_SESSIONS_WITH_STAGING to it.committedSessionsWithStaging.size,
                        MediaStorageChannelContract.KEY_IS_CLEAN to it.isClean,
                    )
                },
            )
        }
    }
}

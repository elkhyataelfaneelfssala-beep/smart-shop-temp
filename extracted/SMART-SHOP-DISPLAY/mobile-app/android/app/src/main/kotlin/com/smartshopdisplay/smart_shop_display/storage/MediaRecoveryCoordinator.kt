package com.smartshopdisplay.smart_shop_display.storage

/**
 * Runs the approved Recovery operations in their fixed, safety-ordered sequence.
 * It is intentionally not connected to a MethodChannel, startup, or main.dart.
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

    /** Runs every step in fixed order and preserves failures without short-circuiting. */
    fun run(minimumOrphanBlobAgeMillis: Long): Report {
        val sessions = execute(cleanWriteSessions)
        val orphans = execute { cleanOrphanBlobs(minimumOrphanBlobAgeMillis) }
        val assets = execute(markMissingAssets)
        val audit = execute(runFinalAudit)
        return Report(sessions, orphans, assets, audit)
    }

    private fun <T> execute(operation: () -> T): StepResult<T> =
        try {
            StepResult(operation(), null)
        } catch (error: Exception) {
            StepResult(null, error.message?.takeIf { it.isNotBlank() } ?: error.javaClass.simpleName)
        }
}

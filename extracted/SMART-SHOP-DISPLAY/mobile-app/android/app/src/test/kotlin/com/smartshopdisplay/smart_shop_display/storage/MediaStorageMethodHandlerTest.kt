package com.smartshopdisplay.smart_shop_display.storage

import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class MediaStorageMethodHandlerTest {
    private class CapturingResult : MethodChannel.Result {
        var successValue: Any? = null
        var errorCode: String? = null
        var errorMessage: String? = null
        var errorDetails: Any? = null
        var notImplemented = false

        override fun success(result: Any?) { successValue = result }
        override fun error(code: String, message: String?, details: Any?) {
            errorCode = code
            errorMessage = message
            errorDetails = details
        }
        override fun notImplemented() { notImplemented = true }
    }

    private val validStorageInfo = mapOf<String, Any?>(
        "rootAvailable" to true,
        "totalBytes" to 1000L,
        "usedBytes" to 250L,
        "availableBytes" to 750L,
    )

    @Test fun rejectsWrongProtocolVersionWithContractError() {
        val result = CapturingResult()
        val handler = MediaStorageMethodHandler { validStorageInfo }

        handler.onMethodCall(
            MethodCall("resolveStorageInfo", mapOf("protocolVersion" to 2)),
            result,
        )

        assertEquals("invalidMetadata", result.errorCode)
        assertNull(result.successValue)
        assertFalse(result.notImplemented)
    }

    @Test fun rejectsMissingMethodArgumentsWithContractError() {
        val result = CapturingResult()
        val handler = MediaStorageMethodHandler { validStorageInfo }

        handler.onMethodCall(
            MethodCall(
                MediaStorageChannelContract.METHOD_BEGIN_WRITE,
                mapOf("protocolVersion" to MediaStorageChannelContract.PROTOCOL_VERSION),
            ),
            result,
        )

        assertEquals("invalidMetadata", result.errorCode)
        assertNull(result.successValue)
    }

    @Test fun unknownMethodReturnsNotImplemented() {
        val result = CapturingResult()
        val handler = MediaStorageMethodHandler { validStorageInfo }

        handler.onMethodCall(MethodCall("notAStorageMethod", emptyMap<String, Any>()), result)

        assertTrue(result.notImplemented)
        assertNull(result.errorCode)
        assertNull(result.successValue)
    }

    @Test fun resolveStorageInfoReturnsProviderSnapshot() {
        val result = CapturingResult()
        val handler = MediaStorageMethodHandler { validStorageInfo }

        handler.onMethodCall(
            MethodCall(
                MediaStorageChannelContract.METHOD_RESOLVE_STORAGE_INFO,
                mapOf("protocolVersion" to MediaStorageChannelContract.PROTOCOL_VERSION),
            ),
            result,
        )

        assertEquals(validStorageInfo, result.successValue)
        assertNull(result.errorCode)
        assertFalse(result.notImplemented)
    }

    @Test fun convertsStorageExceptionToApprovedWireCodeWithoutPathDetails() {
        val result = CapturingResult()
        val handler = MediaStorageMethodHandler {
            throw MediaStorageException(MediaStorageException.Reason.MEDIA_READ_FAILED)
        }

        handler.onMethodCall(
            MethodCall(
                MediaStorageChannelContract.METHOD_RESOLVE_STORAGE_INFO,
                mapOf("protocolVersion" to MediaStorageChannelContract.PROTOCOL_VERSION),
            ),
            result,
        )

        assertEquals("platformFailure", result.errorCode)
        assertFalse(result.errorMessage.orEmpty().contains("/"))
        assertNull(result.errorDetails)
    }

    @Test fun writeMethodsValidateArgumentsThenRemainUnsupported() {
        val result = CapturingResult()
        val handler = MediaStorageMethodHandler { validStorageInfo }
        val args = mapOf(
            "protocolVersion" to 1,
            "ownerNamespace" to "owner_1",
            "assetId" to "asset_1",
            "expectedBytes" to 12L,
            "expectedSha256" to "a".repeat(64),
            "mimeType" to "image/png",
            "extension" to ".png",
        )

        handler.onMethodCall(MethodCall("beginWrite", args), result)

        assertEquals("unsupportedOperation", result.errorCode)
        assertNull(result.successValue)
    }
}

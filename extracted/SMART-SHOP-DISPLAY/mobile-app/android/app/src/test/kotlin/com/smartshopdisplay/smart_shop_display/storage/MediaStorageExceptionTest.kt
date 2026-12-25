package com.smartshopdisplay.smart_shop_display.storage

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class MediaStorageExceptionTest {
    @Test fun exposesStableReasonAndSafeMessage() {
        val error = MediaStorageException(MediaStorageException.Reason.SYMLINK_NOT_ALLOWED)
        assertEquals(MediaStorageException.Reason.SYMLINK_NOT_ALLOWED, error.reason)
        assertTrue(error.message.orEmpty().contains("Symbolic links"))
        assertTrue(error is java.io.IOException)
    }
}

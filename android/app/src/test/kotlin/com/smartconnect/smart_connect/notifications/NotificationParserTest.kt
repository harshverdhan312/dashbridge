package com.smartconnect.smart_connect.notifications

import android.app.Notification
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class NotificationParserTest {
    @Test
    fun `ignores ongoing foreground and group summary flags`() {
        assertTrue(NotificationParser.shouldIgnoreFlags(Notification.FLAG_ONGOING_EVENT, null))
        assertTrue(NotificationParser.shouldIgnoreFlags(Notification.FLAG_FOREGROUND_SERVICE, null))
        assertTrue(NotificationParser.shouldIgnoreFlags(Notification.FLAG_GROUP_SUMMARY, null))
        assertTrue(NotificationParser.shouldIgnoreFlags(0, Notification.CATEGORY_PROGRESS))
        assertFalse(NotificationParser.shouldIgnoreFlags(Notification.FLAG_AUTO_CANCEL, Notification.CATEGORY_MESSAGE))
    }

    @Test
    fun `detects Android 15 sensitive redacted notifications`() {
        assertTrue(NotificationParser.isSensitiveRedacted("Sensitive notification content hidden"))
        assertTrue(NotificationParser.isSensitiveRedacted("Contents hidden"))
        assertFalse(NotificationParser.isSensitiveRedacted("Reached PSIT gate!"))
    }
}

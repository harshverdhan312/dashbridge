package com.smartconnect.smart_connect.notifications

import android.app.Notification
import android.os.Build
import android.os.Bundle
import android.os.Parcelable
import android.service.notification.StatusBarNotification

data class ParsedNotificationPayload(
    val notificationKey: String,
    val packageName: String,
    val appName: String,
    val title: String,
    val body: String,
    val senderName: String?,
    val conversationTitle: String?,
    val category: String?,
    val postedAtMs: Long,
    val isRedacted: Boolean,
) {
    fun toMap(): Map<String, Any?> = mapOf(
        "notificationKey" to notificationKey,
        "packageName" to packageName,
        "appName" to appName,
        "title" to title,
        "body" to body,
        "senderName" to senderName,
        "conversationTitle" to conversationTitle,
        "category" to category,
        "postedAtMs" to postedAtMs,
        "isRedacted" to isRedacted,
    )
}

object NotificationParser {
    private val redactedMarkers = listOf(
        "sensitive notification content hidden",
        "contents hidden",
        "content hidden",
    )

    fun shouldIgnoreFlags(flags: Int, category: String?): Boolean {
        if ((flags and Notification.FLAG_ONGOING_EVENT) != 0) return true
        if ((flags and Notification.FLAG_FOREGROUND_SERVICE) != 0) return true
        if ((flags and Notification.FLAG_GROUP_SUMMARY) != 0) return true
        if (category == Notification.CATEGORY_PROGRESS ||
            category == Notification.CATEGORY_SYSTEM ||
            category == Notification.CATEGORY_TRANSPORT
        ) {
            return true
        }
        return false
    }

    fun isSensitiveRedacted(text: String): Boolean {
        val lower = text.trim().lowercase()
        return redactedMarkers.any { lower.contains(it) }
    }

    fun parse(
        sbn: StatusBarNotification,
        appName: String,
    ): ParsedNotificationPayload? {
        val notification = sbn.notification ?: return null
        if (shouldIgnoreFlags(notification.flags, notification.category)) {
            return null
        }

        val extras = notification.extras ?: Bundle.EMPTY
        return parseFromExtras(
            notificationKey = sbn.key,
            packageName = sbn.packageName,
            appName = appName,
            category = notification.category,
            postedAtMs = sbn.postTime,
            extras = extras,
        )
    }

    fun parseFromExtras(
        notificationKey: String,
        packageName: String,
        appName: String,
        category: String?,
        postedAtMs: Long,
        extras: Bundle,
    ): ParsedNotificationPayload? {
        val convTitle = extras.getCharSequence(Notification.EXTRA_CONVERSATION_TITLE)?.toString()?.trim()
        var title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()?.trim().orEmpty()
        var body = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString()?.trim().orEmpty()
        if (body.isEmpty()) {
            body = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()?.trim().orEmpty()
        }
        if (body.isEmpty()) {
            body = extras.getCharSequence(Notification.EXTRA_SUB_TEXT)?.toString()?.trim().orEmpty()
        }

        var senderName: String? = null
        val messageBundles = getParcelableArray(extras, Notification.EXTRA_MESSAGES)
        if (!messageBundles.isNullOrEmpty()) {
            val latest = messageBundles.last() as? Bundle
            if (latest != null) {
                val msgText = latest.getCharSequence("text")?.toString()?.trim().orEmpty()
                val msgSender = extractMessageSender(latest)
                if (msgText.isNotEmpty()) {
                    body = msgText
                }
                if (!msgSender.isNullOrEmpty()) {
                    senderName = msgSender
                }
            }
        }

        if (title.isEmpty() && !senderName.isNullOrEmpty()) {
            title = senderName
        }
        if (title.isEmpty() && !convTitle.isNullOrEmpty()) {
            title = convTitle
        }
        if (title.isEmpty()) {
            title = appName
        }

        if (body.isEmpty() && title == appName) {
            return null
        }

        val redacted = isSensitiveRedacted(body) || isSensitiveRedacted(title)
        val normalizedBody = if (redacted) {
            "Sensitive notification content hidden by Android"
        } else {
            body.take(300)
        }

        return ParsedNotificationPayload(
            notificationKey = notificationKey,
            packageName = packageName,
            appName = appName,
            title = title.take(120),
            body = normalizedBody,
            senderName = senderName ?: if (title != appName) title else null,
            conversationTitle = convTitle,
            category = category,
            postedAtMs = postedAtMs,
            isRedacted = redacted,
        )
    }

    @Suppress("DEPRECATION")
    private fun getParcelableArray(extras: Bundle, key: String): Array<out Parcelable>? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            extras.getParcelableArray(key, Parcelable::class.java)
        } else {
            extras.getParcelableArray(key)
        }
    }

    @Suppress("DEPRECATION")
    private fun extractMessageSender(bundle: Bundle): String? {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val person = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                bundle.getParcelable("sender_person", android.app.Person::class.java)
            } else {
                bundle.getParcelable("sender_person")
            }
            val personName = person?.name?.toString()?.trim()
            if (!personName.isNullOrEmpty()) return personName
        }
        return bundle.getCharSequence("sender")?.toString()?.trim()
    }
}

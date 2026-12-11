package com.smartconnect.smart_connect.notifications

import android.content.Context
import java.util.concurrent.ConcurrentHashMap

class NotificationFilterStore(context: Context) {
    private val appPackageName = context.packageName
    private val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    private val recentHashes = ConcurrentHashMap<String, Pair<Int, Long>>()

    fun isMirroringEnabled(): Boolean = prefs.getBoolean(KEY_ENABLED, true)

    fun setMirroringEnabled(enabled: Boolean) {
        prefs.edit().putBoolean(KEY_ENABLED, enabled).apply()
    }

    fun getAllowedPackages(): Set<String> {
        if (!prefs.contains(KEY_ALLOWED_PACKAGES)) {
            return DEFAULT_PACKAGES
        }
        return prefs.getStringSet(KEY_ALLOWED_PACKAGES, DEFAULT_PACKAGES)?.toSet()
            ?: DEFAULT_PACKAGES
    }

    fun setAllowedPackages(packages: Set<String>) {
        prefs.edit().putStringSet(KEY_ALLOWED_PACKAGES, packages.toSet()).apply()
    }

    fun isPackageAllowed(packageName: String): Boolean {
        if (packageName == appPackageName) return false
        return getAllowedPackages().contains(packageName)
    }

    /**
     * Suppresses identical bursts for the same notification key within [BURST_WINDOW_MS].
     * Returns true if this notification should be forwarded.
     */
    fun shouldForward(
        notificationKey: String,
        contentHash: Int,
        nowMs: Long = System.currentTimeMillis(),
    ): Boolean {
        val previous = recentHashes[notificationKey]
        if (previous != null &&
            previous.first == contentHash &&
            (nowMs - previous.second) < BURST_WINDOW_MS
        ) {
            return false
        }
        recentHashes[notificationKey] = contentHash to nowMs
        if (recentHashes.size > 200) {
            val cutoff = nowMs - 60_000L
            recentHashes.entries.removeIf { it.value.second < cutoff }
        }
        return true
    }

    fun clearKey(notificationKey: String) {
        recentHashes.remove(notificationKey)
    }

    companion object {
        private const val PREFS_NAME = "smart_connect_notif_prefs"
        private const val KEY_ENABLED = "mirroring_enabled"
        private const val KEY_ALLOWED_PACKAGES = "allowed_packages"
        private const val BURST_WINDOW_MS = 500L

        val DEFAULT_PACKAGES: Set<String> = setOf(
            "com.whatsapp",
            "com.whatsapp.w4b",
            "org.telegram.messenger",
            "com.instagram.android",
            "com.google.android.apps.messaging",
            "com.samsung.android.messaging",
            "com.android.mms",
            "com.google.android.gm",
        )
    }
}

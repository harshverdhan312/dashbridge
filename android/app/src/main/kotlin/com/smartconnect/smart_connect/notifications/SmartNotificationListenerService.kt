package com.smartconnect.smart_connect.notifications

import android.content.pm.PackageManager
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import java.util.concurrent.ConcurrentHashMap

class SmartNotificationListenerService : NotificationListenerService() {
    private lateinit var filterStore: NotificationFilterStore
    private val activeMirroredKeys = ConcurrentHashMap.newKeySet<String>()

    override fun onCreate() {
        super.onCreate()
        filterStore = NotificationFilterStore(applicationContext)
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        if (!::filterStore.isInitialized) {
            filterStore = NotificationFilterStore(applicationContext)
        }
        if (!filterStore.isMirroringEnabled()) return
        if (!filterStore.isPackageAllowed(sbn.packageName)) return

        val appName = resolveAppName(sbn.packageName)
        val parsed = NotificationParser.parse(sbn, appName) ?: return

        val contentHash = "${parsed.title}|${parsed.body}".hashCode()
        if (!filterStore.shouldForward(parsed.notificationKey, contentHash)) {
            return
        }

        val isUpdate = !activeMirroredKeys.add(parsed.notificationKey)
        val eventName = if (isUpdate) "notificationUpdated" else "notificationPosted"
        NotificationEventEmitter.emit(eventName, parsed.toMap())
    }

    override fun onNotificationRemoved(sbn: StatusBarNotification?) {
        if (sbn == null) return
        if (::filterStore.isInitialized) {
            filterStore.clearKey(sbn.key)
        }
        if (activeMirroredKeys.remove(sbn.key)) {
            NotificationEventEmitter.emit(
                "notificationRemoved",
                mapOf(
                    "notificationKey" to sbn.key,
                    "packageName" to sbn.packageName,
                ),
            )
        }
    }

    private fun resolveAppName(packageName: String): String {
        return runCatching {
            val info = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.TIRAMISU) {
                packageManager.getApplicationInfo(
                    packageName,
                    PackageManager.ApplicationInfoFlags.of(0),
                )
            } else {
                @Suppress("DEPRECATION")
                packageManager.getApplicationInfo(packageName, 0)
            }
            packageManager.getApplicationLabel(info).toString()
        }.getOrDefault(packageName)
    }
}

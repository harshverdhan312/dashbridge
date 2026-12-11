package com.smartconnect.smart_connect.bridge

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings
import com.smartconnect.smart_connect.notifications.NotificationEventEmitter
import com.smartconnect.smart_connect.notifications.NotificationFilterStore
import com.smartconnect.smart_connect.notifications.SmartNotificationListenerService
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class NotificationMethodHandler(private val context: Context) : MethodChannel.MethodCallHandler {
    private val filterStore = NotificationFilterStore(context)

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isNotificationAccessEnabled" -> {
                result.success(isListenerEnabled())
            }

            "openNotificationAccessSettings" -> {
                val intent = Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                context.startActivity(intent)
                result.success(true)
            }

            "getAllowedPackages" -> {
                result.success(filterStore.getAllowedPackages().toList())
            }

            "setAllowedPackages" -> {
                val list = call.argument<List<String>>("packages") ?: emptyList()
                filterStore.setAllowedPackages(list.toSet())
                result.success(true)
            }

            "setMirroringEnabled" -> {
                val enabled = call.argument<Boolean>("enabled") ?: true
                filterStore.setMirroringEnabled(enabled)
                result.success(true)
            }

            "getInstalledApps" -> {
                result.success(loadLaunchableApps())
            }

            "emitSimulatedNotification" -> {
                val title = call.argument<String>("title") ?: "Rohan Verma"
                val body = call.argument<String>("body") ?: "Reached PSIT junction, see you soon!"
                val appName = call.argument<String>("appName") ?: "WhatsApp"
                val pkg = call.argument<String>("packageName") ?: "com.whatsapp"
                NotificationEventEmitter.emit(
                    "notificationPosted",
                    mapOf(
                        "notificationKey" to "sim|$pkg|${System.currentTimeMillis()}",
                        "packageName" to pkg,
                        "appName" to appName,
                        "title" to title,
                        "body" to body,
                        "senderName" to title,
                        "conversationTitle" to null,
                        "category" to "msg",
                        "postedAtMs" to System.currentTimeMillis(),
                        "isRedacted" to false,
                    ),
                )
                result.success(true)
            }

            else -> result.notImplemented()
        }
    }

    private fun isListenerEnabled(): Boolean {
        val enabledListeners = Settings.Secure.getString(
            context.contentResolver,
            "enabled_notification_listeners",
        ) ?: return false
        val expected = ComponentName(context, SmartNotificationListenerService::class.java)
        return enabledListeners.split(":").any { entry ->
            val component = ComponentName.unflattenFromString(entry)
            component == expected
        }
    }

    private fun loadLaunchableApps(): List<Map<String, String>> {
        val pm = context.packageManager
        val intent = Intent(Intent.ACTION_MAIN).apply {
            addCategory(Intent.CATEGORY_LAUNCHER)
        }
        val resolved = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.queryIntentActivities(intent, PackageManager.ResolveInfoFlags.of(0))
        } else {
            @Suppress("DEPRECATION")
            pm.queryIntentActivities(intent, 0)
        }

        val seen = HashSet<String>()
        val items = mutableListOf<Map<String, String>>()
        for (ri in resolved) {
            val pkg = ri.activityInfo?.packageName ?: continue
            if (pkg == context.packageName || !seen.add(pkg)) continue
            val label = ri.loadLabel(pm).toString()
            items.add(
                mapOf(
                    "packageName" to pkg,
                    "appName" to label,
                ),
            )
        }
        items.sortBy { it["appName"]?.lowercase() }
        return items
    }
}

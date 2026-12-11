package com.smartconnect.smart_connect.bridge

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import com.smartconnect.smart_connect.calls.CallEventEmitter
import com.smartconnect.smart_connect.calls.TelecomCallController
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class CallMethodHandler(
    private val activity: Activity,
    private val context: Context,
) : MethodChannel.MethodCallHandler {
    private val controller = TelecomCallController(context)
    private var pendingPermResult: MethodChannel.Result? = null
    private var pendingRoleResult: MethodChannel.Result? = null

    fun handlePermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != REQUEST_CODE_CALL_PERMS) return false
        val result = pendingPermResult ?: return true
        pendingPermResult = null
        result.success(checkCallPermissions())
        return true
    }

    fun handleActivityResult(requestCode: Int): Boolean {
        if (requestCode != REQUEST_CODE_DIALER_ROLE) return false
        val result = pendingRoleResult ?: return true
        pendingRoleResult = null
        result.success(controller.isDefaultDialer())
        return true
    }

    fun stop() {
        controller.stopObserving()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "checkCallPermissions" -> {
                result.success(checkCallPermissions())
            }

            "requestCallPermissions" -> {
                val status = checkCallPermissions()
                if (status["allRequiredGranted"] == true) {
                    result.success(status)
                    return
                }
                if (pendingPermResult != null) {
                    result.error("PERMISSION_IN_PROGRESS", "Call permission prompt open.", null)
                    return
                }
                pendingPermResult = result
                activity.requestPermissions(requiredCallPermissions().toTypedArray(), REQUEST_CODE_CALL_PERMS)
            }

            "startCallMonitoring" -> {
                controller.startObserving()
                result.success(true)
            }

            "stopCallMonitoring" -> {
                controller.stopObserving()
                result.success(true)
            }

            "acceptCall" -> {
                result.success(controller.acceptCall())
            }

            "declineCall" -> {
                result.success(controller.declineOrEndCall())
            }

            "isDefaultDialer" -> {
                result.success(controller.isDefaultDialer())
            }

            "requestDefaultDialer" -> {
                if (controller.isDefaultDialer()) {
                    result.success(true)
                    return
                }
                val intent = controller.buildDefaultDialerIntent()
                if (intent == null) {
                    result.success(false)
                    return
                }
                pendingRoleResult = result
                @Suppress("DEPRECATION")
                activity.startActivityForResult(intent, REQUEST_CODE_DIALER_ROLE)
            }

            "emitSimulatedIncomingCall" -> {
                val name = call.argument<String>("callerName") ?: "Aarav Sharma"
                val number = call.argument<String>("phoneNumber") ?: "+91 98765 43210"
                CallEventEmitter.emit(
                    "callStateChanged",
                    mapOf(
                        "state" to "ringing",
                        "phoneNumber" to number,
                        "callerName" to name,
                        "source" to "simulated",
                    ),
                )
                result.success(true)
            }

            else -> result.notImplemented()
        }
    }

    private fun requiredCallPermissions(): List<String> {
        val perms = mutableListOf(
            Manifest.permission.READ_PHONE_STATE,
            Manifest.permission.READ_CALL_LOG,
            Manifest.permission.ANSWER_PHONE_CALLS,
            Manifest.permission.READ_CONTACTS,
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            perms.add(Manifest.permission.POST_NOTIFICATIONS)
        }
        return perms
    }

    private fun checkCallPermissions(): Map<String, Any> {
        val readPhone = hasPerm(Manifest.permission.READ_PHONE_STATE)
        val readCallLog = hasPerm(Manifest.permission.READ_CALL_LOG)
        val answerCalls = hasPerm(Manifest.permission.ANSWER_PHONE_CALLS)
        val readContacts = hasPerm(Manifest.permission.READ_CONTACTS)

        return mapOf(
            "readPhoneState" to readPhone,
            "readCallLog" to readCallLog,
            "answerPhoneCalls" to answerCalls,
            "readContacts" to readContacts,
            "isDefaultDialer" to controller.isDefaultDialer(),
            "allRequiredGranted" to (readPhone && readCallLog && answerCalls),
        )
    }

    private fun hasPerm(permission: String): Boolean {
        return context.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED
    }

    companion object {
        private const val REQUEST_CODE_CALL_PERMS = 9106
        private const val REQUEST_CODE_DIALER_ROLE = 9107
    }
}

package com.smartconnect.smart_connect.bridge

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.plugin.common.MethodChannel

class BlePermissionHelper(private val activity: Activity) {
    private var pendingResult: MethodChannel.Result? = null
    private var requestedPermissions: List<String> = emptyList()

    fun requiredPermissions(role: String): List<String> {
        val perms = mutableListOf<String>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            perms.add(Manifest.permission.BLUETOOTH_CONNECT)
            if (role == "primary") {
                perms.add(Manifest.permission.BLUETOOTH_ADVERTISE)
            } else {
                perms.add(Manifest.permission.BLUETOOTH_SCAN)
            }
        } else {
            if (role != "primary") {
                perms.add(Manifest.permission.ACCESS_FINE_LOCATION)
            }
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            perms.add(Manifest.permission.POST_NOTIFICATIONS)
        }
        return perms
    }

    fun checkPermissions(context: Context, role: String): Map<String, Any> {
        val required = requiredPermissions(role)
        val denied = required.filter {
            context.checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED
        }
        return mapOf(
            "allGranted" to denied.isEmpty(),
            "deniedPermissions" to denied,
            "permanentlyDenied" to emptyList<String>(),
        )
    }

    fun requestPermissions(role: String, result: MethodChannel.Result) {
        val status = checkPermissions(activity, role)
        if (status["allGranted"] == true) {
            result.success(status)
            return
        }

        if (pendingResult != null) {
            result.error("PERMISSION_IN_PROGRESS", "A permission request is already active.", null)
            return
        }

        val toRequest = (status["deniedPermissions"] as List<*>).filterIsInstance<String>()
        requestedPermissions = toRequest
        pendingResult = result
        activity.requestPermissions(toRequest.toTypedArray(), REQUEST_CODE_BLE_PERMS)
    }

    fun handlePermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != REQUEST_CODE_BLE_PERMS) return false

        val resultCallback = pendingResult ?: return true
        pendingResult = null

        val denied = mutableListOf<String>()
        val permanentlyDenied = mutableListOf<String>()

        for (i in permissions.indices) {
            val perm = permissions[i]
            val granted = i < grantResults.size && grantResults[i] == PackageManager.PERMISSION_GRANTED
            if (!granted) {
                denied.add(perm)
                if (!activity.shouldShowRequestPermissionRationale(perm)) {
                    permanentlyDenied.add(perm)
                }
            }
        }

        resultCallback.success(
            mapOf(
                "allGranted" to denied.isEmpty(),
                "deniedPermissions" to denied,
                "permanentlyDenied" to permanentlyDenied,
            ),
        )
        return true
    }

    companion object {
        private const val REQUEST_CODE_BLE_PERMS = 9104
    }
}

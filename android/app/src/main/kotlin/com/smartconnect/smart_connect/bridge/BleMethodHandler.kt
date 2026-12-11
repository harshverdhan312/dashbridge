package com.smartconnect.smart_connect.bridge

import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import com.smartconnect.smart_connect.ble.BleEventEmitter
import com.smartconnect.smart_connect.ble.BleForegroundService
import com.smartconnect.smart_connect.ble.BleGattClientManager
import com.smartconnect.smart_connect.ble.BleGattServerManager
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class BleMethodHandler(
    private val context: Context,
    private val permissionHelper: BlePermissionHelper,
) : MethodChannel.MethodCallHandler {
    private val serverManager = BleGattServerManager(context)
    private val clientManager = BleGattClientManager(context)

    private var activeRole: String = "unassigned"
    private var receiverRegistered = false

    private val bluetoothStateReceiver = object : BroadcastReceiver() {
        override fun onReceive(ctx: Context, intent: Intent) {
            if (intent.action == BluetoothAdapter.ACTION_STATE_CHANGED) {
                val state = intent.getIntExtra(BluetoothAdapter.EXTRA_STATE, BluetoothAdapter.ERROR)
                val enabled = state == BluetoothAdapter.STATE_ON
                BleEventEmitter.emit("bluetoothState", mapOf("isEnabled" to enabled))
                if (state == BluetoothAdapter.STATE_TURNING_OFF || state == BluetoothAdapter.STATE_OFF) {
                    serverManager.stopAll()
                    clientManager.disconnect()
                    BleForegroundService.stop(context)
                }
            }
        }
    }

    fun registerReceivers() {
        if (receiverRegistered) return
        val filter = IntentFilter(BluetoothAdapter.ACTION_STATE_CHANGED)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.registerReceiver(bluetoothStateReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            context.registerReceiver(bluetoothStateReceiver, filter)
        }
        receiverRegistered = true
    }

    fun unregisterReceivers() {
        if (!receiverRegistered) return
        runCatching { context.unregisterReceiver(bluetoothStateReceiver) }
        receiverRegistered = false
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "initializeBluetooth" -> {
                val role = call.argument<String>("role") ?: "unassigned"
                activeRole = role
                val btManager = context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
                val adapter = btManager?.adapter
                val hasBle = context.packageManager.hasSystemFeature(PackageManager.FEATURE_BLUETOOTH_LE)
                val isEnabled = adapter?.isEnabled == true
                val canAdvertise = if (isEnabled) {
                    adapter?.isMultipleAdvertisementSupported == true ||
                        adapter?.bluetoothLeAdvertiser != null
                } else {
                    false
                }
                result.success(
                    mapOf(
                        "isSupported" to (adapter != null && hasBle),
                        "isEnabled" to isEnabled,
                        "canAdvertise" to canAdvertise,
                    ),
                )
            }

            "checkPermissions" -> {
                val role = call.argument<String>("role") ?: activeRole
                result.success(permissionHelper.checkPermissions(context, role))
            }

            "requestPermissions" -> {
                val role = call.argument<String>("role") ?: activeRole
                permissionHelper.requestPermissions(role, result)
            }

            "openAppSettings" -> {
                val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                    data = Uri.fromParts("package", context.packageName, null)
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                context.startActivity(intent)
                result.success(true)
            }

            "startAdvertising" -> {
                activeRole = "primary"
                val deviceName = call.argument<String>("deviceName")
                val infoJson = call.argument<String>("deviceInfoJson")
                val deviceIdHash = call.argument<String>("deviceIdHash")
                if (!infoJson.isNullOrBlank()) {
                    serverManager.deviceInfoJson = infoJson
                }
                val perms = permissionHelper.checkPermissions(context, "primary")
                if (perms["allGranted"] != true) {
                    result.error("PERMISSION_DENIED", "Bluetooth permissions are not granted.", perms)
                    return
                }
                BleForegroundService.start(context, "Primary Controller advertising via BLE")
                val started = serverManager.startAdvertising(deviceName, deviceIdHash)
                if (!started) {
                    BleForegroundService.stop(context)
                }
                result.success(started)
            }

            "stopAdvertising" -> {
                serverManager.stopAll()
                BleForegroundService.stop(context)
                result.success(true)
            }

            "startScan" -> {
                activeRole = "secondary"
                val perms = permissionHelper.checkPermissions(context, "secondary")
                if (perms["allGranted"] != true) {
                    result.error("PERMISSION_DENIED", "Bluetooth permissions are not granted.", perms)
                    return
                }
                result.success(clientManager.startScan())
            }

            "stopScan" -> {
                clientManager.stopScan()
                result.success(true)
            }

            "connectToDevice" -> {
                activeRole = "secondary"
                val address = call.argument<String>("address")
                if (address.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "Device address is required.", null)
                    return
                }
                val perms = permissionHelper.checkPermissions(context, "secondary")
                if (perms["allGranted"] != true) {
                    result.error("PERMISSION_DENIED", "Bluetooth permissions are not granted.", perms)
                    return
                }
                BleForegroundService.start(context, "Secondary Display connected via BLE")
                val started = clientManager.connect(address)
                if (!started) {
                    BleForegroundService.stop(context)
                }
                result.success(started)
            }

            "disconnect" -> {
                if (activeRole == "primary") {
                    serverManager.stopAll()
                } else {
                    clientManager.disconnect()
                }
                BleForegroundService.stop(context)
                result.success(true)
            }

            "sendPayload" -> {
                val payload = call.argument<String>("payload")
                if (payload == null) {
                    result.error("INVALID_ARGS", "Payload string is required.", null)
                    return
                }
                val sent = if (activeRole == "primary") {
                    serverManager.sendPayload(payload)
                } else {
                    clientManager.sendPayload(payload)
                }
                result.success(sent)
            }

            else -> result.notImplemented()
        }
    }
}

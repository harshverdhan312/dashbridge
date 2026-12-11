package com.smartconnect.smart_connect.ble

import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothGattServer
import android.bluetooth.BluetoothGattServerCallback
import android.bluetooth.BluetoothGattService
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.le.AdvertiseCallback
import android.bluetooth.le.AdvertiseData
import android.bluetooth.le.AdvertiseSettings
import android.bluetooth.le.BluetoothLeAdvertiser
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelUuid
import java.nio.charset.StandardCharsets
import java.util.ArrayDeque

@SuppressLint("MissingPermission")
class BleGattServerManager(private val context: Context) {
    private val bluetoothManager =
        context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
    private val adapter: BluetoothAdapter?
        get() = bluetoothManager?.adapter

    private val mainHandler = Handler(Looper.getMainLooper())
    private val reassemblyBuffer = BleReassemblyBuffer()
    private val queueLock = Any()
    private val outboundQueue = ArrayDeque<ByteArray>()

    private var gattServer: BluetoothGattServer? = null
    private var advertiser: BluetoothLeAdvertiser? = null
    private var txEventChar: BluetoothGattCharacteristic? = null
    private var connectedDevice: BluetoothDevice? = null
    private var isClientSubscribed = false
    private var negotiatedMtu = BleConstants.DEFAULT_MTU
    private var isAdvertising = false
    private var isSending = false

    @Volatile
    var deviceInfoJson: String = "{\"protocolVersion\":1,\"role\":\"primary\"}"

    private val sendTimeoutRunnable = Runnable {
        synchronized(queueLock) {
            isSending = false
            drainOutboundQueueLocked()
        }
    }

    private val advertiseCallback = object : AdvertiseCallback() {
        override fun onStartSuccess(settingsInEffect: AdvertiseSettings?) {
            isAdvertising = true
            BleEventEmitter.emit(
                "connectionState",
                mapOf(
                    "state" to "advertising",
                    "role" to "primary",
                    "mtu" to negotiatedMtu,
                ),
            )
        }

        override fun onStartFailure(errorCode: Int) {
            isAdvertising = false
            BleEventEmitter.emit(
                "error",
                mapOf(
                    "code" to "ADVERTISE_FAILED",
                    "message" to "BLE advertising failed with error code $errorCode",
                ),
            )
            BleEventEmitter.emit(
                "connectionState",
                mapOf("state" to "disconnected", "role" to "primary"),
            )
        }
    }

    private val gattServerCallback = object : BluetoothGattServerCallback() {
        override fun onConnectionStateChange(device: BluetoothDevice, status: Int, newState: Int) {
            if (newState == BluetoothProfile.STATE_CONNECTED) {
                connectedDevice = device
                isClientSubscribed = false
                negotiatedMtu = BleConstants.DEFAULT_MTU
                BleEventEmitter.emit(
                    "connectionState",
                    mapOf(
                        "state" to "connecting",
                        "role" to "primary",
                        "deviceAddress" to device.address,
                        "deviceName" to (safeDeviceName(device) ?: "Secondary Device"),
                        "mtu" to negotiatedMtu,
                    ),
                )
            } else if (newState == BluetoothProfile.STATE_DISCONNECTED) {
                if (connectedDevice?.address == device.address) {
                    clearClientState()
                    BleEventEmitter.emit(
                        "connectionState",
                        mapOf(
                            "state" to if (isAdvertising) "advertising" else "disconnected",
                            "role" to "primary",
                            "reason" to "Client disconnected (status=$status)",
                        ),
                    )
                }
            }
        }

        override fun onMtuChanged(device: BluetoothDevice, mtu: Int) {
            if (connectedDevice?.address == device.address) {
                negotiatedMtu = mtu
                BleEventEmitter.emit(
                    "mtuChanged",
                    mapOf("mtu" to mtu, "deviceAddress" to device.address),
                )
            }
        }

        override fun onDescriptorReadRequest(
            device: BluetoothDevice,
            requestId: Int,
            offset: Int,
            descriptor: BluetoothGattDescriptor,
        ) {
            if (descriptor.uuid == BleConstants.CCCD_UUID) {
                val value = if (isClientSubscribed) {
                    BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
                } else {
                    BluetoothGattDescriptor.DISABLE_NOTIFICATION_VALUE
                }
                gattServer?.sendResponse(device, requestId, BluetoothGatt.GATT_SUCCESS, offset, value)
            } else {
                gattServer?.sendResponse(device, requestId, BluetoothGatt.GATT_FAILURE, offset, null)
            }
        }

        override fun onDescriptorWriteRequest(
            device: BluetoothDevice,
            requestId: Int,
            descriptor: BluetoothGattDescriptor,
            preparedWrite: Boolean,
            responseNeeded: Boolean,
            offset: Int,
            value: ByteArray?,
        ) {
            if (descriptor.uuid == BleConstants.CCCD_UUID &&
                descriptor.characteristic.uuid == BleConstants.TX_EVENT_CHAR_UUID
            ) {
                val enabled = value != null &&
                    value.contentEquals(BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE)
                isClientSubscribed = enabled
                if (responseNeeded) {
                    gattServer?.sendResponse(device, requestId, BluetoothGatt.GATT_SUCCESS, offset, value)
                }
                if (enabled) {
                    BleEventEmitter.emit(
                        "connectionState",
                        mapOf(
                            "state" to "connected",
                            "role" to "primary",
                            "deviceAddress" to device.address,
                            "deviceName" to (safeDeviceName(device) ?: "Secondary Device"),
                            "mtu" to negotiatedMtu,
                        ),
                    )
                }
            } else if (responseNeeded) {
                gattServer?.sendResponse(device, requestId, BluetoothGatt.GATT_FAILURE, offset, null)
            }
        }

        override fun onCharacteristicReadRequest(
            device: BluetoothDevice,
            requestId: Int,
            offset: Int,
            characteristic: BluetoothGattCharacteristic,
        ) {
            if (characteristic.uuid == BleConstants.DEVICE_INFO_CHAR_UUID) {
                val bytes = deviceInfoJson.toByteArray(StandardCharsets.UTF_8)
                val slice = if (offset < bytes.size) bytes.copyOfRange(offset, bytes.size) else ByteArray(0)
                gattServer?.sendResponse(device, requestId, BluetoothGatt.GATT_SUCCESS, offset, slice)
            } else {
                gattServer?.sendResponse(device, requestId, BluetoothGatt.GATT_SUCCESS, offset, ByteArray(0))
            }
        }

        override fun onCharacteristicWriteRequest(
            device: BluetoothDevice,
            requestId: Int,
            characteristic: BluetoothGattCharacteristic,
            preparedWrite: Boolean,
            responseNeeded: Boolean,
            offset: Int,
            value: ByteArray?,
        ) {
            if (characteristic.uuid == BleConstants.RX_COMMAND_CHAR_UUID && value != null) {
                if (responseNeeded) {
                    gattServer?.sendResponse(device, requestId, BluetoothGatt.GATT_SUCCESS, offset, value)
                }
                val assembled = reassemblyBuffer.append(device.address, value)
                if (assembled != null) {
                    val json = String(assembled, StandardCharsets.UTF_8)
                    BleEventEmitter.emit(
                        "messageReceived",
                        mapOf(
                            "payload" to json,
                            "fromAddress" to device.address,
                        ),
                    )
                }
            } else if (responseNeeded) {
                gattServer?.sendResponse(device, requestId, BluetoothGatt.GATT_FAILURE, offset, null)
            }
        }

        override fun onNotificationSent(device: BluetoothDevice, status: Int) {
            mainHandler.removeCallbacks(sendTimeoutRunnable)
            synchronized(queueLock) {
                isSending = false
                if (status != BluetoothGatt.GATT_SUCCESS) {
                    BleEventEmitter.emit(
                        "error",
                        mapOf(
                            "code" to "NOTIFY_FAILED",
                            "message" to "GATT notification send failed (status=$status)",
                        ),
                    )
                }
                drainOutboundQueueLocked()
            }
        }
    }

    fun startAdvertising(deviceName: String?, deviceIdHashHex: String? = null): Boolean {
        val btAdapter = adapter ?: return false
        if (!btAdapter.isEnabled) return false

        if (!deviceName.isNullOrBlank()) {
            runCatching { btAdapter.name = deviceName.take(18) }
        }

        openGattServerIfNeeded()

        val bleAdvertiser = btAdapter.bluetoothLeAdvertiser
        if (bleAdvertiser == null) {
            BleEventEmitter.emit(
                "error",
                mapOf(
                    "code" to "ADVERTISE_UNSUPPORTED",
                    "message" to "This device chipset does not support BLE peripheral advertising.",
                ),
            )
            return false
        }

        stopAdvertisingOnly()
        advertiser = bleAdvertiser

        val settings = AdvertiseSettings.Builder()
            .setAdvertiseMode(AdvertiseSettings.ADVERTISE_MODE_LOW_LATENCY)
            .setConnectable(true)
            .setTimeout(0)
            .setTxPowerLevel(AdvertiseSettings.ADVERTISE_TX_POWER_HIGH)
            .build()

        // Keep primary advertisement minimal (21B <= 31B).
        val data = AdvertiseData.Builder()
            .setIncludeDeviceName(false)
            .setIncludeTxPowerLevel(false)
            .addServiceUuid(ParcelUuid(BleConstants.SERVICE_UUID))
            .build()

        val scanResponseBuilder = AdvertiseData.Builder()
            .setIncludeDeviceName(true)

        val hashBytes = hexTo4Bytes(deviceIdHashHex)
        if (hashBytes != null) {
            scanResponseBuilder.addServiceData(ParcelUuid(BleConstants.SERVICE_DATA_UUID), hashBytes)
        }

        bleAdvertiser.startAdvertising(settings, data, scanResponseBuilder.build(), advertiseCallback)
        return true
    }

    private fun hexTo4Bytes(hex: String?): ByteArray? {
        if (hex == null || hex.length < 8) return null
        return runCatching {
            ByteArray(4) { i ->
                hex.substring(i * 2, i * 2 + 2).toInt(16).toByte()
            }
        }.getOrNull()
    }

    fun stopAll() {
        stopAdvertisingOnly()
        connectedDevice?.let { device ->
            runCatching { gattServer?.cancelConnection(device) }
        }
        clearClientState()
        runCatching { gattServer?.close() }
        gattServer = null
        txEventChar = null
        BleEventEmitter.emit(
            "connectionState",
            mapOf("state" to "disconnected", "role" to "primary"),
        )
    }

    fun sendPayload(jsonPayload: String): Boolean {
        val device = connectedDevice ?: return false
        if (!isClientSubscribed || gattServer == null) return false

        val bytes = jsonPayload.toByteArray(StandardCharsets.UTF_8)
        val chunks = BleChunker.chunk(bytes, negotiatedMtu)

        synchronized(queueLock) {
            for (chunk in chunks) {
                outboundQueue.addLast(chunk)
            }
            drainOutboundQueueLocked()
        }
        return true
    }

    private fun stopAdvertisingOnly() {
        if (isAdvertising) {
            runCatching { advertiser?.stopAdvertising(advertiseCallback) }
            isAdvertising = false
        }
    }

    private fun openGattServerIfNeeded() {
        if (gattServer != null) return

        val server = bluetoothManager?.openGattServer(context, gattServerCallback) ?: return
        val service = BluetoothGattService(
            BleConstants.SERVICE_UUID,
            BluetoothGattService.SERVICE_TYPE_PRIMARY,
        )

        val txChar = BluetoothGattCharacteristic(
            BleConstants.TX_EVENT_CHAR_UUID,
            BluetoothGattCharacteristic.PROPERTY_NOTIFY or BluetoothGattCharacteristic.PROPERTY_READ,
            BluetoothGattCharacteristic.PERMISSION_READ,
        )
        val cccd = BluetoothGattDescriptor(
            BleConstants.CCCD_UUID,
            BluetoothGattDescriptor.PERMISSION_READ or BluetoothGattDescriptor.PERMISSION_WRITE,
        )
        txChar.addDescriptor(cccd)

        val rxChar = BluetoothGattCharacteristic(
            BleConstants.RX_COMMAND_CHAR_UUID,
            BluetoothGattCharacteristic.PROPERTY_WRITE or BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE,
            BluetoothGattCharacteristic.PERMISSION_WRITE,
        )

        val infoChar = BluetoothGattCharacteristic(
            BleConstants.DEVICE_INFO_CHAR_UUID,
            BluetoothGattCharacteristic.PROPERTY_READ,
            BluetoothGattCharacteristic.PERMISSION_READ,
        )

        service.addCharacteristic(txChar)
        service.addCharacteristic(rxChar)
        service.addCharacteristic(infoChar)

        server.addService(service)
        txEventChar = txChar
        gattServer = server
    }

    @Suppress("DEPRECATION")
    private fun drainOutboundQueueLocked() {
        if (isSending) return
        val next = outboundQueue.pollFirst() ?: return
        val device = connectedDevice
        val char = txEventChar
        val server = gattServer
        if (device == null || char == null || server == null || !isClientSubscribed) {
            outboundQueue.clear()
            return
        }

        isSending = true
        mainHandler.removeCallbacks(sendTimeoutRunnable)
        mainHandler.postDelayed(sendTimeoutRunnable, 2_000L)

        val dispatched = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            server.notifyCharacteristicChanged(device, char, false, next) == BluetoothGatt.GATT_SUCCESS
        } else {
            char.value = next
            server.notifyCharacteristicChanged(device, char, false)
        }

        if (!dispatched) {
            mainHandler.removeCallbacks(sendTimeoutRunnable)
            isSending = false
            outboundQueue.clear()
            BleEventEmitter.emit(
                "error",
                mapOf("code" to "NOTIFY_DISPATCH_FAILED", "message" to "Failed to dispatch GATT notification."),
            )
        }
    }

    private fun clearClientState() {
        mainHandler.removeCallbacks(sendTimeoutRunnable)
        synchronized(queueLock) {
            outboundQueue.clear()
            isSending = false
        }
        reassemblyBuffer.clear()
        connectedDevice = null
        isClientSubscribed = false
        negotiatedMtu = BleConstants.DEFAULT_MTU
    }

    private fun safeDeviceName(device: BluetoothDevice): String? =
        runCatching { device.name }.getOrNull()
}

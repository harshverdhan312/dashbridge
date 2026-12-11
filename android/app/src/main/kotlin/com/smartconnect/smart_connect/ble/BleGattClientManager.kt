package com.smartconnect.smart_connect.ble

import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.le.BluetoothLeScanner
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelUuid
import java.nio.charset.StandardCharsets
import java.util.ArrayDeque

@SuppressLint("MissingPermission")
class BleGattClientManager(private val context: Context) {
    private val bluetoothManager =
        context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
    private val adapter: BluetoothAdapter?
        get() = bluetoothManager?.adapter

    private val mainHandler = Handler(Looper.getMainLooper())
    private val reassemblyBuffer = BleReassemblyBuffer()
    private val queueLock = Any()
    private val writeQueue = ArrayDeque<ByteArray>()

    private var scanner: BluetoothLeScanner? = null
    private var isScanning = false
    private var gatt: BluetoothGatt? = null
    private var txEventChar: BluetoothGattCharacteristic? = null
    private var rxCommandChar: BluetoothGattCharacteristic? = null
    private var negotiatedMtu = BleConstants.DEFAULT_MTU
    private var mtuRequested = false
    private var isWriting = false
    private var isReady = false

    private val seenDevices = HashMap<String, Long>()

    private val connectTimeoutRunnable = Runnable {
        if (!isReady) {
            BleEventEmitter.emit(
                "error",
                mapOf("code" to "CONNECTION_TIMEOUT", "message" to "BLE connection timed out."),
            )
            disconnect()
        }
    }

    private val writeTimeoutRunnable = Runnable {
        synchronized(queueLock) {
            isWriting = false
            drainWriteQueueLocked()
        }
    }

    private val scanCallback = object : ScanCallback() {
        override fun onScanResult(callbackType: Int, result: ScanResult) {
            val device = result.device ?: return
            val now = System.currentTimeMillis()
            val lastSeen = seenDevices[device.address] ?: 0L
            if (now - lastSeen < 1_000L) return
            seenDevices[device.address] = now

            val name = result.scanRecord?.deviceName ?: runCatching { device.name }.getOrNull() ?: "Smart Connect Primary"
            val serviceData = result.scanRecord?.getServiceData(ParcelUuid(BleConstants.SERVICE_DATA_UUID))
            val deviceIdHash = serviceData?.joinToString("") { "%02x".format(it) }
            BleEventEmitter.emit(
                "deviceDiscovered",
                mapOf(
                    "address" to device.address,
                    "name" to name,
                    "rssi" to result.rssi,
                    "deviceIdHash" to deviceIdHash,
                ),
            )
        }

        override fun onScanFailed(errorCode: Int) {
            isScanning = false
            BleEventEmitter.emit(
                "error",
                mapOf("code" to "SCAN_FAILED", "message" to "BLE scan failed with code $errorCode"),
            )
            BleEventEmitter.emit("connectionState", mapOf("state" to "disconnected", "role" to "secondary"))
        }
    }

    private val gattCallback = object : BluetoothGattCallback() {
        override fun onConnectionStateChange(gatt: BluetoothGatt, status: Int, newState: Int) {
            if (status != BluetoothGatt.GATT_SUCCESS && newState != BluetoothProfile.STATE_CONNECTED) {
                mainHandler.removeCallbacks(connectTimeoutRunnable)
                val isGatt133 = status == 133
                closeGattInternal()
                BleEventEmitter.emit(
                    "error",
                    mapOf(
                        "code" to if (isGatt133) "GATT_ERROR_133" else "GATT_DISCONNECTED",
                        "message" to "GATT error status=$status",
                    ),
                )
                BleEventEmitter.emit(
                    "connectionState",
                    mapOf("state" to "disconnected", "role" to "secondary", "reason" to "status=$status"),
                )
                return
            }

            if (newState == BluetoothProfile.STATE_CONNECTED) {
                negotiatedMtu = BleConstants.DEFAULT_MTU
                mtuRequested = false
                isReady = false
                BleEventEmitter.emit(
                    "connectionState",
                    mapOf(
                        "state" to "discovering",
                        "role" to "secondary",
                        "deviceAddress" to gatt.device.address,
                        "deviceName" to (runCatching { gatt.device.name }.getOrNull() ?: "Primary Controller"),
                    ),
                )
                mainHandler.post {
                    val requested = if (!mtuRequested) {
                        mtuRequested = true
                        gatt.requestMtu(BleConstants.REQUESTED_MTU)
                    } else {
                        false
                    }
                    if (!requested) {
                        gatt.discoverServices()
                    }
                }
            } else if (newState == BluetoothProfile.STATE_DISCONNECTED) {
                mainHandler.removeCallbacks(connectTimeoutRunnable)
                closeGattInternal()
                BleEventEmitter.emit(
                    "connectionState",
                    mapOf("state" to "disconnected", "role" to "secondary", "reason" to "Peer disconnected"),
                )
            }
        }

        override fun onMtuChanged(gatt: BluetoothGatt, mtu: Int, status: Int) {
            negotiatedMtu = if (status == BluetoothGatt.GATT_SUCCESS) mtu else BleConstants.DEFAULT_MTU
            BleEventEmitter.emit("mtuChanged", mapOf("mtu" to negotiatedMtu))
            mainHandler.post { gatt.discoverServices() }
        }

        override fun onServicesDiscovered(gatt: BluetoothGatt, status: Int) {
            if (status != BluetoothGatt.GATT_SUCCESS) {
                BleEventEmitter.emit(
                    "error",
                    mapOf("code" to "SERVICE_DISCOVERY_FAILED", "message" to "Service discovery failed ($status)"),
                )
                disconnect()
                return
            }

            val service = gatt.getService(BleConstants.SERVICE_UUID)
            if (service == null) {
                BleEventEmitter.emit(
                    "error",
                    mapOf("code" to "SERVICE_NOT_FOUND", "message" to "Smart Connect GATT service not found on peer."),
                )
                disconnect()
                return
            }

            txEventChar = service.getCharacteristic(BleConstants.TX_EVENT_CHAR_UUID)
            rxCommandChar = service.getCharacteristic(BleConstants.RX_COMMAND_CHAR_UUID)

            val tx = txEventChar
            if (tx == null || rxCommandChar == null) {
                BleEventEmitter.emit(
                    "error",
                    mapOf("code" to "CHARACTERISTIC_MISSING", "message" to "Required TX/RX GATT characteristics missing."),
                )
                disconnect()
                return
            }

            gatt.setCharacteristicNotification(tx, true)
            val cccd = tx.getDescriptor(BleConstants.CCCD_UUID)
            if (cccd == null) {
                BleEventEmitter.emit(
                    "error",
                    mapOf("code" to "CCCD_MISSING", "message" to "TX_EVENT CCCD descriptor missing."),
                )
                disconnect()
                return
            }

            mainHandler.post {
                @Suppress("DEPRECATION")
                val wrote = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    gatt.writeDescriptor(cccd, BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE) ==
                        BluetoothGatt.GATT_SUCCESS
                } else {
                    cccd.value = BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
                    gatt.writeDescriptor(cccd)
                }
                if (!wrote) {
                    BleEventEmitter.emit(
                        "error",
                        mapOf("code" to "CCCD_WRITE_FAILED", "message" to "Failed to enable TX_EVENT notifications."),
                    )
                    disconnect()
                }
            }
        }

        override fun onDescriptorWrite(gatt: BluetoothGatt, descriptor: BluetoothGattDescriptor, status: Int) {
            if (descriptor.uuid == BleConstants.CCCD_UUID) {
                mainHandler.removeCallbacks(connectTimeoutRunnable)
                if (status == BluetoothGatt.GATT_SUCCESS) {
                    isReady = true
                    BleEventEmitter.emit(
                        "connectionState",
                        mapOf(
                            "state" to "connected",
                            "role" to "secondary",
                            "deviceAddress" to gatt.device.address,
                            "deviceName" to (runCatching { gatt.device.name }.getOrNull() ?: "Primary Controller"),
                            "mtu" to negotiatedMtu,
                        ),
                    )
                } else {
                    BleEventEmitter.emit(
                        "error",
                        mapOf("code" to "CCCD_FAILED", "message" to "CCCD write returned status=$status"),
                    )
                    disconnect()
                }
            }
        }

        override fun onCharacteristicChanged(
            gatt: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic,
            value: ByteArray,
        ) {
            handleInboundBytes(gatt.device.address, characteristic.uuid.toString(), value)
        }

        @Deprecated("Deprecated in API 33")
        @Suppress("DEPRECATION")
        override fun onCharacteristicChanged(
            gatt: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic,
        ) {
            val value = characteristic.value ?: return
            handleInboundBytes(gatt.device.address, characteristic.uuid.toString(), value)
        }

        override fun onCharacteristicWrite(
            gatt: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic,
            status: Int,
        ) {
            mainHandler.removeCallbacks(writeTimeoutRunnable)
            synchronized(queueLock) {
                isWriting = false
                if (status != BluetoothGatt.GATT_SUCCESS) {
                    BleEventEmitter.emit(
                        "error",
                        mapOf("code" to "WRITE_FAILED", "message" to "GATT write failed (status=$status)"),
                    )
                }
                drainWriteQueueLocked()
            }
        }
    }

    fun startScan(): Boolean {
        val btAdapter = adapter ?: return false
        if (!btAdapter.isEnabled) return false

        val leScanner = btAdapter.bluetoothLeScanner ?: return false
        stopScan()
        seenDevices.clear()
        scanner = leScanner

        val filter = ScanFilter.Builder()
            .setServiceUuid(ParcelUuid(BleConstants.SERVICE_UUID))
            .build()
        val settings = ScanSettings.Builder()
            .setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY)
            .build()

        isScanning = true
        leScanner.startScan(listOf(filter), settings, scanCallback)
        BleEventEmitter.emit("connectionState", mapOf("state" to "scanning", "role" to "secondary"))
        return true
    }

    fun stopScan() {
        if (isScanning) {
            runCatching { scanner?.stopScan(scanCallback) }
            isScanning = false
        }
    }

    fun connect(address: String): Boolean {
        val btAdapter = adapter ?: return false
        if (!btAdapter.isEnabled) return false

        stopScan()
        closeGattInternal()

        val device = runCatching { btAdapter.getRemoteDevice(address) }.getOrNull() ?: return false
        BleEventEmitter.emit(
            "connectionState",
            mapOf(
                "state" to "connecting",
                "role" to "secondary",
                "deviceAddress" to address,
                "deviceName" to (runCatching { device.name }.getOrNull() ?: "Primary Controller"),
            ),
        )

        mainHandler.removeCallbacks(connectTimeoutRunnable)
        mainHandler.postDelayed(connectTimeoutRunnable, BleConstants.CONNECTION_TIMEOUT_MS)

        gatt = device.connectGatt(context, false, gattCallback, BluetoothDevice.TRANSPORT_LE)
        return gatt != null
    }

    fun disconnect() {
        stopScan()
        mainHandler.removeCallbacks(connectTimeoutRunnable)
        closeGattInternal()
        BleEventEmitter.emit("connectionState", mapOf("state" to "disconnected", "role" to "secondary"))
    }

    fun sendPayload(jsonPayload: String): Boolean {
        if (!isReady || gatt == null || rxCommandChar == null) return false

        val bytes = jsonPayload.toByteArray(StandardCharsets.UTF_8)
        val chunks = BleChunker.chunk(bytes, negotiatedMtu)

        synchronized(queueLock) {
            for (chunk in chunks) {
                writeQueue.addLast(chunk)
            }
            drainWriteQueueLocked()
        }
        return true
    }

    @Suppress("DEPRECATION")
    private fun drainWriteQueueLocked() {
        if (isWriting) return
        val next = writeQueue.pollFirst() ?: return
        val activeGatt = gatt
        val rx = rxCommandChar
        if (activeGatt == null || rx == null || !isReady) {
            writeQueue.clear()
            return
        }

        isWriting = true
        mainHandler.removeCallbacks(writeTimeoutRunnable)
        mainHandler.postDelayed(writeTimeoutRunnable, 2_000L)

        val dispatched = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            activeGatt.writeCharacteristic(
                rx,
                next,
                BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT,
            ) == BluetoothGatt.GATT_SUCCESS
        } else {
            rx.writeType = BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
            rx.value = next
            activeGatt.writeCharacteristic(rx)
        }

        if (!dispatched) {
            mainHandler.removeCallbacks(writeTimeoutRunnable)
            isWriting = false
            writeQueue.clear()
            BleEventEmitter.emit(
                "error",
                mapOf("code" to "WRITE_DISPATCH_FAILED", "message" to "Failed to dispatch GATT characteristic write."),
            )
        }
    }

    private fun handleInboundBytes(sourceAddress: String, charUuid: String, value: ByteArray) {
        if (!charUuid.equals(BleConstants.TX_EVENT_CHAR_UUID.toString(), ignoreCase = true)) return
        val assembled = reassemblyBuffer.append(sourceAddress, value) ?: return
        val json = String(assembled, StandardCharsets.UTF_8)
        BleEventEmitter.emit(
            "messageReceived",
            mapOf("payload" to json, "fromAddress" to sourceAddress),
        )
    }

    private fun closeGattInternal() {
        mainHandler.removeCallbacks(writeTimeoutRunnable)
        synchronized(queueLock) {
            writeQueue.clear()
            isWriting = false
        }
        reassemblyBuffer.clear()
        isReady = false
        txEventChar = null
        rxCommandChar = null
        negotiatedMtu = BleConstants.DEFAULT_MTU
        mtuRequested = false
        gatt?.let { active ->
            runCatching { active.disconnect() }
            runCatching { active.close() }
        }
        gatt = null
    }
}

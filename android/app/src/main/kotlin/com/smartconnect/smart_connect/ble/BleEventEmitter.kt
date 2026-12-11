package com.smartconnect.smart_connect.ble

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel

/**
 * Thread-safe bridge emitting native BLE events to Flutter on the main thread.
 */
object BleEventEmitter : EventChannel.StreamHandler {
    private val mainHandler = Handler(Looper.getMainLooper())
    @Volatile
    private var eventSink: EventChannel.EventSink? = null

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    fun emit(eventType: String, data: Map<String, Any?> = emptyMap()) {
        val payload = HashMap<String, Any?>(data.size + 2)
        payload.putAll(data)
        payload["event"] = eventType
        payload["timestampMs"] = System.currentTimeMillis()

        mainHandler.post {
            eventSink?.success(payload)
        }
    }
}

package com.smartconnect.smart_connect

import android.content.Intent
import com.smartconnect.smart_connect.ble.BleEventEmitter
import com.smartconnect.smart_connect.bridge.BleMethodHandler
import com.smartconnect.smart_connect.bridge.BlePermissionHelper
import com.smartconnect.smart_connect.bridge.CallMethodHandler
import com.smartconnect.smart_connect.bridge.NavigationMethodHandler
import com.smartconnect.smart_connect.bridge.NotificationMethodHandler
import com.smartconnect.smart_connect.calls.CallEventEmitter
import com.smartconnect.smart_connect.navigation.MapplsApiHelper
import com.smartconnect.smart_connect.navigation.MapplsMapViewFactory
import com.smartconnect.smart_connect.navigation.NavigationEventEmitter
import com.smartconnect.smart_connect.notifications.NotificationEventEmitter
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private lateinit var permissionHelper: BlePermissionHelper
    private lateinit var bleMethodHandler: BleMethodHandler
    private lateinit var navigationMethodHandler: NavigationMethodHandler
    private lateinit var notificationMethodHandler: NotificationMethodHandler
    private lateinit var callMethodHandler: CallMethodHandler

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MapplsApiHelper.ensureInitialized(applicationContext)

        flutterEngine.platformViewsController.registry.registerViewFactory(
            "com.smartconnect.smart_connect/mappls_map_view",
            MapplsMapViewFactory(flutterEngine.dartExecutor.binaryMessenger),
        )

        permissionHelper = BlePermissionHelper(this)
        bleMethodHandler = BleMethodHandler(applicationContext, permissionHelper).apply {
            registerReceivers()
        }
        navigationMethodHandler = NavigationMethodHandler(this, applicationContext).apply {
            startMonitoring()
        }
        notificationMethodHandler = NotificationMethodHandler(applicationContext)
        callMethodHandler = CallMethodHandler(this, applicationContext)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.smartconnect.smart_connect/ble_methods",
        ).setMethodCallHandler(bleMethodHandler)

        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.smartconnect.smart_connect/ble_events",
        ).setStreamHandler(BleEventEmitter)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.smartconnect.smart_connect/nav_methods",
        ).setMethodCallHandler(navigationMethodHandler)

        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.smartconnect.smart_connect/nav_events",
        ).setStreamHandler(NavigationEventEmitter)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.smartconnect.smart_connect/notification_methods",
        ).setMethodCallHandler(notificationMethodHandler)

        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.smartconnect.smart_connect/notification_events",
        ).setStreamHandler(NotificationEventEmitter)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.smartconnect.smart_connect/call_methods",
        ).setMethodCallHandler(callMethodHandler)

        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.smartconnect.smart_connect/call_events",
        ).setStreamHandler(CallEventEmitter)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        if (::permissionHelper.isInitialized &&
            permissionHelper.handlePermissionsResult(requestCode, permissions, grantResults)
        ) {
            return
        }
        if (::navigationMethodHandler.isInitialized &&
            navigationMethodHandler.handlePermissionsResult(requestCode, permissions, grantResults)
        ) {
            return
        }
        if (::callMethodHandler.isInitialized &&
            callMethodHandler.handlePermissionsResult(requestCode, permissions, grantResults)
        ) {
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (::callMethodHandler.isInitialized &&
            callMethodHandler.handleActivityResult(requestCode)
        ) {
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onDestroy() {
        if (::bleMethodHandler.isInitialized) {
            bleMethodHandler.unregisterReceivers()
        }
        if (::navigationMethodHandler.isInitialized) {
            navigationMethodHandler.stopMonitoring()
        }
        if (::callMethodHandler.isInitialized) {
            callMethodHandler.stop()
        }
        super.onDestroy()
    }
}

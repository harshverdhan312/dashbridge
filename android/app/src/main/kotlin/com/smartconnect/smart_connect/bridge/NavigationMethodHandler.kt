package com.smartconnect.smart_connect.bridge

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.view.WindowManager
import java.util.concurrent.atomic.AtomicBoolean
import com.smartconnect.smart_connect.connectivity.DeviceTelemetryHelper
import com.smartconnect.smart_connect.connectivity.HotspotIntentHelper
import com.smartconnect.smart_connect.connectivity.NetworkTelemetryMonitor
import com.smartconnect.smart_connect.navigation.MapplsApiHelper
import com.smartconnect.smart_connect.navigation.NavigationForegroundService
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class NavigationMethodHandler(
    private val activity: Activity,
    private val context: Context,
) : MethodChannel.MethodCallHandler {
    private val networkMonitor = NetworkTelemetryMonitor(context)
    private var pendingLocationResult: MethodChannel.Result? = null

    fun startMonitoring() {
        networkMonitor.start()
    }

    fun stopMonitoring() {
        networkMonitor.stop()
    }

    fun handlePermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != REQUEST_CODE_LOC_PERMS) return false
        val result = pendingLocationResult ?: return true
        pendingLocationResult = null

        val granted = permissions.indices.any { idx ->
            (permissions[idx] == Manifest.permission.ACCESS_FINE_LOCATION ||
                permissions[idx] == Manifest.permission.ACCESS_COARSE_LOCATION) &&
                idx < grantResults.size &&
                grantResults[idx] == PackageManager.PERMISSION_GRANTED
        }
        result.success(granted)
        return true
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "checkLocationPermission" -> {
                result.success(hasLocationPermission())
            }

            "requestLocationPermission" -> {
                if (hasLocationPermission()) {
                    result.success(true)
                    return
                }
                if (pendingLocationResult != null) {
                    result.error("PERMISSION_IN_PROGRESS", "Location permission prompt already open.", null)
                    return
                }
                pendingLocationResult = result
                activity.requestPermissions(
                    arrayOf(
                        Manifest.permission.ACCESS_FINE_LOCATION,
                        Manifest.permission.ACCESS_COARSE_LOCATION,
                    ),
                    REQUEST_CODE_LOC_PERMS,
                )
            }

            "startLocationTracking" -> {
                if (!hasLocationPermission()) {
                    result.error("PERMISSION_DENIED", "Location permission not granted.", null)
                    return
                }
                val destinationName = call.argument<String>("destinationName") ?: "Destination"
                NavigationForegroundService.start(context, destinationName)
                result.success(true)
            }

            "stopLocationTracking" -> {
                NavigationForegroundService.stop(context)
                result.success(true)
            }

            "getLastKnownLocation" -> {
                if (!hasLocationPermission()) {
                    result.success(null)
                    return
                }
                val locMgr = context.getSystemService(Context.LOCATION_SERVICE) as? LocationManager
                val loc = locMgr?.let { NavigationForegroundService.getBestLastKnownLocation(it) }
                result.success(loc?.let { locationToMap(it) })
            }

            "getCurrentLocation" -> {
                if (!hasLocationPermission()) {
                    result.success(null)
                    return
                }
                fetchFreshLocationOnce(result)
            }

            "getConnectivityStatus" -> {
                result.success(networkMonitor.currentStatus())
            }

            "getDeviceTelemetry" -> {
                val combined = HashMap<String, Any>()
                combined.putAll(networkMonitor.currentStatus())
                combined.putAll(DeviceTelemetryHelper.getBatteryInfo(context))
                combined["ignoringBatteryOptimizations"] =
                    DeviceTelemetryHelper.isIgnoringBatteryOptimizations(context)
                result.success(combined)
            }

            "requestIgnoreBatteryOptimizations" -> {
                result.success(DeviceTelemetryHelper.openIgnoreBatteryOptimizations(context))
            }

            "openHotspotSettings" -> {
                result.success(HotspotIntentHelper.openHotspotSettings(context))
            }

            "openWifiSettings" -> {
                result.success(HotspotIntentHelper.openWifiSettings(context))
            }

            "openLocationSettings" -> {
                result.success(HotspotIntentHelper.openLocationSettings(context))
            }

            "setKeepScreenOn" -> {
                val enabled = call.argument<Boolean>("enabled") == true
                activity.runOnUiThread {
                    if (enabled) {
                        activity.window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    } else {
                        activity.window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    }
                }
                result.success(true)
            }

            "mapplsAutoSuggest" -> {
                val query = call.argument<String>("query").orEmpty()
                val lat = call.argument<Double>("proximityLat")
                val lng = call.argument<Double>("proximityLng")
                MapplsApiHelper.searchAutoSuggest(context, query, lat, lng, result)
            }

            "resolveMapplsPin" -> {
                val pin = call.argument<String>("mapplsPin").orEmpty()
                MapplsApiHelper.resolvePlacePin(context, pin, result)
            }

            "mapplsDirections" -> {
                val originLat = call.argument<Double>("originLat")
                val originLng = call.argument<Double>("originLng")
                val destLat = call.argument<Double>("destLat")
                val destLng = call.argument<Double>("destLng")
                if (originLat == null || originLng == null || destLat == null || destLng == null) {
                    result.error("INVALID_ARGS", "Origin and destination coordinates are required.", null)
                    return
                }
                MapplsApiHelper.calculateDirections(context, originLat, originLng, destLat, destLng, result)
            }

            else -> result.notImplemented()
        }
    }

    private fun locationToMap(loc: Location): Map<String, Any> = mapOf(
        "latitude" to loc.latitude,
        "longitude" to loc.longitude,
        "speedMps" to if (loc.hasSpeed()) loc.speed.toDouble() else 0.0,
        "bearing" to if (loc.hasBearing()) loc.bearing.toDouble() else 0.0,
        "accuracyMeters" to if (loc.hasAccuracy()) loc.accuracy.toDouble() else 50.0,
    )

    @SuppressLint("MissingPermission")
    private fun fetchFreshLocationOnce(result: MethodChannel.Result) {
        val locMgr = context.getSystemService(Context.LOCATION_SERVICE) as? LocationManager
        if (locMgr == null) {
            result.success(null)
            return
        }

        val cached = NavigationForegroundService.getBestLastKnownLocation(locMgr)
        if (cached != null && System.currentTimeMillis() - cached.time < 120_000L) {
            result.success(locationToMap(cached))
            return
        }

        val provider = when {
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                locMgr.isProviderEnabled(LocationManager.FUSED_PROVIDER) ->
                LocationManager.FUSED_PROVIDER
            locMgr.isProviderEnabled(LocationManager.NETWORK_PROVIDER) ->
                LocationManager.NETWORK_PROVIDER
            locMgr.isProviderEnabled(LocationManager.GPS_PROVIDER) ->
                LocationManager.GPS_PROVIDER
            else -> {
                result.success(cached?.let { locationToMap(it) })
                return
            }
        }

        val completed = AtomicBoolean(false)
        val mainHandler = Handler(Looper.getMainLooper())

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val cancelSignal = CancellationSignal()
            mainHandler.postDelayed({
                if (completed.compareAndSet(false, true)) {
                    cancelSignal.cancel()
                    result.success(cached?.let { locationToMap(it) })
                }
            }, 4_000L)

            locMgr.getCurrentLocation(
                provider,
                cancelSignal,
                context.mainExecutor,
            ) { loc ->
                if (completed.compareAndSet(false, true)) {
                    val chosen = loc ?: cached
                    result.success(chosen?.let { locationToMap(it) })
                }
            }
        } else {
            val listener = object : LocationListener {
                override fun onLocationChanged(location: Location) {
                    if (completed.compareAndSet(false, true)) {
                        result.success(locationToMap(location))
                    }
                }

                @Deprecated("Deprecated in API 29")
                override fun onStatusChanged(p: String?, s: Int, e: Bundle?) {}
            }
            mainHandler.postDelayed({
                if (completed.compareAndSet(false, true)) {
                    runCatching { locMgr.removeUpdates(listener) }
                    result.success(cached?.let { locationToMap(it) })
                }
            }, 4_000L)

            @Suppress("DEPRECATION")
            locMgr.requestSingleUpdate(provider, listener, Looper.getMainLooper())
        }
    }

    private fun hasLocationPermission(): Boolean {
        return context.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED ||
            context.checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED
    }

    companion object {
        private const val REQUEST_CODE_LOC_PERMS = 9105
    }
}

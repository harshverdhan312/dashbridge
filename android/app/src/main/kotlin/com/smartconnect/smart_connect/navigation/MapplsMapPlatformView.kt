package com.smartconnect.smart_connect.navigation

import android.content.Context
import android.graphics.Color
import android.view.View
import com.mappls.sdk.maps.MapView
import com.mappls.sdk.maps.MapplsMap
import com.mappls.sdk.maps.OnMapReadyCallback
import com.mappls.sdk.maps.Style
import com.mappls.sdk.maps.annotations.Marker
import com.mappls.sdk.maps.annotations.MarkerOptions
import com.mappls.sdk.maps.annotations.Polyline
import com.mappls.sdk.maps.annotations.PolylineOptions
import com.mappls.sdk.maps.camera.CameraPosition
import com.mappls.sdk.maps.camera.CameraUpdateFactory
import com.mappls.sdk.maps.geometry.LatLng
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

class MapplsMapViewFactory(
    private val messenger: BinaryMessenger,
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        @Suppress("UNCHECKED_CAST")
        val creationParams = args as? Map<String, Any?>
        return MapplsPlatformView(context, messenger, viewId, creationParams)
    }
}

class MapplsPlatformView(
    private val context: Context,
    messenger: BinaryMessenger,
    viewId: Int,
    creationParams: Map<String, Any?>?,
) : PlatformView, MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(
        messenger,
        "com.smartconnect.smart_connect/mappls_map_view_$viewId",
    )
    private val mapView: MapView
    private var mapplsMap: MapplsMap? = null
    private var routePolyline: Polyline? = null
    private var destinationMarker: Marker? = null
    private var userMarker: Marker? = null

    private var pendingPolyline: List<LatLng>? = null
    private var pendingDestLatLng: LatLng? = null
    private var pendingDestTitle: String? = null
    private var pendingUserLatLng: LatLng? = null

    init {
        MapplsApiHelper.ensureInitialized(context)
        mapView = MapView(context)
        mapView.onCreate(null)
        mapView.onStart()
        mapView.onResume()
        channel.setMethodCallHandler(this)

        val initLat = (creationParams?.get("initialLat") as? Number)?.toDouble() ?: 26.449923
        val initLng = (creationParams?.get("initialLng") as? Number)?.toDouble() ?: 80.192481
        val initZoom = (creationParams?.get("initialZoom") as? Number)?.toDouble() ?: 14.5

        mapView.getMapAsync(
            object : OnMapReadyCallback {
                override fun onMapReady(map: MapplsMap) {
                    mapplsMap = map
                    map.cameraPosition = CameraPosition.Builder()
                        .target(LatLng(initLat, initLng))
                        .zoom(initZoom)
                        .build()

                    applyPreferredDarkStyle(map)

                    map.addOnCameraMoveStartedListener(
                        MapplsMap.OnCameraMoveStartedListener { reason ->
                            if (reason == MapplsMap.OnCameraMoveStartedListener.REASON_API_GESTURE) {
                                channel.invokeMethod("onUserPan", null)
                            }
                        },
                    )

                    flushPendingOverlays()
                }

                override fun onMapError(code: Int, message: String?) {
                    // Map initialization error handled gracefully without crash.
                }
            },
        )
    }

    private fun applyPreferredDarkStyle(map: MapplsMap) {
        val available = runCatching { map.mapplsAvailableStyles }.getOrNull().orEmpty()
        val darkStyle = available.firstOrNull {
            val name = it.name?.lowercase().orEmpty()
            val display = it.displayName?.lowercase().orEmpty()
            name.contains("dark") || name.contains("night") ||
                display.contains("dark") || display.contains("night")
        }
        val targetStyle = darkStyle?.name ?: "dark"
        runCatching {
            map.setMapplsStyle(
                targetStyle,
                object : Style.OnStyleLoaded {
                    override fun onStyleLoaded(style: Style) {
                        flushPendingOverlays()
                    }
                },
            )
        }
    }

    override fun getView(): View = mapView

    override fun dispose() {
        channel.setMethodCallHandler(null)
        runCatching {
            mapView.onPause()
            mapView.onStop()
            mapView.onDestroy()
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "updateCamera" -> {
                val lat = call.argument<Double>("lat") ?: return result.success(false)
                val lng = call.argument<Double>("lng") ?: return result.success(false)
                val zoom = call.argument<Double>("zoom") ?: 16.0
                val bearing = call.argument<Double>("bearing") ?: 0.0
                val tilt = call.argument<Double>("tilt") ?: 35.0
                val cam = CameraPosition.Builder()
                    .target(LatLng(lat, lng))
                    .zoom(zoom)
                    .bearing(bearing)
                    .tilt(tilt)
                    .build()
                mapplsMap?.animateCamera(CameraUpdateFactory.newCameraPosition(cam), 500)
                result.success(true)
            }

            "setRoute" -> {
                val rawPoints = call.argument<List<List<Double>>>("points").orEmpty()
                val destLat = call.argument<Double>("destLat")
                val destLng = call.argument<Double>("destLng")
                val destName = call.argument<String>("destName") ?: "Destination"

                pendingPolyline = rawPoints.mapNotNull { pair ->
                    if (pair.size >= 2) LatLng(pair[0], pair[1]) else null
                }
                if (destLat != null && destLng != null) {
                    pendingDestLatLng = LatLng(destLat, destLng)
                    pendingDestTitle = destName
                }
                flushPendingOverlays()
                result.success(true)
            }

            "updateUserLocation" -> {
                val lat = call.argument<Double>("lat") ?: return result.success(false)
                val lng = call.argument<Double>("lng") ?: return result.success(false)
                pendingUserLatLng = LatLng(lat, lng)
                flushPendingOverlays()
                result.success(true)
            }

            else -> result.notImplemented()
        }
    }

    private fun flushPendingOverlays() {
        val map = mapplsMap ?: return

        val points = pendingPolyline
        if (points != null && points.size >= 2) {
            routePolyline?.let { map.removePolyline(it) }
            routePolyline = map.addPolyline(
                PolylineOptions()
                    .addAll(points)
                    .color(Color.parseColor("#00E676"))
                    .width(6.5f),
            )
        }

        val dest = pendingDestLatLng
        if (dest != null) {
            destinationMarker?.let { map.removeMarker(it) }
            destinationMarker = map.addMarker(
                MarkerOptions()
                    .position(dest)
                    .title(pendingDestTitle ?: "Destination"),
            )
        }

        val user = pendingUserLatLng
        if (user != null) {
            userMarker?.let { map.removeMarker(it) }
            userMarker = map.addMarker(
                MarkerOptions()
                    .position(user)
                    .title("You"),
            )
        }
    }
}

package com.smartconnect.smart_connect.navigation

import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.os.Looper
import com.smartconnect.smart_connect.MainActivity

@SuppressLint("MissingPermission")
class NavigationForegroundService : Service() {
    private var locationManager: LocationManager? = null
    private var isTracking = false

    private val locationListener = object : LocationListener {
        override fun onLocationChanged(location: Location) {
            emitLocation(location)
        }

        @Deprecated("Deprecated in API 29")
        override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}

        override fun onProviderEnabled(provider: String) {
            NavigationEventEmitter.emit(
                "gpsStatus",
                mapOf("isGpsEnabled" to isGpsProviderEnabled()),
            )
        }

        override fun onProviderDisabled(provider: String) {
            NavigationEventEmitter.emit(
                "gpsStatus",
                mapOf("isGpsEnabled" to isGpsProviderEnabled()),
            )
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopLocationUpdates()
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            return START_NOT_STICKY
        }

        val destinationName = intent?.getStringExtra(EXTRA_DESTINATION_NAME) ?: "Active Route"
        ensureNotificationChannel()
        val notification = buildNotification("Navigating to $destinationName")

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }

        startLocationUpdates()
        return START_STICKY
    }

    override fun onDestroy() {
        stopLocationUpdates()
        super.onDestroy()
    }

    private fun startLocationUpdates() {
        if (isTracking) return
        val manager = getSystemService(Context.LOCATION_SERVICE) as? LocationManager ?: return
        locationManager = manager

        NavigationEventEmitter.emit(
            "gpsStatus",
            mapOf("isGpsEnabled" to isGpsProviderEnabled()),
        )

        // Emit most recent cached fix immediately so routing starts fast.
        val cached = getBestLastKnownLocation(manager)
        if (cached != null) {
            emitLocation(cached)
        }

        if (manager.isProviderEnabled(LocationManager.GPS_PROVIDER)) {
            runCatching {
                manager.requestLocationUpdates(
                    LocationManager.GPS_PROVIDER,
                    1_000L,
                    2.0f,
                    locationListener,
                    Looper.getMainLooper(),
                )
            }
        }
        if (manager.isProviderEnabled(LocationManager.NETWORK_PROVIDER)) {
            runCatching {
                manager.requestLocationUpdates(
                    LocationManager.NETWORK_PROVIDER,
                    3_000L,
                    10.0f,
                    locationListener,
                    Looper.getMainLooper(),
                )
            }
        }
        isTracking = true
    }

    private fun stopLocationUpdates() {
        if (!isTracking) return
        runCatching { locationManager?.removeUpdates(locationListener) }
        isTracking = false
    }

    private fun isGpsProviderEnabled(): Boolean {
        val manager = locationManager ?: (getSystemService(Context.LOCATION_SERVICE) as? LocationManager)
        return manager?.isProviderEnabled(LocationManager.GPS_PROVIDER) == true
    }

    private fun emitLocation(location: Location) {
        NavigationEventEmitter.emit(
            "locationUpdate",
            mapOf(
                "latitude" to location.latitude,
                "longitude" to location.longitude,
                "speedMps" to if (location.hasSpeed()) location.speed.toDouble() else 0.0,
                "bearing" to if (location.hasBearing()) location.bearing.toDouble() else 0.0,
                "accuracyMeters" to if (location.hasAccuracy()) location.accuracy.toDouble() else 50.0,
                "provider" to (location.provider ?: "unknown"),
            ),
        )
    }

    private fun ensureNotificationChannel() {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return

        val channel = NotificationChannel(
            CHANNEL_ID,
            "Smart Connect Navigation",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "Keeps GPS turn-by-turn navigation active."
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }

    private fun buildNotification(text: String): Notification {
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pendingIntent = PendingIntent.getActivity(
            this,
            1,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        return Notification.Builder(this, CHANNEL_ID)
            .setContentTitle("Smart Connect Navigation")
            .setContentText(text)
            .setSmallIcon(android.R.drawable.ic_menu_mylocation)
            .setContentIntent(pendingIntent)
            .setOngoing(true)
            .build()
    }

    companion object {
        private const val CHANNEL_ID = "smart_connect_nav_channel"
        private const val NOTIFICATION_ID = 4102
        private const val EXTRA_DESTINATION_NAME = "destinationName"
        private const val ACTION_START = "com.smartconnect.ACTION_START_NAV_FGS"
        private const val ACTION_STOP = "com.smartconnect.ACTION_STOP_NAV_FGS"

        fun start(context: Context, destinationName: String) {
            val intent = Intent(context, NavigationForegroundService::class.java).apply {
                action = ACTION_START
                putExtra(EXTRA_DESTINATION_NAME, destinationName)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun stop(context: Context) {
            val intent = Intent(context, NavigationForegroundService::class.java).apply {
                action = ACTION_STOP
            }
            runCatching { context.startService(intent) }
        }

        @SuppressLint("MissingPermission")
        fun getBestLastKnownLocation(manager: LocationManager): Location? {
            val gps = runCatching { manager.getLastKnownLocation(LocationManager.GPS_PROVIDER) }.getOrNull()
            val net = runCatching { manager.getLastKnownLocation(LocationManager.NETWORK_PROVIDER) }.getOrNull()
            return when {
                gps != null && net != null -> if (gps.time >= net.time) gps else net
                gps != null -> gps
                else -> net
            }
        }
    }
}

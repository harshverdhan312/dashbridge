package com.smartconnect.smart_connect.connectivity

import android.content.Context
import android.location.LocationManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import com.smartconnect.smart_connect.navigation.NavigationEventEmitter

class NetworkTelemetryMonitor(private val context: Context) {
    private val connectivityManager =
        context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
    private var registered = false

    private val networkCallback = object : ConnectivityManager.NetworkCallback() {
        override fun onAvailable(network: Network) {
            emitSnapshot()
        }

        override fun onLost(network: Network) {
            emitSnapshot()
        }

        override fun onCapabilitiesChanged(network: Network, networkCapabilities: NetworkCapabilities) {
            emitSnapshot()
        }
    }

    fun start() {
        if (registered) return
        runCatching {
            connectivityManager?.registerDefaultNetworkCallback(networkCallback)
            registered = true
        }
        emitSnapshot()
    }

    fun stop() {
        if (!registered) return
        runCatching { connectivityManager?.unregisterNetworkCallback(networkCallback) }
        registered = false
    }

    fun currentStatus(): Map<String, Any> {
        val activeNetwork = connectivityManager?.activeNetwork
        val caps = activeNetwork?.let { connectivityManager?.getNetworkCapabilities(it) }
        val isWifi = caps?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true
        val hasInternet = caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) == true &&
            caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)

        val locMgr = context.getSystemService(Context.LOCATION_SERVICE) as? LocationManager
        val isGpsEnabled = locMgr?.isProviderEnabled(LocationManager.GPS_PROVIDER) == true

        return mapOf(
            "isWifiConnected" to isWifi,
            "hasValidatedInternet" to hasInternet,
            "isGpsEnabled" to isGpsEnabled,
        )
    }

    private fun emitSnapshot() {
        NavigationEventEmitter.emit("connectivityStatus", currentStatus())
    }
}

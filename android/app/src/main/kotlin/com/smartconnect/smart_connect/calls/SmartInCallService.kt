package com.smartconnect.smart_connect.calls

import android.telecom.Call
import android.telecom.InCallService
import android.telecom.VideoProfile

/**
 * Tier 2 InCallService used when Smart Connect holds ROLE_DIALER (Default Phone App).
 * Guarantees programmatic answer() and disconnect() across restrictive OEMs.
 */
class SmartInCallService : InCallService() {
    private val callCallback = object : Call.Callback() {
        override fun onStateChanged(call: Call, state: Int) {
            emitInCallState(call, state)
        }
    }

    override fun onCallAdded(call: Call) {
        super.onCallAdded(call)
        activeCall = call
        call.registerCallback(callCallback)
        val state = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.S) {
            call.details.state
        } else {
            @Suppress("DEPRECATION")
            call.state
        }
        emitInCallState(call, state)
    }

    override fun onCallRemoved(call: Call) {
        super.onCallRemoved(call)
        call.unregisterCallback(callCallback)
        if (activeCall == call) {
            activeCall = null
        }
        CallEventEmitter.emit(
            "callStateChanged",
            mapOf(
                "state" to "ended",
                "source" to "inCallService",
            ),
        )
    }

    private fun emitInCallState(call: Call, state: Int) {
        val number = call.details?.handle?.schemeSpecificPart
        val name = call.details?.callerDisplayName
        val mappedState = when (state) {
            Call.STATE_RINGING -> "ringing"
            Call.STATE_ACTIVE -> "active"
            Call.STATE_CONNECTING, Call.STATE_DIALING -> "connecting"
            Call.STATE_DISCONNECTED, Call.STATE_DISCONNECTING -> "ended"
            else -> return
        }
        CallEventEmitter.emit(
            "callStateChanged",
            mapOf(
                "state" to mappedState,
                "phoneNumber" to number,
                "callerName" to name,
                "source" to "inCallService",
            ),
        )
    }

    companion object {
        @Volatile
        var activeCall: Call? = null
            private set

        fun isBound(): Boolean = activeCall != null

        fun answerActiveCall(): Boolean {
            val call = activeCall ?: return false
            return runCatching {
                call.answer(VideoProfile.STATE_AUDIO_ONLY)
                true
            }.getOrDefault(false)
        }

        fun disconnectActiveCall(): Boolean {
            val call = activeCall ?: return false
            return runCatching {
                call.disconnect()
                true
            }.getOrDefault(false)
        }
    }
}

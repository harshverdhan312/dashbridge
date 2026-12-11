package com.smartconnect.smart_connect.calls

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.telephony.TelephonyManager

class CallPhoneStateReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != TelephonyManager.ACTION_PHONE_STATE_CHANGED) return

        val stateStr = intent.getStringExtra(TelephonyManager.EXTRA_STATE) ?: return
        @Suppress("DEPRECATION")
        val incomingNumber = intent.getStringExtra(TelephonyManager.EXTRA_INCOMING_NUMBER)

        val mappedState = when (stateStr) {
            TelephonyManager.EXTRA_STATE_RINGING -> "ringing"
            TelephonyManager.EXTRA_STATE_OFFHOOK -> "active"
            TelephonyManager.EXTRA_STATE_IDLE -> "ended"
            else -> return
        }

        val controller = TelecomCallController(context)
        val callerName = if (!incomingNumber.isNullOrBlank()) {
            controller.resolveCallerName(incomingNumber)
        } else {
            null
        }

        CallEventEmitter.emit(
            "callStateChanged",
            mapOf(
                "state" to mappedState,
                "phoneNumber" to incomingNumber,
                "callerName" to callerName,
                "source" to "broadcastReceiver",
            ),
        )
    }
}

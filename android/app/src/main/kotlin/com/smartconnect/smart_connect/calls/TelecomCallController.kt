package com.smartconnect.smart_connect.calls

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.app.role.RoleManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.ContactsContract
import android.telecom.TelecomManager
import android.telephony.PhoneStateListener
import android.telephony.TelephonyCallback
import android.telephony.TelephonyManager
import androidx.annotation.RequiresApi
import java.util.concurrent.Executors

class TelecomCallController(private val context: Context) {
    private val telecomManager =
        context.getSystemService(Context.TELECOM_SERVICE) as? TelecomManager
    private val telephonyManager =
        context.getSystemService(Context.TELEPHONY_SERVICE) as? TelephonyManager
    private val callbackExecutor = Executors.newSingleThreadExecutor()

    private var telephonyCallbackApi31: Any? = null
    @Suppress("DEPRECATION")
    private var legacyListener: PhoneStateListener? = null
    private var isObserving = false

    @Volatile
    var lastObservedNumber: String? = null

    fun startObserving() {
        if (isObserving) return
        if (context.checkSelfPermission(Manifest.permission.READ_PHONE_STATE) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            registerTelephonyCallbackApi31()
        } else {
            registerLegacyPhoneStateListener()
        }
        isObserving = true
    }

    fun stopObserving() {
        if (!isObserving) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (telephonyCallbackApi31 as? TelephonyCallback)?.let { cb ->
                runCatching { telephonyManager?.unregisterTelephonyCallback(cb) }
            }
            telephonyCallbackApi31 = null
        } else {
            @Suppress("DEPRECATION")
            legacyListener?.let { listener ->
                runCatching { telephonyManager?.listen(listener, PhoneStateListener.LISTEN_NONE) }
            }
            legacyListener = null
        }
        isObserving = false
    }

    @RequiresApi(Build.VERSION_CODES.S)
    @SuppressLint("MissingPermission")
    private fun registerTelephonyCallbackApi31() {
        val cb = object : TelephonyCallback(), TelephonyCallback.CallStateListener {
            override fun onCallStateChanged(state: Int) {
                emitStateFromTelephony(state, lastObservedNumber)
            }
        }
        telephonyCallbackApi31 = cb
        runCatching { telephonyManager?.registerTelephonyCallback(callbackExecutor, cb) }
    }

    @Suppress("DEPRECATION")
    @SuppressLint("MissingPermission")
    private fun registerLegacyPhoneStateListener() {
        val listener = object : PhoneStateListener() {
            override fun onCallStateChanged(state: Int, phoneNumber: String?) {
                if (!phoneNumber.isNullOrBlank()) {
                    lastObservedNumber = phoneNumber
                }
                emitStateFromTelephony(state, lastObservedNumber)
            }
        }
        legacyListener = listener
        runCatching { telephonyManager?.listen(listener, PhoneStateListener.LISTEN_CALL_STATE) }
    }

    private fun emitStateFromTelephony(state: Int, number: String?) {
        val stateName = when (state) {
            TelephonyManager.CALL_STATE_RINGING -> "ringing"
            TelephonyManager.CALL_STATE_OFFHOOK -> "active"
            TelephonyManager.CALL_STATE_IDLE -> {
                lastObservedNumber = null
                "ended"
            }
            else -> return
        }
        val contactName = if (!number.isNullOrBlank()) resolveCallerName(number) else null
        CallEventEmitter.emit(
            "callStateChanged",
            mapOf(
                "state" to stateName,
                "phoneNumber" to number,
                "callerName" to contactName,
                "source" to "telephonyCallback",
            ),
        )
    }

    fun resolveCallerName(phoneNumber: String): String? {
        if (context.checkSelfPermission(Manifest.permission.READ_CONTACTS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return null
        }
        val uri = Uri.withAppendedPath(
            ContactsContract.PhoneLookup.CONTENT_FILTER_URI,
            Uri.encode(phoneNumber),
        )
        return runCatching {
            context.contentResolver.query(
                uri,
                arrayOf(ContactsContract.PhoneLookup.DISPLAY_NAME),
                null,
                null,
                null,
            )?.use { cursor ->
                if (cursor.moveToFirst()) cursor.getString(0) else null
            }
        }.getOrNull()
    }

    @SuppressLint("MissingPermission")
    @Suppress("DEPRECATION")
    fun acceptCall(): Map<String, Any?> {
        if (SmartInCallService.isBound() && SmartInCallService.answerActiveCall()) {
            return mapOf(
                "success" to true,
                "tier" to "tier2_inCallService",
                "message" to "Call accepted via InCallService.",
            )
        }

        if (context.checkSelfPermission(Manifest.permission.ANSWER_PHONE_CALLS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return mapOf(
                "success" to false,
                "tier" to "tier1_telecomManager",
                "errorCode" to "PERMISSION_DENIED",
                "message" to "ANSWER_PHONE_CALLS permission not granted.",
            )
        }

        return try {
            telecomManager?.acceptRingingCall()
            mapOf(
                "success" to true,
                "tier" to "tier1_telecomManager",
                "message" to "Invoked TelecomManager.acceptRingingCall().",
            )
        } catch (se: SecurityException) {
            mapOf(
                "success" to false,
                "tier" to "tier1_telecomManager",
                "errorCode" to "CALL_CONTROL_RESTRICTED",
                "message" to "OEM blocked acceptRingingCall(): ${se.message}",
            )
        } catch (t: Throwable) {
            mapOf(
                "success" to false,
                "tier" to "tier1_telecomManager",
                "errorCode" to "ACCEPT_FAILED",
                "message" to (t.message ?: "Unknown accept error"),
            )
        }
    }

    @SuppressLint("MissingPermission")
    @Suppress("DEPRECATION")
    fun declineOrEndCall(): Map<String, Any?> {
        if (SmartInCallService.isBound() && SmartInCallService.disconnectActiveCall()) {
            return mapOf(
                "success" to true,
                "tier" to "tier2_inCallService",
                "message" to "Call disconnected via InCallService.",
            )
        }

        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
            return mapOf(
                "success" to false,
                "tier" to "tier1_telecomManager",
                "errorCode" to "UNSUPPORTED_API",
                "message" to "TelecomManager.endCall() requires Android 9 (API 28+).",
            )
        }

        if (context.checkSelfPermission(Manifest.permission.ANSWER_PHONE_CALLS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return mapOf(
                "success" to false,
                "tier" to "tier1_telecomManager",
                "errorCode" to "PERMISSION_DENIED",
                "message" to "ANSWER_PHONE_CALLS permission not granted.",
            )
        }

        return try {
            val ended = telecomManager?.endCall() == true
            mapOf(
                "success" to ended,
                "tier" to "tier1_telecomManager",
                "errorCode" to if (ended) null else "END_CALL_IGNORED",
                "message" to if (ended) {
                    "Invoked TelecomManager.endCall()."
                } else {
                    "TelecomManager.endCall() returned false (OEM restriction or no active call)."
                },
            )
        } catch (se: SecurityException) {
            mapOf(
                "success" to false,
                "tier" to "tier1_telecomManager",
                "errorCode" to "CALL_CONTROL_RESTRICTED",
                "message" to "OEM blocked endCall(): ${se.message}",
            )
        }
    }

    fun isDefaultDialer(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val roleManager = context.getSystemService(Context.ROLE_SERVICE) as? RoleManager
            return roleManager?.isRoleHeld(RoleManager.ROLE_DIALER) == true
        }
        return telecomManager?.defaultDialerPackage == context.packageName
    }

    fun buildDefaultDialerIntent(): Intent? {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val roleManager = context.getSystemService(Context.ROLE_SERVICE) as? RoleManager
            if (roleManager != null && roleManager.isRoleAvailable(RoleManager.ROLE_DIALER)) {
                return roleManager.createRequestRoleIntent(RoleManager.ROLE_DIALER)
            }
            return null
        }
        @Suppress("DEPRECATION")
        return Intent(TelecomManager.ACTION_CHANGE_DEFAULT_DIALER).apply {
            putExtra(TelecomManager.EXTRA_CHANGE_DEFAULT_DIALER_PACKAGE_NAME, context.packageName)
        }
    }
}

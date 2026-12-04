package plus.svc.xconnect

import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.VpnService
import android.os.Build
import android.os.Process
import android.provider.Settings
import androidx.core.content.ContextCompat
import org.json.JSONObject

internal object PacketTunnelController {
    private const val LOG_TAG = "XConnectPacketTunnel"
    private const val PREFS = "xconnect_packet_tunnel"
    private const val KEY_PROFILE = "profile_json"
    private const val KEY_STATE = "state"
    private const val KEY_ERROR = "last_error"
    private const val KEY_STARTED_AT = "started_at"
    private const val KEY_PERMISSION_PENDING = "permission_pending"
    private const val KEY_PENDING_PROFILE = "pending_profile_json"

    private const val STATE_NOT_CONFIGURED = "not_configured"
    private const val STATE_DISCONNECTED = "disconnected"
    private const val STATE_CONNECTING = "connecting"
    private const val STATE_CONNECTED = "connected"
    private const val STATE_DISCONNECTING = "disconnecting"
    private const val STATE_INVALID = "invalid"

    private fun encodeProfile(profileMap: Map<*, *>): String {
        val json = JSONObject()
        profileMap.forEach { (key, value) ->
            if (key is String && key != "saveAfterStart") {
                json.put(key, value)
            }
        }
        return json.toString()
    }

    fun saveProfile(context: Context, profileMap: Map<*, *>): String {
        prefs(context).edit().putString(KEY_PROFILE, encodeProfile(profileMap)).apply()
        clearError(context)
        clearPendingPermission(context)
        if (readState(context) == STATE_NOT_CONFIGURED) {
            writeState(context, STATE_DISCONNECTED)
        }
        return "profile_saved"
    }

    fun start(
        context: Context,
        profileMap: Map<*, *>?,
        requestPermission: ((Intent) -> Unit)? = null,
    ): String {
        val candidate = profileMap?.takeIf { it["saveAfterStart"] == true }?.let(::encodeProfile)
        if (profileMap != null && candidate == null) {
            saveProfile(context, profileMap)
        }
        val stored = candidate ?: prefs(context).getString(KEY_PROFILE, null)
            ?: return "profile_missing"

        val prepareIntent = VpnService.prepare(context)
        android.util.Log.i(
            LOG_TAG,
            "start: prepare=${if (prepareIntent == null) "granted" else "needs-consent"}"
        )
        if (prepareIntent != null) {
            // Consent is not granted, so nothing is running. Writing
            // CONNECTING here strands the state whenever the system consent
            // dialog never delivers a result — which also made proxy mode
            // refuse to start with "Packet Tunnel 已在运行，请先停止", because
            // that guard treats CONNECTING as a live tunnel. `permissionPending`
            // carries the real story for the UI.
            writeState(context, STATE_DISCONNECTED)
            writeError(context, "vpn_permission_required")
            clearStartedAt(context)
            markPendingPermission(context, candidate)
            if (requestPermission != null) {
                requestPermission(prepareIntent)
                return "vpn_permission_requested"
            }
            writeState(context, STATE_INVALID)
            return "vpn_permission_required"
        }

        writeState(context, STATE_CONNECTING)
        clearError(context)
        clearPendingPermission(context)
        return startService(context, stored)
    }

    fun onVpnPermissionResult(context: Context, granted: Boolean): String {
        android.util.Log.i(LOG_TAG, "onVpnPermissionResult: granted=$granted")
        if (!prefs(context).getBoolean(KEY_PERMISSION_PENDING, false)) {
            return "vpn_permission_request_expired"
        }
        if (!granted) {
            writeState(context, STATE_INVALID)
            writeError(context, "vpn_permission_denied")
            clearStartedAt(context)
            clearPendingPermission(context)
            return "vpn_permission_denied"
        }

        val stored = prefs(context).getString(KEY_PENDING_PROFILE, null)
            ?: prefs(context).getString(KEY_PROFILE, null)
            ?: return "profile_missing"
        writeState(context, STATE_CONNECTING)
        clearError(context)
        clearPendingPermission(context)
        return startService(context, stored)
    }

    private fun startService(context: Context, stored: String): String {
        val intent = Intent(context, XConnectPacketTunnelService::class.java).apply {
            action = XConnectPacketTunnelService.ACTION_START
            putExtra(XConnectPacketTunnelService.EXTRA_PROFILE_JSON, stored)
        }
        return try {
            ContextCompat.startForegroundService(context, intent)
            android.util.Log.i(LOG_TAG, "startService: submitted")
            "start_submitted"
        } catch (t: Throwable) {
            // A background start throws on API 26+; swallowing it left the UI
            // waiting on a service that was never going to run.
            android.util.Log.e(LOG_TAG, "startService failed: ${t.javaClass.simpleName}")
            markFailed(context, "service_start_failed:${t.javaClass.simpleName}")
            "启动失败: ${t.javaClass.simpleName}"
        }
    }

    fun stop(context: Context): String {
        writeState(context, STATE_DISCONNECTING)
        clearPendingPermission(context)
        val failure = XConnectPacketTunnelService.disconnectActiveTunnel()
        if (failure != null) {
            writeError(context, failure)
            return "stop_failed:$failure"
        }
        context.stopService(Intent(context, XConnectPacketTunnelService::class.java))
        confirmDisconnected(context)
        return "stop_submitted"
    }

    fun canStartTunnel(context: Context): Boolean = readState(context) == STATE_CONNECTING

    @Suppress("DEPRECATION") // Read all visible networks, including non-default VPNs.
    private fun hasOwnedVpnNetwork(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return false
        val connectivity = context.getSystemService(ConnectivityManager::class.java)
        return connectivity.allNetworks.any { network ->
            val capabilities = connectivity.getNetworkCapabilities(network)
            capabilities != null && capabilities.hasTransport(NetworkCapabilities.TRANSPORT_VPN) &&
                capabilities.ownerUid == Process.myUid()
        }
    }

    private fun confirmDisconnected(context: Context): Boolean {
        if (XConnectPacketTunnelService.hasTunnelResources() || hasOwnedVpnNetwork(context)) {
            return false
        }
        markDisconnected(context)
        return true
    }

    fun refreshVpnNotification(context: Context) {
        val state = readState(context)
        if (state == STATE_CONNECTING || state == STATE_CONNECTED) {
            context.startService(Intent(context, XConnectPacketTunnelService::class.java).apply {
                action = XConnectPacketTunnelService.ACTION_REFRESH_NOTIFICATION
            })
        }
    }

    fun status(context: Context): Map<String, Any?> {
        val savedPath = prefs(context).getString(KEY_PROFILE, null)?.let { raw ->
            runCatching { JSONObject(raw).optString("configPath") }.getOrNull()
        }
        val state = readState(context)
        val status = when {
            state == STATE_CONNECTING -> state
            state == STATE_CONNECTED && XConnectPacketTunnelService.hasTunnelResources() -> state
            state == STATE_CONNECTED || state == STATE_DISCONNECTING ->
                if (confirmDisconnected(context)) STATE_DISCONNECTED else STATE_DISCONNECTING
            XConnectPacketTunnelService.hasTunnelResources() || hasOwnedVpnNetwork(context) ->
                STATE_DISCONNECTING
            else -> state
        }
        return mapOf(
            "savedConfigPath" to savedPath,
            "status" to status,
            "utun" to emptyList<String>(),
            "lastError" to prefs(context).getString(KEY_ERROR, null),
            "startedAt" to prefs(context).getLong(KEY_STARTED_AT, 0L).takeIf { it > 0L },
            "permissionPending" to prefs(context).getBoolean(KEY_PERMISSION_PENDING, false),
        )
    }

    // Read-only VPN authorisation state, for Settings → 诊断/修复.
    //
    // `VpnService.prepare` returning null is the only reliable statement that
    // the OS has granted consent; the app cannot read the ACTIVATE_VPN appop.
    // `always_on_vpn_app` lives in Settings.Secure, is @hide and system-write
    // only, so an uninstall leaves it behind and a read may be refused — a
    // null therefore means "unknown", never "nothing is set".
    fun vpnConsentState(context: Context): Map<String, Any?> {
        val granted = try {
            VpnService.prepare(context) == null
        } catch (_: Throwable) {
            false
        }
        val alwaysOn = try {
            Settings.Secure.getString(context.contentResolver, "always_on_vpn_app")
        } catch (_: Throwable) {
            null
        }
        return mapOf(
            "granted" to granted,
            "alwaysOnVpnPackage" to alwaysOn?.takeIf { it.isNotBlank() },
            "ownPackage" to context.packageName,
        )
    }

    fun markConnected(context: Context, profileJson: String) {
        AndroidPacketTunnelMetrics.reset(context)
        prefs(context).edit()
            .putString(KEY_PROFILE, profileJson)
            .putString(KEY_STATE, STATE_CONNECTED)
            .remove(KEY_ERROR)
            .putLong(KEY_STARTED_AT, System.currentTimeMillis() / 1000L)
            .apply()
    }

    fun markDisconnected(context: Context) {
        AndroidPacketTunnelMetrics.reset(context)
        writeState(context, STATE_DISCONNECTED)
        clearError(context)
        clearStartedAt(context)
        clearPendingPermission(context)
    }

    fun onServiceDestroyed(context: Context, failure: String?) {
        val state = readState(context)
        if (failure != null) {
            writeState(context, STATE_DISCONNECTING)
            writeError(context, failure)
        } else if (state == STATE_CONNECTING || state == STATE_CONNECTED ||
            state == STATE_DISCONNECTING) {
            writeState(context, STATE_DISCONNECTING)
            confirmDisconnected(context)
        }
    }

    fun markFailed(context: Context, message: String) {
        AndroidPacketTunnelMetrics.reset(context)
        writeState(context, STATE_INVALID)
        writeError(context, message)
        clearStartedAt(context)
        clearPendingPermission(context)
    }

    fun metrics(context: Context): Map<String, Any?> {
        if (readState(context) != STATE_CONNECTED) {
            return AndroidPacketTunnelMetrics.emptySnapshot()
        }
        return AndroidPacketTunnelMetrics.snapshot(context)
    }

    private fun prefs(context: Context) =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    private fun writeState(context: Context, state: String) {
        prefs(context).edit().putString(KEY_STATE, state).apply()
    }

    private fun readState(context: Context): String {
        return prefs(context).getString(KEY_STATE, STATE_NOT_CONFIGURED) ?: STATE_NOT_CONFIGURED
    }

    private fun writeError(context: Context, message: String) {
        prefs(context).edit().putString(KEY_ERROR, message).apply()
    }

    private fun clearError(context: Context) {
        prefs(context).edit().remove(KEY_ERROR).apply()
    }

    private fun clearStartedAt(context: Context) {
        prefs(context).edit().remove(KEY_STARTED_AT).apply()
    }

    private fun markPendingPermission(context: Context, profile: String?) {
        prefs(context).edit()
            .putBoolean(KEY_PERMISSION_PENDING, true)
            .putString(KEY_PENDING_PROFILE, profile)
            .apply()
    }

    private fun clearPendingPermission(context: Context) {
        prefs(context).edit().remove(KEY_PERMISSION_PENDING).remove(KEY_PENDING_PROFILE).apply()
    }
}

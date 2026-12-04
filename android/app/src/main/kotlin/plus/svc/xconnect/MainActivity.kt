package plus.svc.xconnect

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings
import androidx.activity.result.contract.ActivityResultContracts
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private val notificationPermissionLauncher =
        registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
            if (granted) PacketTunnelController.refreshVpnNotification(this)
        }

    private val vpnPermissionLauncher =
        registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
            val granted = result.resultCode == Activity.RESULT_OK
            android.util.Log.i(
                "XConnectPacketTunnel",
                "vpn consent result: code=${result.resultCode} granted=$granted"
            )
            if (PacketTunnelController.onVpnPermissionResult(this, granted) == "start_submitted") {
                offerVpnNotifications()
            }
        }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "plus.svc.xconnect/native"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "savePacketTunnelProfile" -> {
                    val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any?>()
                    result.success(PacketTunnelController.saveProfile(this, args))
                }
                "startPacketTunnel" -> {
                    val args = call.arguments as? Map<*, *>
                    val status = PacketTunnelController.start(this, args) { intent ->
                        vpnPermissionLauncher.launch(intent)
                    }
                    result.success(status)
                    if (status == "start_submitted") {
                        offerVpnNotifications()
                    }
                }
                "stopPacketTunnel" -> result.success(PacketTunnelController.stop(this))
                "getPacketTunnelStatus" -> result.success(PacketTunnelController.status(this))
                "getPacketTunnelMetrics" ->
                    result.success(PacketTunnelController.metrics(this))
                "getVpnConsentState" ->
                    result.success(PacketTunnelController.vpnConsentState(this))
                "openVpnSettings" -> result.success(openVpnSettings())
                "startNodeService", "stopNodeService", "performAction" -> result.success("Android not supported")
                "checkNodeStatus" -> result.success(false)
                else -> result.notImplemented()
            }
        }
    }

    private fun offerVpnNotifications() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        ) return

        val preferences = getPreferences(MODE_PRIVATE)
        if (preferences.getBoolean("vpn_notification_permission_requested", false)) return
        preferences.edit().putBoolean("vpn_notification_permission_requested", true).apply()
        notificationPermissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
    }

    private fun openVpnSettings(): String {
        return try {
            startActivity(
                Intent(Settings.ACTION_VPN_SETTINGS).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
            )
            "opened"
        } catch (t: Throwable) {
            "failed: ${t.message ?: "unknown_error"}"
        }
    }
}

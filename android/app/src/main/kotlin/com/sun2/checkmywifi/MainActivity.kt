package com.sun2.checkmywifi

import android.content.ActivityNotFoundException
import android.content.Intent
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Hosts the one platform call SpotSafe cannot make from Dart.
 *
 * No dependency in pubspec.yaml can open the device's VPN screen:
 * permission_handler exposes only openAppSettings(), which opens SpotSafe's own
 * page and contains no VPN control at all. Settings actions are exempt from
 * Android 11 package visibility, so no <queries> entry is needed for this.
 */
class MainActivity : FlutterActivity() {

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openVpnSettings" -> result.success(openVpnSettings())
                    else -> result.notImplemented()
                }
            }
    }

    /** Returns false rather than throwing, so Dart can say so instead of guessing. */
    private fun openVpnSettings(): Boolean = try {
        startActivity(
            Intent(Settings.ACTION_VPN_SETTINGS)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        )
        true
    } catch (e: ActivityNotFoundException) {
        false
    } catch (e: SecurityException) {
        false
    }

    private companion object {
        const val CHANNEL = "com.sun2.checkmywifi/system_settings"
    }
}

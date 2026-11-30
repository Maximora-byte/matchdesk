package com.carriez.flutter_hbb

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

private val moonlightPackages = listOf("com.limelight", "com.limelight.unofficial")

internal fun registerMoonlightLauncher(activity: Activity, messenger: BinaryMessenger) {
    MethodChannel(messenger, "matchdesk/moonlight-launcher").setMethodCallHandler { call, result ->
        if (call.method != "open") {
            result.notImplemented()
            return@setMethodCallHandler
        }

        val host = call.argument<String>("host")
        if (host.isNullOrBlank()) {
            result.error("invalid_host", null, null)
            return@setMethodCallHandler
        }

        val packages = activity.packageManager
        val intent = moonlightPackages.firstNotNullOfOrNull { packageName ->
            packages.getLaunchIntentForPackage(packageName)
                ?: packages.getLeanbackLaunchIntentForPackage(packageName)
        }
        if (intent == null) {
            result.error("moonlight_not_installed", null, null)
            return@setMethodCallHandler
        }

        try {
            activity.startActivity(intent)
            val clipboard = activity.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
            clipboard.setPrimaryClip(ClipData.newPlainText("Sunshine address", host))
            result.success(null)
        } catch (error: ActivityNotFoundException) {
            result.error("moonlight_not_installed", null, null)
        } catch (error: SecurityException) {
            result.error("moonlight_launch_failed", null, null)
        }
    }
}

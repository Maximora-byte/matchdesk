package com.carriez.flutter_hbb

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ClipboardManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

private val moonlightPackages = listOf("com.limelight", "com.limelight.unofficial")
private const val embeddedPlayer = "com.limelight.matchdesk.MatchDeskStreamActivity"

internal fun registerMoonlightLauncher(activity: Activity, messenger: BinaryMessenger) {
    val embeddedComponent = ComponentName(activity.packageName, embeddedPlayer)
    val embedded = try {
        activity.packageManager.getActivityInfo(embeddedComponent, 0).enabled
    } catch (_: PackageManager.NameNotFoundException) {
        false
    }
    MethodChannel(messenger, "com.maximora.matchdesk/moonlight").setMethodCallHandler { call, result ->
        when (call.method) {
            "available" -> result.success(embedded)
            "openStream" -> {
                if (!embedded) {
                    result.success(false)
                    return@setMethodCallHandler
                }
                val address = call.argument<String>("address")
                if (address.isNullOrBlank()) {
                    result.error("invalid_host", null, null)
                    return@setMethodCallHandler
                }
                val intent = Intent().setComponent(embeddedComponent).putExtra("address", address)
                for (key in listOf("width", "height", "fps", "bitrateMbps")) {
                    call.argument<Int>(key)?.let { intent.putExtra(key, it) }
                }
                for (key in listOf("trackpad", "swapButtons")) {
                    call.argument<Boolean>(key)?.let { intent.putExtra(key, it) }
                }
                call.argument<String>("codec")?.let { intent.putExtra("codec", it) }
                try {
                    activity.startActivity(intent)
                    result.success(true)
                } catch (_: ActivityNotFoundException) {
                    result.error("moonlight_launch_failed", null, null)
                } catch (_: SecurityException) {
                    result.error("moonlight_launch_failed", null, null)
                }
            }
            else -> result.notImplemented()
        }
    }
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

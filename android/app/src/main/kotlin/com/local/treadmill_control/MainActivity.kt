package com.local.treadmill_control

import android.content.ComponentName
import android.content.pm.PackageManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val iconChannelName = "treadmill_control/app_icon"

    private val aliasMap = mapOf(
        "emerald" to "com.local.treadmill_control.LauncherEmerald",
        "ocean" to "com.local.treadmill_control.LauncherOcean",
        "amber" to "com.local.treadmill_control.LauncherAmber",
        "violet" to "com.local.treadmill_control.LauncherViolet",
        "volt" to "com.local.treadmill_control.LauncherVolt",
        "oled" to "com.local.treadmill_control.LauncherOled",
    )

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, iconChannelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "setIcon") {
                    val theme = call.argument<String>("theme") ?: "emerald"
                    applyLauncherIcon(theme)
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
    }

    private fun applyLauncherIcon(theme: String) {
        val targetClass = aliasMap[theme] ?: aliasMap["emerald"]!!
        val pm = packageManager
        val targetComponent = ComponentName(this, targetClass)

        val currentState = pm.getComponentEnabledSetting(targetComponent)
        val alreadyActive = currentState == PackageManager.COMPONENT_ENABLED_STATE_ENABLED ||
            (theme == "emerald" && currentState == PackageManager.COMPONENT_ENABLED_STATE_DEFAULT &&
                aliasMap.entries.all { (key, cls) ->
                    key == "emerald" ||
                        pm.getComponentEnabledSetting(ComponentName(this, cls)) !=
                        PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                })
        if (alreadyActive) return

        // Enable target first so the launcher never sees zero active aliases
        pm.setComponentEnabledSetting(
            targetComponent,
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
            PackageManager.DONT_KILL_APP,
        )
        for ((_, cls) in aliasMap) {
            if (cls != targetClass) {
                pm.setComponentEnabledSetting(
                    ComponentName(this, cls),
                    PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                    PackageManager.DONT_KILL_APP,
                )
            }
        }
    }
}

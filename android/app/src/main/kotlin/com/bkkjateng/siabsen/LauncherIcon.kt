package com.bkkjateng.siabsen

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build

internal object LauncherIcon {
    private val variants = listOf(
        "cobalt", "red", "raspberry", "wine", "sunset", "ochre",
        "green", "teal", "navy", "violet", "graphite",
    )

    fun apply(context: Context, selected: String) {
        require(selected in variants)
        val packages = context.packageManager
        val changes = variants.mapNotNull { variant ->
            val alias = ComponentName(
                context.packageName,
                LauncherIcon::class.java.name.substringBeforeLast('.') + ".Launcher" + variant.replaceFirstChar { it.uppercaseChar() },
            )
            val enabled = when (packages.getComponentEnabledSetting(alias)) {
                PackageManager.COMPONENT_ENABLED_STATE_DEFAULT -> variant == "cobalt"
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED -> true
                else -> false
            }
            val shouldEnable = variant == selected
            if (enabled == shouldEnable) null else alias to shouldEnable
        }
        val flags = PackageManager.DONT_KILL_APP
        fun state(enabled: Boolean) = if (enabled) {
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED
        } else {
            PackageManager.COMPONENT_ENABLED_STATE_DISABLED
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            if (changes.isNotEmpty()) {
                packages.setComponentEnabledSettings(changes.map { (alias, enabled) ->
                    PackageManager.ComponentEnabledSetting(alias, state(enabled), flags)
                })
            }
        } else {
            // Enable the replacement before retiring the current launcher entry.
            changes.sortedByDescending { it.second }.forEach { (alias, enabled) ->
                packages.setComponentEnabledSetting(alias, state(enabled), flags)
            }
        }
    }
}

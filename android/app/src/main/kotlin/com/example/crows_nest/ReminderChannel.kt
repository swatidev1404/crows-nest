package com.example.crows_nest

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.plugin.common.MethodChannel
import java.time.LocalDate

internal class ReminderChannel(private val activity: Activity) {
    private val context = activity.applicationContext
    private val main = Handler(Looper.getMainLooper())
    private val reminders = Reminders(context)
    private val request = 4831
    private var waiting: MethodChannel.Result? = null

    fun attach(channel: MethodChannel) {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "refresh", "configure" -> {
                    val enabled = call.argument<Boolean>("enabled")
                    val speak = call.argument<Boolean>("speak")
                    val ask = call.argument<Boolean>("ask") == true
                    if (enabled != null) reminders.prefs.edit().putBoolean("enabled", enabled).apply()
                    if (speak != null) reminders.prefs.edit().putBoolean("speak", speak).apply()
                    if (ask && reminders.prefs.getBoolean("enabled", true) &&
                        Build.VERSION.SDK_INT >= 33 &&
                        activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
                            PackageManager.PERMISSION_GRANTED &&
                        !reminders.prefs.getBoolean("asked", false) && waiting == null) {
                        reminders.prefs.edit().putBoolean("asked", true).apply()
                        waiting = result
                        activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), request)
                    } else update(result)
                }
                "dismiss" -> {
                    reminders.prefs.edit().putString("dismissed", LocalDate.now().toString()).apply()
                    update(result)
                }
                "exact", "notifications" -> {
                    val pkg = Uri.parse("package:${context.packageName}")
                    val details = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, pkg)
                    val intent = when {
                        call.method == "exact" && Build.VERSION.SDK_INT >= 31 ->
                            Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, pkg)
                        Build.VERSION.SDK_INT >= 26 ->
                            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                                .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
                        else -> details
                    }
                    try {
                        activity.startActivity(intent)
                        result.success(null)
                    } catch (_: RuntimeException) {
                        try {
                            activity.startActivity(details)
                            result.success(null)
                        } catch (_: RuntimeException) {
                            result.error("settings", "Open Android settings manually", null)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    fun permissionResult(code: Int) {
        if (code != request) return
        val result = waiting
        waiting = null
        update(result)
    }

    fun detach() {
        waiting?.success(null)
        waiting = null
    }

    private fun update(result: MethodChannel.Result?) {
        Reminders.worker.execute {
            try {
                val status = reminders.refresh()
                main.post {
                    status.speech?.let { line ->
                        var voice: ReminderVoice? = null
                        fun stop() { voice?.close() }
                        voice = ReminderVoice(context, line, ::stop)
                        main.postDelayed({ stop() }, 8_500L)
                    }
                    result?.success(status.data)
                }
            } catch (_: Exception) {
                main.post { result?.error("alarms", "Could not refresh reminders", null) }
            }
        }
    }
}

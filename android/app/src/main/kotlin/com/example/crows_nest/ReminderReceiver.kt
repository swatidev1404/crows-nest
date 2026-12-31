package com.example.crows_nest

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.media.AudioManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.util.Log
import java.time.LocalDate
import java.util.concurrent.Executors

class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val pending = goAsync()
        val power = context.getSystemService(PowerManager::class.java)
        val lock = power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "CrowsNest:reminder")
        lock.acquire(10_000L)
        val main = Handler(Looper.getMainLooper())
        var finished = false
        var voice: ReminderVoice? = null
        fun finish() {
            if (finished) return
            finished = true
            voice?.close()
            if (lock.isHeld) lock.release()
            pending.finish()
        }
        // Keep the broadcast bounded even if the device's TTS engine hangs.
        main.postDelayed({ finish() }, 8_500L)
        Reminders.worker.execute {
            val line = try {
                Reminders(context.applicationContext).refresh(
                    resetClock = intent.action == Intent.ACTION_TIMEZONE_CHANGED ||
                        intent.action == Intent.ACTION_TIME_CHANGED
                ).speech
            } catch (e: Exception) {
                Log.w("Reminders", "Could not restore alarms", e)
                null
            }
            main.post {
                if (!finished) {
                    if (line == null) finish()
                    else voice = ReminderVoice(context.applicationContext, line, ::finish)
                }
            }
        }
    }
}

internal data class ReminderStatus(val data: Map<String, Any>, val speech: String? = null)

internal class Reminders(private val context: Context) {
    companion object {
        // Serialize alarm delivery with edits, permission changes and app launches.
        val worker = Executors.newSingleThreadExecutor()
        const val CHANNEL = "routine_reminders"
    }

    private val alarms = context.getSystemService(AlarmManager::class.java)
    private val notices = context.getSystemService(NotificationManager::class.java)
    val prefs = context.getSharedPreferences("reminders", Context.MODE_PRIVATE)
    private fun alarm(code: Int) = PendingIntent.getBroadcast(
        context, code, Intent(context, ReminderReceiver::class.java), PendingIntent.FLAG_IMMUTABLE
    )

    private fun schedule(at: Long): Boolean {
        val exact = Build.VERSION.SDK_INT < 31 || alarms.canScheduleExactAlarms()
        if (at == 0L) {
            alarms.cancel(alarm(0))
            alarms.cancel(alarm(1))
            return exact
        }
        // Keep an inexact safety alarm if Android later revokes exact access.
        // A successful wake replaces both PendingIntents with the next pair.
        if (exact) {
            try {
                alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, alarm(0))
                alarms.set(AlarmManager.RTC_WAKEUP, at + 60_000L, alarm(1))
                return true
            } catch (_: SecurityException) { /* access changed while scheduling */ }
        }
        alarms.cancel(alarm(0))
        alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, alarm(1))
        return false
    }

    fun refresh(resetClock: Boolean = false): ReminderStatus {
        if (Build.VERSION.SDK_INT >= 26) {
            notices.createNotificationChannel(NotificationChannel(
                CHANNEL, "Scheduled reminders", NotificationManager.IMPORTANCE_HIGH
            ))
        }
        val allowed = notices.areNotificationsEnabled() && (Build.VERSION.SDK_INT < 26 ||
            notices.getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE)
        val enabled = prefs.getBoolean("enabled", true)
        val speak = prefs.getBoolean("speak", false)
        val pending = if (resetClock) 0L else prefs.getLong("next", 0)
        val plan = ReminderPlan(System.currentTimeMillis(), pending)
        if (enabled) {
            try {
                readCalendar(context, plan)
            } catch (error: Exception) {
                // A concurrent migration or restore can temporarily lock the DB.
                schedule(plan.now + 60_000L)
                throw error
            }
        }
        val next = if (allowed) plan.next else 0L
        val exact = schedule(next)
        prefs.edit().putLong("next", next).commit()
        val data = mapOf("enabled" to enabled, "allowed" to allowed, "speak" to speak,
            "exact" to exact, "next" to next, "upcoming" to (plan.next != 0L),
            "dismissed" to (prefs.getString("dismissed", null) == LocalDate.now().toString()))
        if (!allowed || plan.due.isEmpty()) return ReminderStatus(data)
        val summary = plan.due.joinToString(" • ", limit = 12).take(3000)
        post(summary, plan.now)
        val audio = context.getSystemService(AudioManager::class.java)
        val audible = speak && audio.ringerMode == AudioManager.RINGER_MODE_NORMAL &&
            notices.currentInterruptionFilter == NotificationManager.INTERRUPTION_FILTER_ALL &&
            (Build.VERSION.SDK_INT < 26 || notices.getNotificationChannel(CHANNEL).sound != null)
        return ReminderStatus(data, if (audible) "Time for ${summary.take(90)}" else null)
    }

    @Suppress("DEPRECATION")
    private fun post(text: String, now: Long) {
        val open = PendingIntent.getActivity(context, 0,
            Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE)
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, CHANNEL)
            else Notification.Builder(context).setDefaults(Notification.DEFAULT_ALL)
                .setPriority(Notification.PRIORITY_HIGH)
        val notice = builder.setSmallIcon(R.drawable.ic_reminder)
            .setCategory(Notification.CATEGORY_REMINDER)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setContentTitle("Scheduled reminder")
            .setContentText(text)
            .setStyle(Notification.BigTextStyle().bigText(text))
            .setAutoCancel(true).setContentIntent(open).build()
        notices.notify("routine", (now / 1000).toInt(), notice)
    }
}

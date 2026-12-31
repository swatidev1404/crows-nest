package com.example.crows_nest

import android.app.NotificationManager
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import java.util.Locale

/** Use one path for the settings test and real reminders, including when locked. */
internal class ReminderVoice(
    private val context: Context, private val line: String,
    private val test: Boolean = false, private val finish: (String) -> Unit
) {
    companion object {
        fun blocker(context: Context): String {
            val prefs = context.getSharedPreferences("reminders", Context.MODE_PRIVATE)
            if (!prefs.getBoolean("enabled", true) || !prefs.getBoolean("speak", false)) return "off"
            val audio = context.getSystemService(AudioManager::class.java)
            val notices = context.getSystemService(NotificationManager::class.java)
            if (!notices.areNotificationsEnabled()) return "notifications"
            if (notices.currentInterruptionFilter != NotificationManager.INTERRUPTION_FILTER_ALL) return "dnd"
            if (audio.ringerMode != AudioManager.RINGER_MODE_NORMAL) return "ringer"
            if (Build.VERSION.SDK_INT >= 26) {
                val channel = notices.getNotificationChannel(Reminders.CHANNEL)
                if (channel == null || channel.importance < NotificationManager.IMPORTANCE_DEFAULT ||
                    channel.sound == null) return "channel"
            }
            if (audio.getStreamVolume(AudioManager.STREAM_MUSIC) == 0 ||
                audio.isStreamMute(AudioManager.STREAM_MUSIC)) return "volume"
            return ""
        }
    }

    private val main = Handler(Looper.getMainLooper())
    private var engine: TextToSpeech? = null
    private var finished = false
    private val timeout = Runnable { complete("timeout") }

    init {
        main.postDelayed(timeout, 8_000L)
        main.post {
            if (finished) return@post
            try {
                val reason = blocker(context)
                if (reason.isNotEmpty()) complete(reason)
                else engine = TextToSpeech(context) { status ->
                    main.post { ready(status) }
                }
            } catch (_: RuntimeException) { complete("engine") }
        }
    }

    private fun ready(status: Int) {
        val tts = engine ?: return
        if (status != TextToSpeech.SUCCESS) return complete("engine")
        try {
            val preferred = context.getSharedPreferences("redscarf", Context.MODE_PRIVATE)
                .getString("voice", null)
            val voices = tts.voices.orEmpty().filter {
                it.locale.language == "en" && !it.isNetworkConnectionRequired &&
                    TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED !in it.features.orEmpty()
            }.sortedWith(compareBy({ it.name != preferred },
                { it.locale.country != Locale.getDefault().country }, { -it.quality }, { it.name }))
            if (voices.none { tts.setVoice(it) == TextToSpeech.SUCCESS }) return complete("voice")
            // Speech uses the media slider like chat. The alert chime stays on the channel.
            val attributes = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build()
            if (tts.setAudioAttributes(attributes) != TextToSpeech.SUCCESS) return complete("error")
            tts.setPitch(0.82f)
            tts.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                override fun onStart(id: String?) {}
                override fun onDone(id: String?) { main.post { complete("done") } }
                @Deprecated("Required for older engines")
                override fun onError(id: String?) { main.post { complete("error") } }
                override fun onStop(id: String?, interrupted: Boolean) { main.post { complete("stopped") } }
            })
            val reason = blocker(context)
            if (reason.isNotEmpty()) return complete(reason)
            if (tts.speak(line, TextToSpeech.QUEUE_FLUSH, null, "reminder") != TextToSpeech.SUCCESS) {
                complete("error")
            }
        } catch (_: RuntimeException) { complete("error") }
    }

    fun complete(code: String) {
        if (finished) return
        finished = true
        main.removeCallbacks(timeout)
        val tts = engine
        engine = null
        if (code != "done") runCatching { tts?.stop() }
        runCatching { tts?.shutdown() }
        // Keep only a diagnostic code. Never put task text into preferences.
        if (!test) context.getSharedPreferences("reminders", Context.MODE_PRIVATE)
            .edit().putString("lastSpeech", code).apply()
        finish(code)
    }
}

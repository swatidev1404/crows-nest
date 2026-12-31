package com.example.crows_nest

import android.content.Context
import android.media.AudioAttributes
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener

/** Independent of the Activity's chat speaker, which stops on pause. */
internal class ReminderVoice(context: Context, line: String, private val finish: () -> Unit) {
    private val main = Handler(Looper.getMainLooper())
    private var engine: TextToSpeech? = null

    init {
        try {
            engine = TextToSpeech(context) { status ->
                main.post {
                    val tts = engine ?: return@post
                    if (status != TextToSpeech.SUCCESS ||
                        !runCatching { start(context, tts, line) }.getOrDefault(false)) finish()
                }
            }
        } catch (_: RuntimeException) { main.post { finish() } }
    }

    private fun start(context: Context, tts: TextToSpeech, line: String): Boolean {
        val preferred = context.getSharedPreferences("redscarf", Context.MODE_PRIVATE)
            .getString("voice", null)
        val voices = tts.voices.orEmpty().filter {
            it.locale.language == "en" && !it.isNetworkConnectionRequired &&
                TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED !in it.features.orEmpty()
        }.sortedByDescending { it.name == preferred }
        if (voices.none { tts.setVoice(it) == TextToSpeech.SUCCESS }) return false
        tts.setAudioAttributes(AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_NOTIFICATION_EVENT)
            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build())
        tts.setPitch(0.82f)
        tts.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
            override fun onStart(id: String?) {}
            override fun onDone(id: String?) { main.post { finish() } }
            @Deprecated("Required for older engines")
            override fun onError(id: String?) { main.post { finish() } }
        })
        return tts.speak(line, TextToSpeech.QUEUE_FLUSH, null, "reminder") == TextToSpeech.SUCCESS
    }

    fun close() {
        val tts = engine
        engine = null
        runCatching { tts?.stop() }
        runCatching { tts?.shutdown() }
    }
}

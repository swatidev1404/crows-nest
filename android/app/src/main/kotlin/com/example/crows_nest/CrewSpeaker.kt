package com.example.crows_nest

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

/** Read new Crew replies only while the user has enabled playback. */
class CrewSpeaker(private val context: Context) {
    private var engine: TextToSpeech? = null
    private val main = Handler(Looper.getMainLooper())
    private var waiting: MethodChannel.Result? = null
    private var generation = 0

    fun speak(text: String, result: MethodChannel.Result) {
        stop()
        if (text.isBlank()) {
            result.success(null)
            return
        }
        val ready = engine
        if (ready != null) {
            play(ready, text, result)
            return
        }
        val token = generation
        waiting = result
        engine = TextToSpeech(context.applicationContext) { status ->
            main.post {
                if (generation != token) return@post
                waiting = null
                val tts = engine
                if (status != TextToSpeech.SUCCESS || tts == null) {
                    close()
                    result.error("tts", "Speech engine unavailable", null)
                    return@post
                }
                val local = tts.voices.orEmpty().filter {
                    it.locale.language == "en" && !it.isNetworkConnectionRequired &&
                        TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED !in it.features.orEmpty()
                }.sortedBy { if (it.locale.country == Locale.getDefault().country) 0 else 1 }
                if (local.none { tts.setVoice(it) == TextToSpeech.SUCCESS }) {
                    close()
                    result.error("voice", "Install an offline English voice", null)
                    return@post
                }
                play(tts, text, result)
            }
        }
    }

    private fun play(tts: TextToSpeech, text: String, result: MethodChannel.Result) {
        val limit = TextToSpeech.getMaxSpeechInputLength() - 1
        for ((index, part) in text.chunked(limit).withIndex()) {
            val mode = if (index == 0) TextToSpeech.QUEUE_FLUSH else TextToSpeech.QUEUE_ADD
            if (tts.speak(part, mode, null, "crew-$generation-$index") == TextToSpeech.ERROR) {
                stop()
                result.error("tts", "Could not play reply", null)
                return
            }
        }
        result.success(null)
    }

    fun stop() {
        generation++
        if (waiting != null) {
            waiting?.success(null)
            waiting = null
            engine?.shutdown()
            engine = null
        } else {
            engine?.stop()
        }
    }

    fun close() {
        stop()
        engine?.shutdown()
        engine = null
    }
}

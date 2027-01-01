package com.example.crows_nest

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.speech.RecognizerIntent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val gemma by lazy { GemmaChannel(this) }
    private val backups by lazy { BackupFiles(this) }
    private val speaker by lazy { CrewSpeaker(applicationContext) }

    private val reminders by lazy { ReminderChannel(this) }

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<out String>, grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        reminders.permissionResult(requestCode)
    }

    override fun onPause() {
        speaker.stop()
        super.onPause()
    }

    private val voiceRequest = 4812
    private var pending: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        gemma.attach(MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "crows_nest/gemma"))
        backups.attach(MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "crows_nest/backup"))
        reminders.attach(MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "crows_nest/reminders"))
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "crows_nest/voice")
            .setMethodCallHandler { call, result ->
                when {
                    call.method == "stop" -> {
                        speaker.stop()
                        result.success(null)
                    }
                    call.method == "nextVoice" -> speaker.speak("Captain Redscarf here. What are we doing today?", result, true)
                    call.method == "speak" -> speaker.speak(call.arguments as? String ?: "", result)
                    call.method != "dictate" -> result.notImplemented()
                    pending != null -> result.error("busy", "Already listening", null)
                    else -> dictate(result)
                }
            }
    }

    @Suppress("DEPRECATION")
    private fun dictate(result: MethodChannel.Result) {
        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
            putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
            putExtra(RecognizerIntent.EXTRA_PROMPT, "Speak a message for Crew")
        }
        pending = result
        try {
            startActivityForResult(intent, voiceRequest)
        } catch (e: ActivityNotFoundException) {
            pending = null
            result.error("unavailable", "No speech recognizer installed", null)
        } catch (e: SecurityException) {
            pending = null
            result.error("denied", "Speech recognition blocked", null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (gemma.handle(requestCode, resultCode, data)) return
        if (backups.handle(requestCode, resultCode, data)) return
        if (requestCode != voiceRequest) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val result = pending ?: return
        pending = null
        when (resultCode) {
            Activity.RESULT_CANCELED -> result.success(null)
            Activity.RESULT_OK -> result.success(
                data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull().orEmpty()
            )
            else -> result.error("failed", "Recognition failed", null)
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        gemma.detach()
        backups.finish(null)
        reminders.detach()
        speaker.close()
        pending?.success(null)
        pending = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}

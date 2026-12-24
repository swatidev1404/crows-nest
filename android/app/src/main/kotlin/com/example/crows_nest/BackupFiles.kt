package com.example.crows_nest

import android.app.Activity
import android.content.Intent
import android.net.Uri
import java.io.ByteArrayOutputStream
import kotlin.concurrent.thread
import io.flutter.plugin.common.MethodChannel

class BackupFiles(private val activity: Activity) {
    private val request = 4813
    private val limit = 32 * 1024 * 1024
    private var pending: MethodChannel.Result? = null
    private var payload: String? = null

    @Suppress("DEPRECATION")
    fun attach(channel: MethodChannel) {
        channel.setMethodCallHandler { call, result ->
            if (pending != null) {
                result.error("busy", "A file operation is in progress", null)
                return@setMethodCallHandler
            }
            val intent = when (call.method) {
                "save" -> Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    type = "application/json"
                    putExtra(Intent.EXTRA_TITLE, call.argument<String>("name"))
                }
                "open" -> Intent(Intent.ACTION_OPEN_DOCUMENT).apply { type = "*/*" }
                else -> {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
            }
            payload = if (call.method == "save") call.argument<String>("data") else null
            intent.addCategory(Intent.CATEGORY_OPENABLE)
            intent.putExtra(Intent.EXTRA_LOCAL_ONLY, true)
            pending = result
            try {
                activity.startActivityForResult(intent, request)
            } catch (e: RuntimeException) {
                finish(null, "picker")
            }
        }
    }

    fun handle(code: Int, status: Int, intent: Intent?): Boolean {
        if (code != request) return false
        if (pending == null) return true
        val uri = intent?.data
        if (status != Activity.RESULT_OK) {
            finish(null)
        } else if (uri == null || uri.scheme != "content") {
            finish(null, "file")
        } else {
            val data = payload
            thread(name = "crew-backup") {
                try {
                    val value = if (data == null) read(uri) else {
                        val bytes = data.toByteArray(Charsets.UTF_8)
                        require(bytes.size <= limit)
                        checkNotNull(activity.contentResolver.openOutputStream(uri, "wt")).use {
                            it.write(bytes)
                        }
                        "saved"
                    }
                    activity.runOnUiThread { finish(value) }
                } catch (e: Exception) {
                    activity.runOnUiThread { finish(null, "file") }
                }
            }
        }
        return true
    }

    private fun read(uri: Uri): String {
        val buffer = ByteArray(8192)
        val bytes = ByteArrayOutputStream()
        checkNotNull(activity.contentResolver.openInputStream(uri)).use { stream ->
            while (true) {
                val count = stream.read(buffer)
                if (count < 0) break
                require(bytes.size() + count <= limit)
                bytes.write(buffer, 0, count)
            }
        }
        return bytes.toByteArray().decodeToString(throwOnInvalidSequence = true)
    }

    fun finish(value: String?, error: String? = null) {
        val result = pending ?: return
        pending = null
        payload = null
        if (error == null) result.success(value)
        else result.error(error, "Backup file unavailable", null)
    }
}

package com.example.crows_nest

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Process
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.Executors

/** Only the selected, verified model enters private storage. No network inference. */
internal class GemmaChannel(private val activity: Activity) {
    companion object {
        private const val PICK = 4814
        private const val SIZE = 584417280L
        private const val SHA = "1325ae366d31950f137c9c357b9fa89448b176d76998180c08ceaca78bba98be"
        private const val PAGE = "https://huggingface.co/litert-community/Gemma3-1B-IT/blob/main/gemma3-1b-it-int4.litertlm"
        // Serialize inference, file replacement and removal across activity recreation.
        private val worker = Executors.newSingleThreadExecutor()
    }

    private val app = activity.applicationContext
    private val model = File(app.noBackupFilesDir, "gemma3-1b-it-int4.litertlm")
    private val cache = File(app.cacheDir, "gemma")
    private val prefs = app.getSharedPreferences("gemma", 0)
    private var picker: MethodChannel.Result? = null
    @Volatile private var detached = false
    private var busy = false

    private fun status() = when {
        !Process.is64Bit() -> "unsupported"
        model.length() != SIZE -> "missing"
        prefs.getBoolean("enabled", false) -> "enabled"
        else -> "disabled"
    }

    @Suppress("DEPRECATION")
    fun attach(channel: MethodChannel) {
        channel.setMethodCallHandler { call, result ->
            if (busy || picker != null) {
                result.error("busy", "Gemma is busy", null)
                return@setMethodCallHandler
            }
            when (call.method) {
                "source" -> try {
                    activity.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(PAGE)))
                    result.success(null)
                } catch (_: RuntimeException) {
                    result.error("browser", "Cannot open the model page", null)
                }
                "import" -> try {
                    picker = result
                    activity.startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        type = "*/*"
                        addCategory(Intent.CATEGORY_OPENABLE)
                        putExtra(Intent.EXTRA_LOCAL_ONLY, true)
                    }, PICK)
                } catch (_: RuntimeException) {
                    picker = null
                    result.error("picker", "Cannot open the file picker", null)
                }
                "status" -> result.success(status())
                "enable" -> {
                    prefs.edit().putBoolean("enabled", call.arguments == true).apply()
                    result.success(status())
                }
                "remove" -> run(result, "remove") {
                    prefs.edit().putBoolean("enabled", false).apply()
                    check(!model.exists() || model.delete())
                    check(cache.deleteRecursively())
                    status()
                }
                "draft" -> {
                    val prompt = call.arguments as? String
                    if (status() != "enabled" || prompt == null || prompt.length > 2500) {
                        result.success(null)
                    } else run(result, "inference") {
                        cache.mkdirs()
                        generateDraft(model.absolutePath, cache.absolutePath, prompt)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    fun handle(code: Int, outcome: Int, data: Intent?): Boolean {
        if (code != PICK) return false
        val result = picker ?: return true
        picker = null
        val uri = data?.data
        if (outcome != Activity.RESULT_OK) result.success(status())
        else if (uri?.scheme != "content") result.error("file", "Invalid file", null)
        else run(result, "file") {
            val temp = File(model.parentFile, "gemma.partial")
            try {
                check(app.noBackupFilesDir.usableSpace > SIZE + 600_000_000L) { "space" }
                val hash = MessageDigest.getInstance("SHA-256")
                checkNotNull(app.contentResolver.openInputStream(uri)).use { input ->
                    temp.outputStream().use { output ->
                        val buffer = ByteArray(256 * 1024)
                        var count = 0L
                        while (true) {
                            val n = input.read(buffer)
                            if (n < 0) break
                            count += n
                            require(count <= SIZE)
                            hash.update(buffer, 0, n)
                            output.write(buffer, 0, n)
                        }
                        require(count == SIZE)
                    }
                }
                require(hash.digest().joinToString("") { "%02x".format(it) } == SHA)
                check(temp.renameTo(model))
                prefs.edit().putBoolean("enabled", true).apply()
                status()
            } finally {
                temp.delete()
            }
        }
        return true
    }

    private fun run(result: MethodChannel.Result, code: String, task: () -> String) {
        busy = true
        worker.execute {
            val value = try {
                task()
            } catch (e: Exception) {
                fail(result, if (e.message == "space") "space" else code)
                return@execute
            } catch (_: LinkageError) {
                fail(result, "runtime")
                return@execute
            } catch (_: OutOfMemoryError) {
                fail(result, "memory")
                return@execute
            }
            activity.runOnUiThread {
                busy = false
                if (!detached) result.success(value)
            }
        }
    }

    private fun fail(result: MethodChannel.Result, code: String) {
        activity.runOnUiThread {
            busy = false
            if (!detached) result.error(code, "Local Gemma operation failed", null)
        }
    }

    fun detach() {
        detached = true
        picker = null
    }
}

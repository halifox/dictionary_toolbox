package com.halifox.dictionarytoolbox

import android.app.Activity
import android.content.Intent
import android.content.ContentResolver
import android.net.Uri
import android.os.Build
import android.provider.OpenableColumns
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File

internal class IncomingDictionaryShare(private val activity: Activity) {
    private val pending = ArrayDeque<Map<String, Any>>()
    private lateinit var channel: MethodChannel

    fun attach(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, "dictionary_toolbox/incoming_share")
        channel.setMethodCallHandler { call, result ->
            if (call.method == "take") {
                result.success(pending.removeFirstOrNull())
            } else {
                result.notImplemented()
            }
        }
    }

    fun accept(intent: Intent?) {
        val action = intent?.action ?: return
        if (action != Intent.ACTION_SEND && action != Intent.ACTION_SEND_MULTIPLE &&
            action != Intent.ACTION_PROCESS_TEXT) return
        Thread {
            val payload: Map<String, Any> = try {
                read(intent)
            } catch (error: Exception) {
                mapOf("error" to (error.message ?: "无法读取分享内容。"))
            }
            activity.runOnUiThread {
                pending.addLast(payload)
                if (::channel.isInitialized) channel.invokeMethod("available", null)
            }
        }.start()
    }

    @Suppress("DEPRECATION")
    private fun uris(intent: Intent): List<Uri> {
        val stream = if (intent.action == Intent.ACTION_SEND_MULTIPLE) {
            if (Build.VERSION.SDK_INT >= 33) {
                intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java).orEmpty()
            } else {
                intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM).orEmpty()
            }
        } else {
            val value = if (Build.VERSION.SDK_INT >= 33) {
                intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
            }
            listOfNotNull(value)
        }
        val clip = intent.clipData
        return (stream + (0 until (clip?.itemCount ?: 0)).mapNotNull {
            clip?.getItemAt(it)?.uri
        }).distinct()
    }

    private fun read(intent: Intent): Map<String, Any> {
        val files = uris(intent)
        if (files.isEmpty()) {
            val key = if (intent.action == Intent.ACTION_PROCESS_TEXT) {
                Intent.EXTRA_PROCESS_TEXT
            } else {
                Intent.EXTRA_TEXT
            }
            val text = intent.getCharSequenceExtra(key)?.toString()
                ?: intent.clipData?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.text?.toString()
                ?: throw IllegalArgumentException("没有可读取的分享内容。")
            require(text.length <= 65536) { "分享文本过长，请以词库文件分享。" }
            return mapOf("text" to text)
        }

        require(files.size <= 32) { "一次最多分享 32 份文件。" }
        val imported = mutableListOf<Map<String, String>>()
        var total = 0L
        try {
            for (uri in files) {
                require(uri.scheme == ContentResolver.SCHEME_CONTENT) { "分享的文件需要 Android 文件读取授权。" }
                val resolver = activity.contentResolver
                val name = resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                    ?.use { if (it.moveToFirst()) it.getString(0) else null }
                    ?.substringAfterLast('/')?.substringAfterLast('\\')?.take(255)
                    ?: "共享词表.txt"
                val file = File.createTempFile("incoming-dictionary-", ".tmp", activity.cacheDir)
                imported.add(mapOf("name" to name, "path" to file.path))
                val input = resolver.openInputStream(uri)
                    ?: throw IllegalArgumentException("无法打开分享的文件。")
                input.use { stream ->
                    file.outputStream().use { output ->
                        val buffer = ByteArray(64 * 1024)
                        var size = 0L
                        while (true) {
                            val count = stream.read(buffer)
                            if (count < 0) break
                            size += count
                            total += count
                            require(size <= 64L * 1024 * 1024 && total <= 128L * 1024 * 1024) {
                                "分享文件超过读取上限。"
                            }
                            output.write(buffer, 0, count)
                        }
                    }
                }
            }
            return mapOf("files" to imported)
        } catch (error: Exception) {
            for (file in imported) File(file.getValue("path")).delete()
            throw error
        }
    }
}

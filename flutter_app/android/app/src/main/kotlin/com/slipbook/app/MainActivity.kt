package com.slipbook.app

import android.Manifest
import android.content.ContentUris
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException

class MainActivity : FlutterActivity() {
    private var shareChannel: MethodChannel? = null
    private var shareOutChannel: MethodChannel? = null
    private var backupChannel: MethodChannel? = null
    // Dart 侧还没接线时收到的分享/选中文字，先攒着，等它主动来取。
    private val pendingSharedPaths = mutableListOf<String>()
    private val backupFolderName = "SlipBook备份"
    private val backupRelativePath = "${Environment.DIRECTORY_DOWNLOADS}/$backupFolderName/"
    private val backupKeepCount = 1

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleShareIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleShareIntent(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        shareChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "slipbook/share",
        )
        // 冷启动时 Dart 还没接线，先把这次带来的内容交回去，避免丢。
        shareChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "consumePending" -> {
                    val paths = pendingSharedPaths.toList()
                    pendingSharedPaths.clear()
                    result.success(paths)
                }
                else -> result.notImplemented()
            }
        }
        backupChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "slipbook/backup",
        )
        // 把条目文本发到系统分享面板（飞书、微信、邮件等）
        shareOutChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "slipbook/share_out",
        )
        shareOutChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "shareText" -> {
                    val text = call.argument<String>("text")
                    val subject = call.argument<String>("subject")
                    if (text.isNullOrEmpty()) {
                        result.success(false)
                    } else {
                        result.success(shareTextOut(text, subject))
                    }
                }
                else -> result.notImplemented()
            }
        }
        backupChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "saveBackup" -> {
                    val name = call.argument<String>("name")
                    val bytes = call.argument<ByteArray>("bytes")
                    if (name.isNullOrBlank() || bytes == null) {
                        result.success(null)
                    } else {
                        Thread {
                            val saved = saveBackupToDownloads(name, bytes)
                            runOnUiThread { result.success(saved) }
                        }.start()
                    }
                }
                "listBackups" -> {
                    Thread {
                        val items = listBackupsFromDownloads()
                        runOnUiThread { result.success(items) }
                    }.start()
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun shareTextOut(text: String, subject: String?): Boolean {
        return try {
            val send = Intent(Intent.ACTION_SEND).apply {
                type = "text/plain"
                putExtra(Intent.EXTRA_TEXT, text)
                if (!subject.isNullOrBlank()) {
                    putExtra(Intent.EXTRA_SUBJECT, subject)
                }
            }
            val chooser = Intent.createChooser(send, "分享到").apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(chooser)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun saveBackupToDownloads(name: String, bytes: ByteArray): String? {
        val safe = safeName(name)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = contentResolver
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, safe)
                put(MediaStore.Downloads.MIME_TYPE, "application/zip")
                put(MediaStore.Downloads.RELATIVE_PATH, backupRelativePath)
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val uri = try {
                resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
            } catch (_: Exception) {
                null
            } ?: return null
            try {
                val stream = resolver.openOutputStream(uri)
                    ?: throw IOException("open backup stream failed")
                stream.use { it.write(bytes) }
                val done = ContentValues().apply {
                    put(MediaStore.Downloads.IS_PENDING, 0)
                }
                resolver.update(uri, done, null, null)
                pruneMediaBackups(resolver)
                return "$backupRelativePath$safe"
            } catch (_: Exception) {
                try {
                    resolver.delete(uri, null, null)
                } catch (_: Exception) {
                }
                return null
            }
        }
        if (checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            runOnUiThread {
                requestPermissions(
                    arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE),
                    9001,
                )
            }
            return null
        }
        return try {
            val dir = backupPublicDir()
            if (!dir.exists() && !dir.mkdirs()) return null
            val file = File(dir, safe)
            file.writeBytes(bytes)
            pruneFileBackups(dir)
            file.absolutePath
        } catch (_: Exception) {
            null
        }
    }

    private fun listBackupsFromDownloads(): List<Map<String, Any>> {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val items = mutableListOf<Map<String, Any>>()
            try {
                val projection = arrayOf(
                    MediaStore.Downloads.DISPLAY_NAME,
                    MediaStore.Downloads.SIZE,
                    MediaStore.Downloads.DATE_MODIFIED,
                )
                contentResolver.query(
                    MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                    projection,
                    "${MediaStore.Downloads.RELATIVE_PATH} = ?",
                    arrayOf(backupRelativePath),
                    "${MediaStore.Downloads.DISPLAY_NAME} DESC",
                )?.use { cursor ->
                    while (cursor.moveToNext()) {
                        val name = cursor.getString(0) ?: continue
                        if (!name.startsWith("auto-") || !name.endsWith(".zip")) continue
                        items.add(
                            mapOf(
                                "name" to name,
                                "location" to "$backupRelativePath$name",
                                "size" to cursor.getLong(1),
                                "modified" to cursor.getLong(2) * 1000L,
                            ),
                        )
                    }
                }
            } catch (_: Exception) {
            }
            return items
        }
        val dir = backupPublicDir()
        if (!dir.exists()) return emptyList()
        return dir.listFiles()
            ?.filter { it.isFile && it.name.startsWith("auto-") && it.name.endsWith(".zip") }
            ?.sortedByDescending { it.name }
            ?.map {
                mapOf(
                    "name" to it.name,
                    "location" to it.absolutePath,
                    "size" to it.length(),
                    "modified" to it.lastModified(),
                )
            } ?: emptyList()
    }

    private fun pruneMediaBackups(resolver: android.content.ContentResolver) {
        try {
            val ids = mutableListOf<Long>()
            resolver.query(
                MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                arrayOf(MediaStore.Downloads._ID, MediaStore.Downloads.DISPLAY_NAME),
                "${MediaStore.Downloads.RELATIVE_PATH} = ?",
                arrayOf(backupRelativePath),
                "${MediaStore.Downloads.DISPLAY_NAME} DESC",
            )?.use { cursor ->
                while (cursor.moveToNext()) {
                    val name = cursor.getString(1) ?: continue
                    if (!name.startsWith("auto-") || !name.endsWith(".zip")) continue
                    ids.add(cursor.getLong(0))
                }
            }
            for (id in ids.drop(backupKeepCount)) {
                val uri = ContentUris.withAppendedId(
                    MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                    id,
                )
                resolver.delete(uri, null, null)
            }
        } catch (_: Exception) {
        }
    }

    private fun backupPublicDir(): File {
        @Suppress("DEPRECATION")
        val downloads = Environment.getExternalStoragePublicDirectory(
            Environment.DIRECTORY_DOWNLOADS,
        )
        return File(downloads, backupFolderName)
    }

    private fun pruneFileBackups(dir: File) {
        val files = dir.listFiles()
            ?.filter { it.isFile && it.name.startsWith("auto-") && it.name.endsWith(".zip") }
            ?.sortedByDescending { it.name }
            ?: return
        for (file in files.drop(backupKeepCount)) {
            try {
                file.delete()
            } catch (_: Exception) {
            }
        }
    }

    private fun handleShareIntent(intent: Intent?) {
        if (intent == null) return
        // 在别的应用里选中文字 → 系统菜单点「SlipBook」，直接把这段文字存进待导入。
        if (intent.action == Intent.ACTION_PROCESS_TEXT) {
            handleProcessText(intent)
            return
        }
        if (intent.action != Intent.ACTION_SEND && intent.action != Intent.ACTION_SEND_MULTIPLE) {
            return
        }
        val dir = File(filesDir, "shared")
        if (!dir.exists()) dir.mkdirs()
        val stamp = System.currentTimeMillis()
        val saved = mutableListOf<String>()
        var index = 0

        val uris = mutableListOf<Uri>()
        if (intent.action == Intent.ACTION_SEND) {
            @Suppress("DEPRECATION")
            (intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM))?.let { uris.add(it) }
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)?.let { uris.addAll(it) }
        }
        val clip = intent.clipData
        if (clip != null) {
            for (i in 0 until clip.itemCount) {
                clip.getItemAt(i).uri?.let { uris.add(it) }
            }
        }

        for (uri in uris.distinct()) {
            try {
                val name = displayName(uri) ?: "shared_${stamp}_$index"
                val safe = safeName(name)
                val target = File(dir, "${stamp}_${index}_$safe")
                contentResolver.openInputStream(uri)?.use { input ->
                    target.outputStream().use { output -> input.copyTo(output) }
                }
                if (target.exists() && target.length() > 0) {
                    saved.add(target.absolutePath)
                    index++
                }
            } catch (_: Exception) {
            }
        }

        val text = intent.getStringExtra(Intent.EXTRA_TEXT)
        if (!text.isNullOrBlank() && saved.isEmpty()) {
            try {
                val target = File(dir, "${stamp}_share.txt")
                target.writeText(text.take(2 * 1024 * 1024), Charsets.UTF_8)
                saved.add(target.absolutePath)
            } catch (_: Exception) {
            }
        }

        if (saved.isNotEmpty()) {
            deliverShared(saved)
        }
    }

    private fun deliverShared(paths: List<String>) {
        if (paths.isEmpty()) return
        val channel = shareChannel
        if (channel == null) {
            // Dart 侧还没就绪，先收着，等它启动后调 consumePending 取走。
            pendingSharedPaths.addAll(paths)
            return
        }
        channel.invokeMethod("incoming", paths)
    }

    // ACTION_PROCESS_TEXT：把选中文字落成 txt 放进待导入目录。
    private fun handleProcessText(intent: Intent) {
        val text = intent.getCharSequenceExtra(Intent.EXTRA_PROCESS_TEXT)?.toString()
        if (text.isNullOrBlank()) return
        val dir = File(filesDir, "shared")
        if (!dir.exists()) dir.mkdirs()
        try {
            val target = File(dir, "${System.currentTimeMillis()}_selected.txt")
            target.writeText(text.take(2 * 1024 * 1024), Charsets.UTF_8)
            deliverShared(listOf(target.absolutePath))
        } catch (_: Exception) {
        }
    }

    private fun displayName(uri: Uri): String? {
        try {
            contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (index >= 0 && cursor.moveToFirst()) {
                    return cursor.getString(index)
                }
            }
        } catch (_: Exception) {
        }
        return uri.lastPathSegment?.substringAfterLast('/')
    }

    private fun safeName(value: String): String {
        val cleaned = value.replace(Regex("[\\\\/:*?\"<>|\\r\\n]"), "_").trim()
        return if (cleaned.isEmpty()) "shared" else cleaned.take(120)
    }
}

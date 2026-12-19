package com.mangaku.mangaku

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.BatteryManager
import android.provider.OpenableColumns
import android.view.KeyEvent
import android.view.WindowManager
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File

class MainActivity : FlutterActivity() {
    private val fileChannel = "com.mangaku.reader/file"
    private val readerChannel = "com.mangaku.reader/reader"
    private val appChannel = "com.mangaku.reader/app"
    private val requestPickFile = 4312
    private var pendingPick: MethodChannel.Result? = null
    private var volumeKeysEnabled = false
    private var readerMethodChannel: MethodChannel? = null

    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
        if (volumeKeysEnabled && (keyCode == KeyEvent.KEYCODE_VOLUME_UP || keyCode == KeyEvent.KEYCODE_VOLUME_DOWN)) {
            readerMethodChannel?.invokeMethod(
                "volumeKey",
                if (keyCode == KeyEvent.KEYCODE_VOLUME_UP) "up" else "down"
            )
            return true
        }
        return super.onKeyDown(keyCode, event)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val rc = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, readerChannel)
        readerMethodChannel = rc
        rc.setMethodCallHandler { call, result ->
            when (call.method) {
                "setKeepScreenOn" -> {
                    val on = call.arguments as? Boolean ?: false
                    runOnUiThread {
                        if (on) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                    }
                    result.success(null)
                }
                "getBatteryLevel" -> {
                    val bm = getSystemService(Context.BATTERY_SERVICE) as? BatteryManager
                    val level = bm?.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY) ?: -1
                    result.success(if (level in 0..100) level else null)
                }
                "setVolumeKeysEnabled" -> {
                    volumeKeysEnabled = call.arguments as? Boolean ?: false
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, appChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openUrl" -> {
                        val url = call.arguments as? String ?: ""
                        if (url.isEmpty()) {
                            result.error("BAD_URL", "链接为空", null)
                        } else {
                            try {
                                startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
                                result.success(true)
                            } catch (e: Exception) {
                                result.error("NO_BROWSER", e.message ?: "没有可用的浏览器", null)
                            }
                        }
                    }
                    "installApk" -> {
                        val path = call.arguments as? String ?: ""
                        val file = File(path)
                        if (path.isEmpty() || !file.exists()) {
                            result.error("NOT_FOUND", "安装包不存在", null)
                        } else {
                            try {
                                val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
                                val intent = Intent(Intent.ACTION_VIEW).apply {
                                    setDataAndType(uri, "application/vnd.android.package-archive")
                                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(intent)
                                result.success(true)
                            } catch (e: Exception) {
                                result.error("INSTALL_FAILED", e.message ?: "无法启动安装程序", null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, fileChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickTextFile" -> {
                        if (pendingPick != null) {
                            result.error("BUSY", "文件选择正在进行", null)
                        } else {
                            pendingPick = result
                            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "*/*"
                                putExtra(
                                    Intent.EXTRA_MIME_TYPES,
                                    arrayOf("application/json", "text/plain", "application/octet-stream")
                                )
                            }
                            try {
                                startActivityForResult(intent, requestPickFile)
                            } catch (e: Exception) {
                                pendingPick = null
                                result.error("NO_PICKER", e.message ?: "无法打开文件选择器", null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != requestPickFile) return
        val result = pendingPick ?: return
        pendingPick = null
        if (resultCode != Activity.RESULT_OK) {
            result.success(null)
            return
        }
        val uri: Uri = data?.data ?: run {
            result.success(null)
            return
        }
        try {
            val bytes = contentResolver.openInputStream(uri)?.use { input ->
                val out = ByteArrayOutputStream()
                val buf = ByteArray(8192)
                var total = 0
                while (true) {
                    val n = input.read(buf)
                    if (n < 0) break
                    total += n
                    if (total > 512 * 1024) {
                        result.error("TOO_LARGE", "配置文件过大（超过 512 KB）", null)
                        return
                    }
                    out.write(buf, 0, n)
                }
                out.toByteArray()
            }
            if (bytes == null) {
                result.error("READ_FAILED", "无法读取文件", null)
                return
            }
            var name = ""
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { cursor ->
                    if (cursor.moveToFirst()) {
                        val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                        if (idx >= 0) name = cursor.getString(idx) ?: ""
                    }
                }
            result.success(mapOf("name" to name, "content" to String(bytes, Charsets.UTF_8)))
        } catch (e: Exception) {
            result.error("READ_FAILED", e.message ?: "读取文件失败", null)
        }
    }
}

package com.shivohamlabs.jugni

import android.app.*
import android.os.*
import android.content.Intent
import androidx.core.app.NotificationCompat
import com.ryanheise.audioservice.AudioServiceActivity
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLRequest
import com.yausername.ffmpeg.FFmpeg
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

class DownloadService : Service() {
    override fun onBind(intent: Intent?) = null
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (Build.VERSION.SDK_INT >= 26) getSystemService(NotificationManager::class.java)
            .createNotificationChannel(NotificationChannel("downloads","Downloads",NotificationManager.IMPORTANCE_LOW))
        val notification = NotificationCompat.Builder(this,"downloads")
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle("Jugni · YouTube import (via yt-dlp)")
            .setContentText(intent?.getStringExtra("line") ?: "Downloading audio")
            .setOnlyAlertOnce(true).setOngoing(true).build()
        startForeground(41,notification)
        return START_NOT_STICKY
    }
}
class MainActivity : AudioServiceActivity() {
    private lateinit var library: MusicFolders

    @Suppress("DEPRECATION")
    private fun verifyUpgrade(apk: java.io.File) {
        val flags = android.content.pm.PackageManager.GET_SIGNATURES
        val current = packageManager.getPackageInfo(packageName, flags)
        val next = packageManager.getPackageArchiveInfo(apk.path, flags)
            ?: error("Invalid APK")
        require(next.packageName == packageName && next.versionCode > current.versionCode) {
            "This APK is not a newer Jugni build."
        }
        require(!next.signatures.isNullOrEmpty() && next.signatures.contentEquals(current.signatures)) {
            "Android signing certificate mismatch. Update cancelled."
        }
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        // Android can drop a non-printing first key before the player receives focus.
        if (hasFocus && currentFocus == null) {
            findViewById<android.view.View>(FLUTTER_VIEW_ID)?.requestFocus()
        }
    }

    override fun onResume() {
        super.onResume()
        if (::library.isInitialized) library.startWatching()
    }

    override fun onPause() {
        if (::library.isInitialized) library.stopWatching()
        super.onPause()
    }

    @Deprecated("Required by the Flutter activity result bridge")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == MusicFolders.PICK) library.picked(resultCode, data)
    }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        SyncJob.openingPlayer()
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "jugni/install").setMethodCallHandler { call, result ->
            when (call.method) {
                "abis" -> result.success(Build.SUPPORTED_ABIS.toList())
                "install" -> {
                    val apk = java.io.File(cacheDir, "jugni-updates/jugni.apk")
                    thread {
                        try {
                            verifyUpgrade(apk)
                            runOnUiThread {
                                try {
                                    if (Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()) {
                                        startActivity(Intent(android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                            android.net.Uri.parse("package:$packageName")))
                                        result.success(false)
                                    } else {
                                        val uri = androidx.core.content.FileProvider.getUriForFile(
                                            this, "$packageName.updates", apk)
                                        startActivity(Intent(Intent.ACTION_VIEW)
                                            .setDataAndType(uri, "application/vnd.android.package-archive")
                                            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
                                        result.success(true)
                                    }
                                } catch (e: Exception) { result.error("install", e.message, null) }
                            }
                        } catch (e: Exception) { result.error("verify", e.message, null) }
                    }
                }
                else -> result.notImplemented()
            }
        }
        val folders = MethodChannel(engine.dartExecutor.binaryMessenger, "jugni/folders")
        library = MusicFolders(this, folders)
        folders.setMethodCallHandler(library)
        val channel = MethodChannel(engine.dartExecutor.binaryMessenger,"jugni/tools")
        channel.setMethodCallHandler { call, result ->
            if (call.method == "conditions") {
                result.success(SyncJob.conditions(this))
                return@setMethodCallHandler
            }
            if (call.method == "schedule") {
                result.success(SyncJob.schedule(this, call.arguments == true))
                return@setMethodCallHandler
            }
            thread {
                val service = Intent(this,DownloadService::class.java)
                val args = call.argument<List<String>>("args") ?: emptyList()
                val download = call.method == "yt" && args.contains("-x")
                try {
                    val dl = YoutubeDL.getInstance()
                    val value = when (call.method) {
                        "cancel" -> { dl.destroyProcessById("jugni"); null }
                        "update" -> {
                            dl.init(applicationContext)
                            dl.updateYoutubeDL(applicationContext, if (call.argument<Boolean>("nightly") == true)
                                YoutubeDL.UpdateChannel.NIGHTLY else YoutubeDL.UpdateChannel.STABLE)
                            dl.versionName(applicationContext)
                        }
                        "ff" -> {
                            dl.init(applicationContext)
                            FFmpeg.getInstance().init(applicationContext)
                            val builder = ProcessBuilder(listOf(applicationInfo.nativeLibraryDir + "/libffmpeg.so") + args)
                            val packages = noBackupFilesDir.absolutePath + "/youtubedl-android/packages"
                            builder.environment()["LD_LIBRARY_PATH"] = "$packages/python/usr/lib:$packages/ffmpeg/usr/lib"
                            builder.environment()["TMPDIR"] = cacheDir.absolutePath
                            val process = builder.redirectErrorStream(true).start()
                            val text = process.inputStream.bufferedReader().use { it.readText() }
                            if (process.waitFor() != 0 && call.argument<Boolean>("probe") != true) error(text.takeLast(600))
                            text
                        }
                        "yt" -> {
                            if (download) {
                                if (Build.VERSION.SDK_INT >= 26) startForegroundService(service) else startService(service)
                            }
                            dl.init(applicationContext)
                            FFmpeg.getInstance().init(applicationContext)
                            val request = YoutubeDLRequest(call.argument<String>("url")!!).addCommands(args)
                            var last = 0L
                            dl.execute(request,"jugni",false) { _,_,line ->
                                runOnUiThread { channel.invokeMethod("progress",line) }
                                if (download && SystemClock.elapsedRealtime()-last>1500) {
                                    startService(service.putExtra("line",line.take(90)))
                                    last = SystemClock.elapsedRealtime()
                                }
                            }.out
                        }
                        else -> error("Unknown operation")
                    }
                    runOnUiThread { result.success(value) }
                } catch (e: LinkageError) {
                    // Initialization failures in optional media tools must not kill playback.
                    val cause = e.cause ?: e
                    runOnUiThread { result.error("media_init", cause.toString().takeLast(500), null) }
                } catch (e: Exception) {
                    runOnUiThread { result.error("media",e.message?.takeLast(500),null) }
                } finally {
                    if (download) stopService(service)
                }
            }
        }
    }
}

package com.shivohamlabs.jugni

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.BatteryManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.FlutterInjector
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.concurrent.thread

class SyncJob : JobService() {
    companion object {
        private const val ID = 582
        private var worker: SyncJob? = null
        private var playerProcess = false
        fun openingPlayer() {
            playerProcess = true
            worker?.finish()
        }
        fun conditions(context: Context): Int {
            val manager = context.getSystemService(ConnectivityManager::class.java)
            val wifi = manager.getNetworkCapabilities(manager.activeNetwork)
                ?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true
            val powered = context.getSystemService(BatteryManager::class.java).isCharging
            return (if (wifi) 1 else 0) + (if (powered) 2 else 0)
        }
        fun schedule(context: Context, enabled: Boolean): Boolean {
            val scheduler = context.getSystemService(JobScheduler::class.java)
            if (!enabled) {
                scheduler.cancel(ID)
                return true
            }
            if (scheduler.getPendingJob(ID) != null) return true
            val job = JobInfo.Builder(ID, ComponentName(context, SyncJob::class.java))
                .setPeriodic(30 * 60 * 1000L)
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .setPersisted(true).build()
            return scheduler.schedule(job) == JobScheduler.RESULT_SUCCESS
        }
    }

    private var engine: FlutterEngine? = null
    private var job: JobParameters? = null

    override fun onStartJob(params: JobParameters): Boolean {
        // The player engine already owns the database and timer in an active process.
        if (playerProcess || worker != null) return false
        worker = this
        job = params
        val flutter = FlutterEngine(applicationContext)
        engine = flutter
        val messenger = flutter.dartExecutor.binaryMessenger
        MethodChannel(messenger, "jugni/tools").setMethodCallHandler { call, result ->
            when (call.method) {
                "conditions" -> result.success(conditions(this))
                "finished" -> {
                    result.success(null)
                    mainExecutorCompat { finish() }
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(messenger, "jugni/folders").setMethodCallHandler { call, result ->
            if (call.method != "stage") result.notImplemented()
            else thread {
                try {
                    val path = stageDocument(this, call.arguments as String)
                    mainExecutorCompat {
                        if (engine === flutter) result.success(path) else File(path).delete()
                    }
                } catch (e: Exception) {
                    mainExecutorCompat { if (engine === flutter) result.error("folder", e.message, null) }
                }
            }
        }
        flutter.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint(
            FlutterInjector.instance().flutterLoader().findAppBundlePath(), "backgroundSync"))
        return true
    }

    private fun mainExecutorCompat(task: () -> Unit) {
        android.os.Handler(mainLooper).post { task() }
    }

    private fun finish() {
        val params = job ?: return
        job = null
        engine?.destroy()
        engine = null
        worker = null
        jobFinished(params, false)
    }

    override fun onStopJob(params: JobParameters): Boolean {
        job = null
        engine?.destroy()
        engine = null
        worker = null
        return false
    }
}

fun stageDocument(context: Context, uri: String): String {
    val file = File.createTempFile("jugni-stage-", ".audio", context.cacheDir)
    try {
        checkNotNull(context.contentResolver.openInputStream(Uri.parse(uri))).use { input ->
            file.outputStream().use { input.copyTo(it) }
        }
        return file.path
    } catch (e: Exception) {
        file.delete()
        throw e
    }
}

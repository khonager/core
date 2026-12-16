package dev.khonager.core_app

import android.content.Context
import android.os.Environment
import androidx.work.*
import java.io.File
import java.io.IOException
import java.util.concurrent.TimeUnit

class ApkWorker(context: Context, params: WorkerParameters) : Worker(context, params) {
    companion object {
        // Serialize publication with cancellation and replacement, never network I/O.
        val lock = Any()
        fun schedule(context: Context, key: String, job: String, renew: Boolean = false) {
            val request = OneTimeWorkRequest.Builder(ApkWorker::class.java)
                .setInputData(Data.Builder().putString("key", key).putString("job", job).build())
                .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
                .setBackoffCriteria(BackoffPolicy.LINEAR, 10, TimeUnit.SECONDS)
                .build()
            val policy = if (renew) ExistingWorkPolicy.APPEND_OR_REPLACE else ExistingWorkPolicy.KEEP
            WorkManager.getInstance(context).enqueueUniqueWork(job, policy, request)
        }
    }

    override fun doWork(): Result {
        val key = inputData.getString("key")!!
        val job = inputData.getString("job")!!
        val prefs = applicationContext.getSharedPreferences("core.downloads.v1", Context.MODE_PRIVATE)
        val dir = applicationContext.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS) ?: return Result.retry()
        val part = File(dir, "$job.part")
        fun current() = prefs.getString("$key.job", null) == job
        val source = synchronized(lock) {
            if (!current() || prefs.getString("$key.state", null) != "downloading") return Result.success()
            prefs.getString("$key.source", null)!!
        }
        val completed = File(dir, "$job.apk")
        // A process death can occur between the atomic rename and the state commit.
        val outcome = if (!part.exists() && completed.length() == prefs.getLong("$key.size", -1)) {
            Transfer.COMPLETE
        } else try {
            ApkTransfer(
                part, prefs.getLong("$key.size", 0), prefs.getString("$key.digest", null),
                prefs.getString("$key.etag", null),
                saveTag = { tag ->
                    synchronized(lock) {
                        if (current()) prefs.edit().putString("$key.etag", tag).commit()
                    }
                },
                stopped = { isStopped || !current() },
            ).run(source)
        } catch (_: IOException) {
            Transfer.RETRY
        }
        synchronized(lock) {
            if (!current()) {
                part.delete()
                return Result.success()
            }
            if (isStopped) return Result.retry()
            val edit = prefs.edit()
            when (outcome) {
                Transfer.COMPLETE -> {
                    if (part.exists() && !part.renameTo(completed)) return Result.retry()
                    edit.putString("$key.state", "ready").remove("$key.source")
                }
                Transfer.INVALID -> edit.putString("$key.state", "failed").remove("$key.source")
                Transfer.REFRESH -> {
                    if (prefs.contains("$key.api")) edit.putString("$key.state", "refresh")
                    else return Result.retry()
                }
                Transfer.RETRY -> return Result.retry()
            }
            edit.commit()
            return Result.success()
        }
    }
}

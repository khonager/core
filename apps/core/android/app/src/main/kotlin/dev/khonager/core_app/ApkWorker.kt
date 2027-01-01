package dev.khonager.core_app

import android.content.Context
import android.os.Environment
import androidx.work.*
import java.io.File
import java.io.IOException
import java.util.concurrent.TimeUnit

class ApkWorker(context: Context, params: WorkerParameters) : Worker(context, params) {
    companion object {
        // All jobs run in the default app process. Serialize ownership and
        // publication, never network reads or file hashing, with cancellation.
        val lock = Any()
        private val writers = mutableMapOf<String, ApkWorker>()
        fun writing(job: String) = synchronized(lock) { job in writers }
        fun interrupt(job: String) = synchronized(lock) { writers[job]?.activeTransfer?.cancel() }

        fun schedule(context: Context, key: String, job: String, replace: Boolean = false) {
            val request = OneTimeWorkRequest.Builder(ApkWorker::class.java)
                .setInputData(Data.Builder().putString("key", key).putString("job", job).build())
                .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
                .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, kotlin.random.Random.nextLong(10, 15), TimeUnit.SECONDS)
                .build()
            val policy = if (replace) ExistingWorkPolicy.REPLACE else ExistingWorkPolicy.KEEP
            WorkManager.getInstance(context).enqueueUniqueWork(job, policy, request)
        }
    }

    @Volatile private var activeTransfer: ApkTransfer? = null
    override fun onStopped() {
        activeTransfer?.cancel()
    }

    override fun doWork(): Result {
        val key = inputData.getString("key") ?: return Result.failure()
        val job = inputData.getString("job") ?: return Result.failure()
        val prefs = applicationContext.getSharedPreferences("core.downloads.v1", Context.MODE_PRIVATE)
        fun current() = prefs.getString("$key.job", null) == job &&
            prefs.getString("$key.state", null) == "downloading"
        val source = synchronized(lock) {
            if (isStopped || !current()) return Result.success()
            // A cancelled WorkSpec may still be unwinding a blocked read.
            if (prefs.getLong("$key.retryAfter", 0L) > System.currentTimeMillis()) return Result.retry()
            if (job in writers) return Result.retry()
            val url = prefs.getString("$key.source", null) ?: return Result.failure()
            writers[job] = this
            url
        }
        var part: File? = null
        var checkpoint = 0L
        var network = false
        var retryAfter = 0L
        try {
            val dir = applicationContext.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS)
            val completed = dir?.let { File(it, "$job.apk") }
            val size = prefs.getLong("$key.size", 0)
            val digest = prefs.getString("$key.digest", null)
            // The installer also requires this pin. Never checkpoint an
            // unidentified legacy payload for a future automatic installation.
            var outcome = if (digest == null || !digest.matches(Regex("sha256:[0-9a-fA-F]{64}"))) {
                Transfer.INVALID
            } else if (dir == null || completed == null) Transfer.RETRY else try {
                val partial = File(dir, "$job.part")
                part = partial
                checkpoint = partial.length()
                // A crash may separate rename and state commit. Re-verify the
                // complete APK too, never promote a same-length file on faith.
                val input = if (!partial.exists() && completed.isFile) completed else partial
                val transfer = ApkTransfer(
                    input, size, digest, prefs.getString("$key.etag", null),
                    saveTag = { tag ->
                        synchronized(lock) {
                            if (current()) prefs.edit().putString("$key.etag", tag).commit()
                        }
                    },
                    stopped = { isStopped || !current() },
                )
                activeTransfer = transfer
                if (isStopped || !current()) return Result.success()
                transfer.run(source).also { network = transfer.interruptedNetwork; retryAfter = transfer.retryAfter }
            } catch (_: IOException) {
                Transfer.RETRY
            } catch (_: SecurityException) {
                Transfer.INVALID
            }
            synchronized(lock) {
                if (!current() || isStopped) return Result.success()
                val edit = prefs.edit()
                if (outcome == Transfer.COMPLETE) {
                    val file = part
                    if (file != null && completed != null && (!file.exists() || file.renameTo(completed)) &&
                        completed.isFile && completed.length() == size) {
                        edit.putString("$key.state", "ready").remove("$key.source")
                    } else outcome = Transfer.RETRY
                }
                when (outcome) {
                    Transfer.COMPLETE -> Unit
                    Transfer.INVALID -> edit.putString("$key.state", "failed").remove("$key.source")
                    Transfer.RETRY, Transfer.REFRESH -> {
                        // Count signed-link renewals as well as WorkManager
                        // retries. A new WorkSpec otherwise resets the budget.
                        val failures = ApkRecovery.failedAttempts(prefs.getInt("$key.failures", 0), (part?.length() ?: 0L) > checkpoint)
                        edit.putInt("$key.failures", failures).putBoolean("$key.retryNetwork", network)
                            .putLong("$key.retryAfter", retryAfter)
                        when {
                            !network && failures >= ApkRecovery.MAX_FAILURES -> edit.putString("$key.state", "paused")
                            outcome == Transfer.REFRESH && prefs.contains("$key.api") ->
                                edit.putString("$key.state", "refresh")
                            else -> {
                                edit.commit()
                                return Result.retry()
                            }
                        }
                    }
                }
                edit.commit()
                return Result.success()
            }
        } finally {
            activeTransfer = null
            synchronized(lock) {
                writers.remove(job)
                if (prefs.getString("$key.job", null) != job) part?.delete()
            }
        }
    }
}

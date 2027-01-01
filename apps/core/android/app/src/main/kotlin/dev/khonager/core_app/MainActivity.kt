package dev.khonager.core_app

import android.Manifest
import android.app.DownloadManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Environment
import android.os.SystemClock
import android.provider.Settings
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.net.URL
import java.security.MessageDigest
import java.util.UUID
import kotlin.concurrent.thread
import androidx.work.WorkInfo
import androidx.work.WorkManager

class MainActivity : FlutterActivity() {
    private val prefs by lazy { getSharedPreferences("core.downloads.v1", Context.MODE_PRIVATE) }
    private val manager by lazy { getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager }
    private val observations = mutableMapOf<String, ApkRecovery>()
    private var permissionResult: MethodChannel.Result? = null

    private val sessions by lazy { Sessions(this) }

    // This only permits receiving Wi-Fi discovery packets while Devices is open.
    // It never starts sharing or keeps the CPU awake.
    private var coreResumed = false
    private var discoveryLock: WifiManager.MulticastLock? = null

    private fun lanMulticast(enabled: Boolean): Boolean {
        if (!enabled || !coreResumed) {
            val lock = discoveryLock
            if (lock?.isHeld == true) lock.release()
            discoveryLock = null
            return !enabled
        }
        if (discoveryLock?.isHeld == true) return true
        val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            ?: return false
        val lock = wifi.createMulticastLock("Core:Devices")
        lock.setReferenceCounted(false)
        lock.acquire()
        discoveryLock = lock
        return lock.isHeld
    }

    override fun onResume() {
        super.onResume()
        coreResumed = true
        sessions.resume(this)
    }
    override fun onPause() {
        coreResumed = false
        runCatching { lanMulticast(false) }
        if (Sessions.foreground.get() === this) Sessions.foreground.clear()
        super.onPause()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.khonager.core/device")
            .setMethodCallHandler { call, result ->
                try {
                    val id = call.argument<String>("id") ?: ""
                    val pkg = call.argument<String>("package")
                    when (call.method) {
                        "lanMulticast" -> result.success(lanMulticast(call.argument<Boolean>("enabled") == true))
                        "androidApi" -> result.success(Build.VERSION.SDK_INT)
                        "supportedAbis" -> result.success(Build.SUPPORTED_ABIS.toList())
                        "installedDigest" -> {
                            val expected = call.argument<String>("identity")
                            require(!pkg.isNullOrBlank() && expected != null)
                            thread(name = "core-installed-apk") {
                                val digest = runCatching { installedDigest(pkg, expected) }.getOrNull()
                                runOnUiThread { result.success(digest) }
                            }
                        }
                        "status" -> result.success(status(id, pkg))
                        "resumeDownload" -> {
                            val job = call.argument<String>("job")!!
                            synchronized(ApkWorker.lock) {
                                if (prefs.getString("$id.job", null) == job &&
                                    prefs.getString("$id.state", null) in listOf("paused", "downloading") &&
                                    !ApkWorker.writing(job)) {
                                    observations.remove(job)
                                    prefs.edit().putString("$id.state", "downloading")
                                        .remove("$id.failures").apply()
                                    ApkWorker.schedule(this, id, job, replace = true)
                                }
                            }
                            result.success(null)
                        }
                        "download", "renewDownload" -> {
                            val source = call.argument<String>("url")!!
                            require(allowedAsset(URL(source))) { "Only GitHub release APKs can be downloaded." }
                            apkFile(id) // Validate the project key before passing it to a worker.
                            synchronized(ApkWorker.lock) {
                                if (call.method == "download") {
                                    require(!pkg.isNullOrBlank()) { "This project has no configured Android package ID." }
                                    val size = call.argument<Number>("size")?.toLong() ?: 0L
                                    require(size > 0) { "Missing APK size. Refresh releases and try again." }
                                    check(!prefs.getBoolean("$id.installing", false)) { "Finish the current installation first." }
                                    check(prefs.getString("$id.state", null) !in listOf("downloading", "paused", "refresh")) {
                                        "A download is already in progress. Resume or cancel it first."
                                    }
                                    cancel(id)
                                    val job = UUID.randomUUID().toString()
                                    prefs.edit().putString("$id.job", job)
                                        .putString("$id.state", "downloading")
                                        .putString("$id.source", source)
                                        .putString("$id.api", call.argument<String>("api"))
                                        .putLong("$id.size", size)
                                        .putString("$id.digest", call.argument<String>("digest"))
                                        .putString("$id.package", pkg)
                                        .putString("$id.releaseTag", call.argument<String>("releaseTag"))
                                        .apply()
                                    ApkWorker.schedule(this, id, job)
                                    result.success(job)
                                    return@setMethodCallHandler
                                } else {
                                    val job = call.argument<String>("job")!!
                                    if (prefs.getString("$id.job", null) == job &&
                                        prefs.getString("$id.state", null) == "refresh") {
                                        prefs.edit().putString("$id.source", source)
                                            .putString("$id.state", "downloading").apply()
                                        ApkWorker.schedule(this, id, job, replace = true)
                                    }
                                }
                            }
                            result.success(null)
                        }
                        "retireInstalled" -> {
                            // A new job or a package replacement may have overtaken
                            // the off-main-thread installed APK digest check.
                            val job = call.argument<String>("job")
                            val expected = call.argument<String>("identity")
                            val digest = call.argument<String>("digest")
                            val info = if (pkg.isNullOrBlank()) null else runCatching {
                                packageManager.getPackageInfo(pkg, 0)
                            }.getOrNull()
                            val matches = info != null && info.packageName == pkg &&
                                pkg == prefs.getString("$id.package", null) &&
                                job != null && job == prefs.getString("$id.job", null) &&
                                digest != null && digest == prefs.getString("$id.digest", null) &&
                                identity(info) == expected &&
                                versionCode(info) == prefs.getLong("$id.expectedVersion", versionCode(info))
                            if (matches) {
                                sessions.retire(id)
                                cancel(id)
                            }
                            result.success(matches)
                        }
                        "cancel" -> {
                            if (prefs.contains("$id.session")) sessions.fail(id, "Cancellation requested. Check Android for the final status.")
                            else cancel(id)
                            result.success(null)
                        }
                        "install" -> {
                            call.argument<String>("job")?.let {
                                require(it == prefs.getString("$id.job", null) &&
                                    prefs.getString("$id.state", null) == "ready") {
                                    "This download changed. Check the current update first."
                                }
                            }
                            val file = apkFile(id)
                            require(file.exists()) { "Download the APK again before installing." }
                            val info = packageManager.getPackageArchiveInfo(file.path, 0)
                                ?: throw IllegalStateException("This download is not a valid APK.")
                            require(info.packageName == prefs.getString("$id.package", null)) {
                                "This APK has a different package ID. Update the catalog before installing it."
                            }
                            val signingFlags = if (Build.VERSION.SDK_INT >= 28) {
                                PackageManager.GET_SIGNING_CERTIFICATES
                            } else {
                                @Suppress("DEPRECATION")
                                PackageManager.GET_SIGNATURES
                            }
                            val downloaded = packageManager.getPackageArchiveInfo(file.path, signingFlags)
                                ?: throw IllegalStateException("This download is not a valid APK.")
                            val current = try {
                                packageManager.getPackageInfo(info.packageName, signingFlags)
                            } catch (_: PackageManager.NameNotFoundException) {
                                null
                            }
                            val newCertificates = signingCertificates(downloaded)
                            require(newCertificates.isNotEmpty()) { "APK signing certificate unavailable." }
                            if (current != null) {
                                if (versionCode(downloaded) < versionCode(current)) {
                                    result.error(
                                        "downgrade",
                                        "Uninstall the current version before installing this older version.",
                                        current.packageName == packageName
                                    )
                                    return@setMethodCallHandler
                                }
                                val existingCertificates = signingCertificates(current)
                                if (!InstallPolicy.compatible(existingCertificates, newCertificates)) {
                                    result.error("signing", "Android cannot update this app because the installed copy uses a different signing key.", null)
                                    return@setMethodCallHandler
                                }
                            }
                            if (Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()) {
                                startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")))
                                result.error("permission", "Allow Core to install apps, then tap Install downloaded APK again.", null)
                            } else {
                                sessions.start(id, file, info.packageName, versionCode(downloaded))
                                result.success(null)
                            }
                        }
                        "uninstall" -> {
                            require(!pkg.isNullOrBlank())
                            startActivity(Intent(Intent.ACTION_DELETE, Uri.parse("package:$pkg")))
                            result.success(null)
                        }
                        "launchApp" -> {
                            require(!pkg.isNullOrBlank()) { "This project has no configured Android package ID." }
                            val intent = packageManager.getLaunchIntentForPackage(pkg)
                                ?: throw IllegalStateException("This app cannot be opened from Core.")
                            startActivity(intent)
                            result.success(null)
                        }
                        "notifications" -> {
                            val notifications = getSystemService(NotificationManager::class.java)
                            if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                                if (permissionResult != null) result.error("busy", "A permission request is already open.", null)
                                else { permissionResult = result; requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 83) }
                            } else result.success(Build.VERSION.SDK_INT < 24 || notifications.areNotificationsEnabled())
                        }
                        "notify" -> {
                            val notifications = getSystemService(NotificationManager::class.java)
                            if (Build.VERSION.SDK_INT >= 26) notifications.createNotificationChannel(
                                NotificationChannel("updates", "Project updates", NotificationManager.IMPORTANCE_DEFAULT))
                            val intent = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
                            notifications.notify(id.hashCode(), NotificationCompat.Builder(this, "updates")
                                .setSmallIcon(R.drawable.ic_notification)
                                .setContentTitle(call.argument<String>("title"))
                                .setContentText(call.argument<String>("body"))
                                .setContentIntent(intent).setAutoCancel(true).build())
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) { result.error("device", e.message ?: "Android could not complete this action.", null) }
            }
    }
    private fun apkFile(id: String): File {
        require(id.matches(Regex("[a-zA-Z0-9._-]+")))
        val name = prefs.getString("$id.job", null) ?: id
        return File(getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS), "$name.apk")
    }
    @Suppress("DEPRECATION")
    private fun versionCode(info: PackageInfo): Long =
        if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else info.versionCode.toLong()

    private fun signingCertificates(info: PackageInfo): Set<String> {
        val signatures = if (Build.VERSION.SDK_INT >= 28) {
            val signingInfo = info.signingInfo ?: return emptySet()
            if (signingInfo.hasMultipleSigners()) signingInfo.apkContentsSigners
            else signingInfo.signingCertificateHistory
        } else {
            @Suppress("DEPRECATION")
            info.signatures
        }
        return signatures?.map { it.toCharsString() }?.toSet() ?: emptySet()
    }
    private fun cancel(id: String) = synchronized(ApkWorker.lock) {
        prefs.getString("$id.job", null)?.let { job ->
            observations.remove(job)
            ApkWorker.interrupt(job)
            WorkManager.getInstance(this).cancelUniqueWork(job)
            File(apkFile(id).parentFile, "$job.part").delete()
        }
        val downloadId = prefs.getLong("$id.download", -1)
        if (downloadId != -1L) manager.remove(downloadId)
        apkFile(id).delete()
        val editor = prefs.edit().remove("$id.confirmed").remove("$id.installError").remove("$id.job").remove("$id.state").remove("$id.source")
            .remove("$id.api").remove("$id.size").remove("$id.digest").remove("$id.etag").remove("$id.failures").remove("$id.retryNetwork").remove("$id.retryAfter")
            .remove("$id.download").remove("$id.package")
            .remove("$id.installing").remove("$id.installedAt").remove("$id.releaseTag")
            .remove("$id.session").remove("$id.step").remove("$id.started").remove("$id.expectedVersion")
        if (prefs.getString("active.install", null) == id) editor.remove("active.install")
        editor.apply()
    }
    // Only invalidate cached work with this identity. Source attribution
    // always requires an exact digest of the installed base APK.
    private fun identity(info: PackageInfo): String =
        "${info.packageName}:${versionCode(info)}:${info.lastUpdateTime}:${info.applicationInfo?.sourceDir}"

    private fun installedDigest(pkg: String, expected: String): String? {
        val info = packageManager.getPackageInfo(pkg, 0)
        if (identity(info) != expected || !info.splitNames.isNullOrEmpty()) return null
        val file = File(info.applicationInfo?.sourceDir ?: return null)
        val hash = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buffer = ByteArray(64 * 1024)
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                hash.update(buffer, 0, count)
            }
        }
        if (identity(packageManager.getPackageInfo(pkg, 0)) != expected) return null
        return "sha256:" + hash.digest().joinToString("") { "%02x".format(it) }
    }

    // Match the validated-network constraint used by Android WorkManager.
    private fun online(): Boolean {
        val network = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val capabilities = network.getNetworkCapabilities(network.activeNetwork) ?: return false
        return capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
            capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
    }

    // Check the persistent queue off the UI thread. An in-memory "scheduled"
    // flag cannot tell us about missing or finished jobs after a process death.
    private fun reconcile(id: String, job: String, observation: ApkRecovery, stalled: Boolean) {
        val manager = WorkManager.getInstance(applicationContext)
        val query = manager.getWorkInfosForUniqueWork(job)
        query.addListener({
            val infos = runCatching { query.get() }.getOrNull() ?: return@addListener
            val pending = infos.filterNot { it.state.isFinished }
            // Older releases could leave hours of accumulated WorkManager
            // backoff. Only supersede a stale, queued job with no writer.
            val replace = stalled && pending.singleOrNull()?.state == WorkInfo.State.ENQUEUED &&
                prefs.getBoolean("$id.retryNetwork", false)
            if (!replace && pending.isNotEmpty()) return@addListener
            synchronized(ApkWorker.lock) {
                if (observations[job] !== observation || !online() ||
                    prefs.getString("$id.job", null) != job ||
                    prefs.getString("$id.state", null) != "downloading" ||
                    ApkWorker.writing(job)) return@synchronized
                observations.remove(job)
                val failures = prefs.getInt("$id.failures", 0) + 1
                val edit = prefs.edit().putInt("$id.failures", failures)
                if (failures >= ApkRecovery.MAX_FAILURES && !prefs.getBoolean("$id.retryNetwork", false)) {
                    edit.putString("$id.state", "paused").apply()
                } else {
                    edit.apply()
                    ApkWorker.schedule(applicationContext, id, job, replace = replace)
                }
            }
        }, ContextCompat.getMainExecutor(applicationContext))
    }

    private fun status(id: String, pkg: String?): Map<String, Any?> {
        val data = mutableMapOf<String, Any?>("phase" to "none")
        if (!pkg.isNullOrBlank()) try {
            val info = packageManager.getPackageInfo(pkg, 0)
            data["version"] = info.versionName
            data["identity"] = identity(info)
        } catch (_: PackageManager.NameNotFoundException) { }
        sessions.recover(id)
        // A callback can be missing, late or superseded. The library reconciles
        // the exact installed APK before exposing a transfer or retrying it.
        if (prefs.getBoolean("$id.installing", false) && !prefs.contains("$id.session")) {
            // A pre-session build cannot supply a verified PackageInstaller callback.
            prefs.edit().remove("$id.installing").remove("$id.installedAt")
                .putString("$id.installError", "Check the installed version before retrying.").apply()
            if (prefs.getString("active.install", null) == id) prefs.edit().remove("active.install").apply()
        }
        data["installError"] = prefs.getString("$id.installError", null)
        data["installStep"] = prefs.getString("$id.step", null)
        prefs.getString("$id.job", null)?.let { job ->
            if (pkg != null && pkg == prefs.getString("$id.package", null)) {
                data["transferId"] = job
                data["targetDigest"] = prefs.getString("$id.digest", null)
            }
            val state = prefs.getString("$id.state", null)
            val file = apkFile(id)
            val total = prefs.getLong("$id.size", 0)
            data["releaseTag"] = prefs.getString("$id.releaseTag", null)
            data["phase"] = when {
                state == "failed" -> "failed"
                state == "ready" && !file.exists() -> "failed"
                prefs.getBoolean("$id.installing", false) -> "installing"
                state == "ready" -> "ready"
                else -> "downloading"
            }
            val done = File(file.parentFile, "$job.part").length()
            if (total > 0) {
                data["progress"] = if (state == "ready") 1.0 else (done.toDouble() / total).coerceIn(0.0, 1.0)
            }
            data["assetApi"] = prefs.getString("$id.api", null)
            if (data["phase"] == "downloading") {
                val connected = online()
                data["offline"] = !connected
                when (state) {
                    "downloading" -> {
                        val observation = observations.getOrPut(job) { ApkRecovery() }
                        val status = observation.observe(
                            SystemClock.elapsedRealtime(), done, connected, ApkWorker.writing(job),
                            prefs.getInt("$id.failures", 0)
                        )
                        data["recovery"] = status.display
                        if (status.interrupt) ApkWorker.interrupt(job)
                        if (status.checkQueue) reconcile(id, job, observation, status.stalledQueue)
                    }
                    "refresh" -> {
                        data["recovery"] = if (connected) "refresh" else "offline"
                        if (connected) {
                            data["job"] = job
                            data["api"] = prefs.getString("$id.api", null)
                        }
                    }
                    else -> data["recovery"] = "paused"
                }
            } else observations.remove(job)
            return data
        }
        // Keep downloads queued by earlier versions accessible after upgrading.
        val downloadId = prefs.getLong("$id.download", -1)
        if (downloadId == -1L) return data
        data["releaseTag"] = prefs.getString("$id.releaseTag", null)
        manager.query(DownloadManager.Query().setFilterById(downloadId)).use { cursor ->
            if (!cursor.moveToFirst()) { data["phase"] = "failed"; return data }
            val state = cursor.getInt(cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS))
            data["phase"] = when (state) {
                DownloadManager.STATUS_SUCCESSFUL -> if (prefs.getBoolean("$id.installing", false)) "installing" else "ready"
                DownloadManager.STATUS_FAILED -> "failed"
                else -> "downloading"
            }
            val total = cursor.getLong(cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_TOTAL_SIZE_BYTES))
            val done = cursor.getLong(cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR))
            if (total > 0) data["progress"] = (done.toDouble() / total).coerceIn(0.0, 1.0)
        }
        return data
    }
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 83) {
            permissionResult?.success(grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED)
            permissionResult = null
        }
    }
}

package dev.khonager.core_app

import android.app.Activity
import android.app.PendingIntent
import android.content.*
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import java.io.File
import java.lang.ref.WeakReference
import kotlin.concurrent.thread

class InstallReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        Sessions(context).receive(intent)
    }
}

internal class Sessions(context: Context) {
    private val app = context.applicationContext
    private val installer = app.packageManager.packageInstaller
    private val prefs = app.getSharedPreferences("core.downloads.v1", Context.MODE_PRIVATE)
    companion object {
        var foreground = WeakReference<Activity>(null)
        private var worker: Int? = null
        private var prompt: Pair<Int, Intent>? = null
    }

    private fun active(id: String, session: Int) = InstallPolicy.current(
        prefs.getString("active.install", null), id, prefs.getInt("$id.session", -1), session
    )

    fun start(id: String, file: File, pkg: String, version: Long) {
        check(!prefs.contains("active.install") && worker == null) { "An installation is already in progress." }
        val digest = prefs.getString("$id.digest", null)
        val size = prefs.getLong("$id.size", 0)
        require(digest != null && size > 0 && size == file.length() && prefs.getString("$id.state", null) == "ready") {
            "Download a release with a verified SHA-256 before installing."
        }
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL).apply {
            setAppPackageName(pkg)
            setSize(size)
            if (Build.VERSION.SDK_INT >= 31) setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_REQUIRED)
        }
        val sid = installer.createSession(params)
        if (!prefs.edit().putString("active.install", id).putInt("$id.session", sid)
                .putBoolean("$id.installing", true).putString("$id.step", "writing")
                .putLong("$id.started", System.currentTimeMillis()).putLong("$id.expectedVersion", version)
                .remove("$id.installError").commit()) {
            runCatching { installer.abandonSession(sid) }
            error("Cannot save installation state.")
        }
        worker = sid
        thread(name = "core-package-session") {
            try {
                installer.openSession(sid).use { session ->
                    session.openWrite("base.apk", 0, size).use { out ->
                        file.inputStream().use { input ->
                            InstallPolicy.copy(input, out, size, digest) { active(id, sid) }
                        }
                        session.fsync(out)
                    }
                    val receiver = Intent(app, InstallReceiver::class.java)
                        .setData(Uri.parse("core-install://session/$sid"))
                    val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                        (if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0)
                    val callback = PendingIntent.getBroadcast(app, sid, receiver, flags)
                    synchronized(Sessions::class.java) {
                        check(active(id, sid))
                        check(prefs.edit().putString("$id.step", "committed").commit())
                        session.commit(callback.intentSender)
                    }
                }
            } catch (_: Exception) {
                synchronized(Sessions::class.java) {
                    if (active(id, sid)) fail(id, "Could not verify or submit the APK. Download it again.")
                }
            } finally {
                synchronized(Sessions::class.java) { if (worker == sid) worker = null }
            }
        }
    }

    private fun finish(id: String, error: String?) {
        prompt = null
        prefs.edit().remove("active.install").remove("$id.session").remove("$id.step")
            .remove("$id.started").remove("$id.expectedVersion").remove("$id.installing")
            .putString("$id.installError", error).putBoolean("$id.confirmed", error == null).commit()
    }

    fun fail(id: String, message: String) = synchronized(Sessions::class.java) {
        val sid = prefs.getInt("$id.session", -1)
        if (active(id, sid)) {
            finish(id, message)
            runCatching { installer.abandonSession(sid) }
        }
        Unit
    }

    // Called only after the installed signed APK matched this exact download.
    // Invalidate the session before releasing it so late callbacks are inert.
    fun retire(id: String) = synchronized(Sessions::class.java) {
        val sid = prefs.getInt("$id.session", -1)
        if (active(id, sid)) {
            finish(id, null)
            runCatching { installer.abandonSession(sid) }
        }
        Unit
    }

    fun resume(activity: Activity) {
        foreground = WeakReference(activity)
        val id = prefs.getString("active.install", null) ?: return
        val (sid, request) = prompt ?: return
        if (!active(id, sid)) return
        prompt = null
        prefs.edit().putString("$id.step", "confirming").apply()
        try {
            activity.startActivity(request)
        } catch (_: Exception) {
            fail(id, "Android confirmation could not open. Retry installation.")
        }
    }

    @Suppress("DEPRECATION")
    fun receive(intent: Intent) {
        val id = prefs.getString("active.install", null) ?: return
        val sid = intent.getIntExtra(PackageInstaller.EXTRA_SESSION_ID, -1)
        if (!active(id, sid) || intent.dataString != "core-install://session/$sid") return
        when (intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                if (prefs.getString("$id.step", null) != "committed") return
                val request = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
                    ?: return fail(id, "Missing Android confirmation. Retry installation.")
                val handler = request.resolveActivityInfo(app.packageManager, PackageManager.MATCH_DEFAULT_ONLY)
                if (handler == null || (handler.applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_SYSTEM) == 0) {
                    return fail(id, "Android could not verify its confirmation screen.")
                }
                request.component = ComponentName(handler.packageName, handler.name)
                prompt = sid to request
                prefs.edit().putString("$id.step", "waiting").apply()
                foreground.get()?.let { resume(it) }
            }
            PackageInstaller.STATUS_SUCCESS -> {
                val pkg = prefs.getString("$id.package", null) ?: return fail(id, "Missing package identity.")
                val info = runCatching { app.packageManager.getPackageInfo(pkg, 0) }.getOrNull()
                val version = if (Build.VERSION.SDK_INT >= 28) info?.longVersionCode else info?.versionCode?.toLong()
                if (InstallPolicy.verified(true, pkg, info?.packageName, prefs.getLong("$id.expectedVersion", -1), version)) {
                    finish(id, null)
                } else fail(id, "Android finished but the installed version could not be verified.")
            }
            PackageInstaller.STATUS_FAILURE_ABORTED -> fail(id, "Installation cancelled.")
            PackageInstaller.STATUS_FAILURE_CONFLICT -> fail(id, "Android reported a package or signing conflict.")
            PackageInstaller.STATUS_FAILURE_STORAGE -> fail(id, "Android needs more space to install this APK.")
            PackageInstaller.STATUS_FAILURE_INCOMPATIBLE -> fail(id, "This APK is incompatible with this device.")
            else -> fail(id, "Android did not install the APK. Check permissions and retry.")
        }
    }

    fun recover(id: String) {
        val sid = prefs.getInt("$id.session", -1)
        if (!active(id, sid)) return
        val step = prefs.getString("$id.step", null)
        val age = System.currentTimeMillis() - prefs.getLong("$id.started", 0)
        if (InstallPolicy.interrupted(step == "writing", worker == sid, installer.getSessionInfo(sid) != null,
                step == "waiting", prompt?.first == sid, age)) {
            fail(id, "Installation interrupted or unconfirmed. Check the installed version before retrying.")
        }
    }
}

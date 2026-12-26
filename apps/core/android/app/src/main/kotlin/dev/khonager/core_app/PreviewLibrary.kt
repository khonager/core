package dev.khonager.core_app

import android.app.Activity
import android.app.AlertDialog
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.widget.Toast
import androidx.core.content.FileProvider
import org.json.JSONObject
import java.io.File
import java.security.MessageDigest
import kotlin.concurrent.thread

/** User-selected, private files only. No catalog data is taken from the ZIP. */
@Suppress("DEPRECATION")
class PreviewLibrary(private val host: Activity) {
    private val catalog by lazy {
        JSONObject(host.assets.open("previews.json").bufferedReader().use { it.readText() })
    }
    private val pack get() = File(host.noBackupFilesDir, "previews.zip")
    private val pm get() = host.packageManager
    private val flags = if (Build.VERSION.SDK_INT >= 28)
        PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES
    private var busy = false

    private fun toast(message: String) = Toast.makeText(host, message, Toast.LENGTH_LONG).show()
    private fun version(info: PackageInfo) =
        if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else info.versionCode.toLong()

    private fun signer(info: PackageInfo): String? {
        val cert = if (Build.VERSION.SDK_INT >= 28) info.signingInfo?.apkContentsSigners
            else info.signatures
        val bytes = cert?.singleOrNull()?.toByteArray() ?: return null
        return PreviewPack.hex(MessageDigest.getInstance("SHA-256").digest(bytes))
    }

    private fun status(app: JSONObject): String? {
        if (Build.VERSION.SDK_INT < app.getInt("minSdk")) return "Requires API " + app.getInt("minSdk")
        val abis = app.getJSONArray("abis")
        if (abis.length() > 0 && (0 until abis.length()).none { abis.getString(it) in Build.SUPPORTED_ABIS })
            return "Unsupported processor"
        val current = try { pm.getPackageInfo(app.getString("package"), flags) }
            catch (_: PackageManager.NameNotFoundException) { return null }
        return when {
            signer(current) != app.getString("signer") -> "Different signing key · update blocked"
            version(current) > app.getLong("code") -> "Newer version installed"
            version(current) == app.getLong("code") -> "Installed"
            else -> null
        }
    }

    fun show() {
        if (busy) return toast("Verifying files…")
        if (pack.length() != catalog.getLong("size")) {
            AlertDialog.Builder(host).setTitle("Private previews")
                .setMessage("Choose Core-Private-Previews-1.zip from Downloads. Core verifies the pack and keeps it on this device. Choose each app to install separately.")
                .setPositiveButton("Choose ZIP") { _, _ -> pick() }
                .setNegativeButton("Cancel", null).show()
            return
        }
        val apps = catalog.getJSONArray("apps")
        val entries = List(apps.length()) { apps.getJSONObject(it) }
        val labels = entries.map { app ->
            app.getString("name") + " " + app.getString("version") + "\n" + (status(app) ?: "Install or update")
        }
        AlertDialog.Builder(host).setTitle("Private previews")
            .setItems(labels.toTypedArray()) { _, index ->
                val app = entries[index]
                val reason = status(app)
                if (reason != null) toast(reason) else install(app)
            }.setNegativeButton("Close", null)
            .setNeutralButton("Choose ZIP") { _, _ -> pick() }.show()
    }

    private fun pick() {
        try {
            host.startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE).setType("application/zip"), 84)
        } catch (_: Exception) { toast("No document picker available.") }
    }

    private fun verify(work: () -> Unit, done: () -> Unit) {
        if (busy) return
        busy = true
        toast("Verifying files…")
        thread(name = "core-private-preview") {
            val success = runCatching { work() }.isSuccess
            host.runOnUiThread {
                busy = false
                if (!host.isFinishing && !host.isDestroyed) {
                    if (!success) toast("Could not verify the file. Check the ZIP version and free space.")
                    else try { done() } catch (_: Exception) { toast("Android could not open the installer.") }
                }
            }
        }
    }

    fun importPack(uri: Uri) {
        if (uri.scheme != "content") return
        verify({
            PreviewPack.copy(requireNotNull(host.contentResolver.openInputStream(uri)), pack,
                catalog.getLong("size"), catalog.getString("sha256"))
        }, ::show)
    }

    private fun install(app: JSONObject) {
        if (Build.VERSION.SDK_INT >= 26 && !pm.canRequestPackageInstalls()) {
            toast("Allow Core to install apps, then choose the preview again.")
            try { host.startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:" + host.packageName))) }
            catch (_: Exception) { toast("Open Android settings to allow installs from Core.") }
            return
        }
        val dir = File(host.cacheDir, "verified-previews")
        val apk = File(dir, app.getString("sha256") + ".apk")
        verify({
            check(dir.isDirectory || dir.mkdirs())
            PreviewPack.extract(pack, app.getString("file"), apk, app.getLong("size"), app.getString("sha256"))
            val info = requireNotNull(pm.getPackageArchiveInfo(apk.path, flags))
            check(info.packageName == app.getString("package") && version(info) == app.getLong("code")
                && signer(info) == app.getString("signer"))
        }, {
            val reason = status(app)
            if (reason != null) toast(reason) else {
                val uri = FileProvider.getUriForFile(host, host.packageName + ".downloads", apk)
                host.startActivity(Intent(Intent.ACTION_INSTALL_PACKAGE).setData(uri)
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
            }
        })
    }
}

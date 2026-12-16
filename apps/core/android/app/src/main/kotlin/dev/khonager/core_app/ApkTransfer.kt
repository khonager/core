package dev.khonager.core_app

import java.io.File
import java.io.IOException
import java.io.RandomAccessFile
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest

internal fun allowedAsset(url: URL): Boolean =
    url.protocol == "https" && url.userInfo == null && url.port in listOf(-1, 443) &&
        ((url.host == "github.com" && url.path.contains("/releases/download/")) ||
            url.host == "release-assets.githubusercontent.com" || url.host == "objects.githubusercontent.com")

internal enum class Transfer { COMPLETE, RETRY, REFRESH, INVALID }

// Only the final, verified file can be handed to the installer. A broken read
// leaves the on-disk length as the checkpoint, including the last short read.
internal class ApkTransfer(
    private val file: File,
    private val size: Long,
    private val digest: String?,
    private val etag: String?,
    private val saveTag: (String) -> Unit,
    private val stopped: () -> Boolean,
    private val connect: (URL) -> HttpURLConnection = { it.openConnection() as HttpURLConnection },
) {
    fun run(source: String): Transfer {
        val offset = file.length()
        if (offset > size) return Transfer.INVALID
        if (offset == size) return verify()
        if (offset > 0 && digest == null && etag == null) return Transfer.INVALID
        var url = URL(source)
        repeat(5) {
            if (!allowedAsset(url)) return Transfer.INVALID
            val http = connect(url)
            try {
                http.instanceFollowRedirects = false
                http.useCaches = false
                http.connectTimeout = 20000
                http.readTimeout = 30000
                http.setRequestProperty("Accept-Encoding", "identity")
                if (offset > 0) {
                    http.setRequestProperty("Range", "bytes=$offset-")
                    if (etag != null) http.setRequestProperty("If-Range", etag)
                }
                when (http.responseCode) {
                    301, 302, 303, 307, 308 -> {
                        url = URL(url, http.getHeaderField("Location") ?: return Transfer.INVALID)
                        return@repeat
                    }
                    401, 403, 404, 410, 618 -> return when {
                        URL(source).host != "github.com" -> Transfer.REFRESH
                        url.host != "github.com" || http.responseCode == 403 -> Transfer.RETRY
                        else -> Transfer.INVALID
                    }
                    408, 429, in 500..599 -> return Transfer.RETRY
                    200 -> if (offset != 0L) return Transfer.INVALID
                    206 -> {
                        val range = http.getHeaderField("Content-Range") ?: return Transfer.INVALID
                        if (range != "bytes $offset-${size - 1}/$size") return Transfer.INVALID
                    }
                    else -> return Transfer.INVALID
                }
                val length = http.getHeaderField("Content-Length")?.toLongOrNull()
                if (length != null && length != size - offset) return Transfer.INVALID
                val tag = http.getHeaderField("ETag")?.takeIf { it.startsWith('"') && it.endsWith('"') }
                if (etag != null && tag != etag) return Transfer.INVALID
                if (offset == 0L && tag != null) saveTag(tag)
                http.inputStream.use { input ->
                    RandomAccessFile(file, "rw").use { output ->
                        if (output.length() != offset) return Transfer.RETRY
                        output.seek(offset)
                        val buffer = ByteArray(32768)
                        while (output.filePointer < size && !stopped()) {
                            val count = input.read(buffer)
                            if (count < 0 || stopped()) return Transfer.RETRY
                            if (count > size - output.filePointer) return Transfer.INVALID
                            try {
                                output.write(buffer, 0, count)
                            } catch (_: IOException) {
                                return Transfer.INVALID
                            }
                        }
                    }
                }
                return if (stopped()) Transfer.RETRY else verify()
            } finally {
                http.disconnect()
            }
        }
        return Transfer.INVALID
    }

    private fun verify(): Transfer {
        if (file.length() != size) return Transfer.RETRY
        if (digest != null) {
            val hash = MessageDigest.getInstance("SHA-256")
            file.inputStream().use { input ->
                val buffer = ByteArray(65536)
                while (true) {
                    val count = input.read(buffer)
                    if (count < 0) break
                    hash.update(buffer, 0, count)
                }
            }
            val actual = hash.digest().joinToString("") { "%02x".format(it) }
            if (!digest.equals("sha256:$actual", ignoreCase = true)) return Transfer.INVALID
        }
        return Transfer.COMPLETE
    }
}

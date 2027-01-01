package dev.khonager.core_app

import java.io.File
import java.io.IOException
import java.io.RandomAccessFile
import java.net.HttpURLConnection
import java.net.MalformedURLException
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference
import kotlin.concurrent.thread

internal fun allowedAsset(url: URL): Boolean =
    url.protocol == "https" && url.userInfo == null && url.port in listOf(-1, 443) &&
        ((url.host == "github.com" && url.path.contains("/releases/download/")) ||
            url.host == "release-assets.githubusercontent.com" || url.host == "objects.githubusercontent.com")

internal enum class Transfer { COMPLETE, RETRY, REFRESH, INVALID }

// Never forward a weak, malformed or arbitrarily large value in If-Range.
private fun strongTag(tag: String?): String? = tag?.takeIf {
    it.length in 2..1024 && it.first() == '"' && it.last() == '"' &&
        it.substring(1, it.lastIndex).all { c -> c == '!' || c in '#'..'~' }
}

// Only the final, verified file can be handed to the installer. A broken read
// leaves the on-disk length as the checkpoint, including the last short read.
internal class ApkTransfer(
    private val file: File,
    private val size: Long,
    private val digest: String?,
    private val etag: String?,
    private val saveTag: (String?) -> Unit,
    private val stopped: () -> Boolean,
    private val readTimeoutMs: Int = 8_000,
    private val connect: (URL) -> HttpURLConnection = { it.openConnection() as HttpURLConnection },
) {
    private val cancelled = AtomicBoolean()
    private val active = AtomicReference<HttpURLConnection?>()

    // disconnect() can itself block behind a socket read. Never wait for it
    // on WorkManager's stop callback, or allow late bytes to be published.
    fun cancel() {
        if (!cancelled.compareAndSet(false, true)) return
        val http = active.getAndSet(null) ?: return
        thread(isDaemon = true, name = "core-apk-disconnect") {
            runCatching { http.disconnect() }
        }
    }

    private fun interrupted() = cancelled.get() || stopped()

    var retryAfter = 0L
        private set
    var interruptedNetwork = false
        private set

    private fun interruptedRead(): Transfer {
        interruptedNetwork = true
        return Transfer.RETRY
    }

    fun run(source: String): Transfer = try {
        download(URL(source))
    } catch (_: MalformedURLException) {
        Transfer.INVALID
    } catch (e: IOException) {
        if (e is javax.net.ssl.SSLException || e is java.net.ProtocolException) Transfer.INVALID
        else if (e is java.net.SocketException || e is java.net.SocketTimeoutException ||
            e is java.net.UnknownHostException || e is java.io.EOFException || e is java.net.NoRouteToHostException) interruptedRead()
        else Transfer.RETRY
    }

    private fun download(source: URL): Transfer {
        if (interrupted()) return Transfer.RETRY
        if (!allowedAsset(source) || size <= 0) return Transfer.INVALID
        val checkpoint = file.length()
        if (checkpoint > size) return Transfer.INVALID
        if (checkpoint == size) return verify()
        val previous = strongTag(etag)
        // Without a strong validator, a partial file is never a resume base.
        var resume = checkpoint > 0 && previous != null
        var url = source
        var redirects = 0
        while (true) {
            if (interrupted()) return Transfer.RETRY
            if (!allowedAsset(url)) return Transfer.INVALID
            val http = connect(url)
            active.set(http)
            try {
                if (interrupted()) return Transfer.RETRY
                http.instanceFollowRedirects = false
                http.useCaches = false
                http.connectTimeout = 10_000
                http.readTimeout = readTimeoutMs
                http.setRequestProperty("Accept-Encoding", "identity")
                if (resume) {
                    http.setRequestProperty("Range", "bytes=$checkpoint-")
                    http.setRequestProperty("If-Range", previous)
                }
                val code = http.responseCode
                if (interrupted()) return Transfer.RETRY
                if (code == 429 || code == 503 || code == 403) {
                    val now = System.currentTimeMillis()
                    val delay = http.getHeaderField("Retry-After")?.trim()
                    if (delay != null || code == 429) {
                        val seconds = delay?.toLongOrNull()
                        retryAfter = if (seconds != null) {
                            if (seconds !in 0L..86400L) return Transfer.INVALID
                            now + seconds * 1000
                        } else http.getHeaderFieldDate("Retry-After", now + 60_000L)
                        if (retryAfter > now + 86_400_000L) return Transfer.INVALID
                        return Transfer.RETRY
                    }
                }
                when (code) {
                    301, 302, 303, 307, 308 -> {
                        if (++redirects > 4) return Transfer.INVALID
                        url = URL(url, http.getHeaderField("Location") ?: return Transfer.INVALID)
                        continue
                    }
                    // A public retry follows the original GitHub URL again.
                    // A direct signed URL needs renewal through the app's API.
                    401, 403, 404, 410, 618 -> return when {
                        source.host != "github.com" -> Transfer.REFRESH
                        url.host != "github.com" || code == 403 -> Transfer.RETRY
                        else -> Transfer.INVALID
                    }
                    408, 429, in 500..599 -> return Transfer.RETRY
                    416 -> {
                        if (!resume) return Transfer.INVALID
                        resume = false
                        continue
                    }
                    200 -> if (http.getHeaderField("Content-Range") != null) return Transfer.INVALID
                    206 -> {
                        val range = http.getHeaderField("Content-Range")
                        if (!resume || range != "bytes $checkpoint-${size - 1}/$size") return Transfer.INVALID
                    }
                    else -> return Transfer.INVALID
                }
                val offset = if (code == 206) checkpoint else 0L
                val length = http.getHeaderField("Content-Length")
                if (length != null && length.toLongOrNull() != size - offset) return Transfer.INVALID
                val encoding = http.getHeaderField("Content-Encoding")
                if (encoding != null && !encoding.equals("identity", ignoreCase = true)) return Transfer.INVALID
                val tag = strongTag(http.getHeaderField("ETag"))
                if (offset > 0 && tag != previous) return Transfer.INVALID
                // A server ignoring Range can send a full replacement. If no
                // digest pins that older asset, its known identity must match.
                if (checkpoint > 0 && digest == null && previous != null && tag != previous) {
                    return Transfer.INVALID
                }
                return receive(http, checkpoint, offset, tag, length != null)
            } finally {
                if (active.compareAndSet(http, null)) http.disconnect()
            }
        }
    }

    private fun receive(
        http: HttpURLConnection, checkpoint: Long, offset: Long, tag: String?, knownLength: Boolean,
    ): Transfer {
        http.inputStream.use { input ->
            RandomAccessFile(file, "rw").use { output ->
                if (interrupted() || output.length() != checkpoint) return Transfer.RETRY
                if (offset == 0L) {
                    // Do not destroy a checkpoint on redirects, expiry or bad
                    // headers. Truncate before binding the new validator.
                    output.setLength(0)
                    saveTag(tag)
                }
                output.seek(offset)
                val buffer = ByteArray(32768)
                while (output.filePointer < size) {
                    if (interrupted()) return Transfer.RETRY
                    val count = input.read(buffer)
                    if (interrupted()) return Transfer.RETRY
                    if (count <= 0) return interruptedRead()
                    val remaining = size - output.filePointer
                    if (count > remaining) return Transfer.INVALID
                    // With chunked framing, require EOF before committing the
                    // last block so a retry can't mistake overflow for success.
                    if (!knownLength && count.toLong() == remaining && input.read() != -1) {
                        return Transfer.INVALID
                    }
                    if (interrupted()) return Transfer.RETRY
                    try {
                        output.write(buffer, 0, count)
                    } catch (_: IOException) {
                        return Transfer.INVALID
                    }
                }
            }
        }
        return verify()
    }

    private fun verify(): Transfer {
        if (interrupted() || file.length() != size) return Transfer.RETRY
        if (digest != null) {
            val hash = MessageDigest.getInstance("SHA-256")
            file.inputStream().use { input ->
                val buffer = ByteArray(65536)
                while (true) {
                    if (interrupted()) return Transfer.RETRY
                    val count = input.read(buffer)
                    if (count < 0) break
                    hash.update(buffer, 0, count)
                }
            }
            val actual = hash.digest().joinToString("") { "%02x".format(it) }
            if (!digest.equals("sha256:$actual", ignoreCase = true)) return Transfer.INVALID
        }
        return if (interrupted()) Transfer.RETRY else Transfer.COMPLETE
    }
}

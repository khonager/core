package dev.khonager.core_app

import org.junit.After
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.IOException
import java.io.OutputStream
import java.net.HttpURLConnection
import java.net.InetAddress
import java.net.ServerSocket
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.FutureTask
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

// Real HTTP framing and timeouts. Only the final transport is substituted.
// The production code still checks the original HTTPS URL and every redirect.
class ApkTransferLoopbackTest {
    @get:Rule val folder = TemporaryFolder()
    private val file by lazy { folder.newFile() }
    private val publicUrl = "https://github.com/owner/app/releases/download/v1/app.apk"
    private val asset = "https://release-assets.githubusercontent.com/app.apk"
    private val payload = ByteArray(100_000) { (it * 17).toByte() }
    private val digest = "sha256:" + MessageDigest.getInstance("SHA-256").digest(payload)
        .joinToString("") { "%02x".format(it) }
    private val cut = payload.size * 35 / 100
    private val validator = "\"asset-1\""
    private var tag: String? = null
    private val urls = mutableListOf<String>()
    private val requests = CopyOnWriteArrayList<Map<String, String>>()
    private val server = ServerSocket(0, 4, InetAddress.getByName("127.0.0.1"))
    private val release = CountDownLatch(1)
    private lateinit var handler: Thread
    @Volatile private var failure: Throwable? = null

    private fun serve(reply: OutputStream.(Int) -> Unit) {
        handler = thread(isDaemon = true, name = "apk-test-http") {
            try {
                while (!server.isClosed) {
                    server.accept().use { socket ->
                        socket.soTimeout = 3_000
                        val reader = socket.getInputStream().bufferedReader(Charsets.US_ASCII)
                        reader.readLine() ?: return@use
                        val headers = mutableMapOf<String, String>()
                        while (true) {
                            val line = reader.readLine() ?: return@use
                            if (line.isEmpty()) break
                            headers[line.substringBefore(":").lowercase()] = line.substringAfter(":").trim()
                        }
                        requests.add(headers)
                        socket.getOutputStream().reply(requests.lastIndex)
                    }
                }
            } catch (error: Throwable) {
                if (!server.isClosed || error !is IOException) failure = error
            }
        }
    }

    @After fun close() {
        release.countDown()
        server.close()
        if (::handler.isInitialized) {
            handler.join(3_500)
            assertFalse(handler.isAlive)
        }
        failure?.let { throw AssertionError(it) }
    }

    private fun transfer(timeout: Int = 2_000): ApkTransfer = ApkTransfer(
        file, payload.size.toLong(), digest, tag, { tag = it }, { false }, readTimeoutMs = timeout,
    ) { approved ->
        urls.add(approved.toString())
        URL("http://127.0.0.1:${server.localPort}/test").openConnection() as HttpURLConnection
    }

    private fun OutputStream.headers(code: Int, length: Int = 0, extra: String = "") {
        val response = "HTTP/1.1 $code Test\r\nConnection: close\r\n" +
            "Content-Length: $length\r\n$extra\r\n"
        write(response.toByteArray(Charsets.US_ASCII))
    }

    private fun OutputStream.prefix() {
        headers(200, payload.size, "ETag: $validator\r\n")
        write(payload, 0, cut)
        flush()
    }

    private fun OutputStream.tail(etag: String = validator, from: Int = cut) {
        val count = payload.size - cut
        headers(206, count, "ETag: $etag\r\nContent-Range: bytes $from-${payload.lastIndex}/${payload.size}\r\n")
        write(payload, cut, count)
    }

    @Test fun rateLimitHasASeparateCooldown() {
        serve { headers(429, extra = "Retry-After: 90\r\n") }
        val start = System.currentTimeMillis()
        val request = transfer()
        assertEquals(Transfer.RETRY, request.run(publicUrl))
        assertFalse(request.interruptedNetwork)
        assertTrue(request.retryAfter >= start + 90000L)
        assertEquals(1, requests.size)
    }

    @Test fun interruptedAt83SurvivesMoreThanFourNetworkFailures() {
        val offset = 83000
        serve { i ->
            if (i == 0) {
                headers(200, payload.size, "ETag: $validator\r\n")
                write(payload, 0, offset)
            } else {
                headers(206, payload.size - offset, "ETag: $validator\r\nContent-Range: bytes $offset-${payload.lastIndex}/${payload.size}\r\n")
                if (i == 6) write(payload, offset, payload.size - offset)
            }
        }
        repeat(6) {
            val worker = transfer()
            assertEquals(Transfer.RETRY, worker.run(publicUrl))
            assertTrue(worker.interruptedNetwork)
            assertEquals(offset.toLong(), file.length())
        }
        assertEquals(Transfer.COMPLETE, transfer().run(publicUrl))
        assertTrue(requests.drop(1).all { it["range"] == "bytes=$offset-" })
        assertArrayEquals(payload, file.readBytes())
    }

    @Test fun interruptedAt35PercentResumesAfterExpiredRedirectFromPublicUrl() {
        serve { i ->
            when (i) {
                0, 2, 4 -> headers(302, extra = "Location: $asset?attempt=$i\r\n")
                1 -> prefix()
                3 -> headers(403)
                5 -> tail()
                else -> error("Unexpected request")
            }
        }
        assertEquals(Transfer.RETRY, transfer().run(publicUrl))
        assertArrayEquals(payload.copyOf(cut), file.readBytes())
        assertEquals(validator, tag)
        assertEquals(Transfer.RETRY, transfer().run(publicUrl))
        assertEquals(cut.toLong(), file.length())
        assertEquals(Transfer.COMPLETE, transfer().run(publicUrl))
        assertArrayEquals(payload, file.readBytes())
        assertEquals(listOf(publicUrl, "$asset?attempt=0", publicUrl, "$asset?attempt=2", publicUrl, "$asset?attempt=4"), urls)
        assertEquals("bytes=$cut-", requests.last()["range"])
        assertEquals(validator, requests.last()["if-range"])
        assertTrue(requests.all { it["authorization"] == null && it["cookie"] == null })
    }

    @Test fun expiredSignedLinkRequestsRefreshAndUnsafeRedirectIsNeverContacted() {
        serve { i ->
            if (i == 0) headers(618)
            else headers(302, extra = "Location: https://other.invalid/asset\r\n")
        }
        assertEquals(Transfer.REFRESH, transfer().run(asset))
        assertEquals(Transfer.INVALID, transfer().run(publicUrl))
        assertEquals(listOf(asset, publicUrl), urls)
        assertEquals(0L, file.length())
    }

    @Test fun readStallTimesOutAndKeepsTheCheckpoint() {
        serve { i ->
            if (i == 0) {
                prefix()
                release.await(5, TimeUnit.SECONDS)
            } else tail()
        }
        val start = System.nanoTime()
        assertEquals(Transfer.RETRY, transfer(timeout = 500).run(asset))
        release.countDown()
        assertTrue(TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - start) < 4_000)
        assertArrayEquals(payload.copyOf(cut), file.readBytes())
        assertEquals(Transfer.COMPLETE, transfer().run(asset))
        assertArrayEquals(payload, file.readBytes())
    }

    @Test fun cancelDoesNotBlockOnReadOrWriteLateBytes() {
        serve {
            prefix()
            release.await(5, TimeUnit.SECONDS)
            try {
                write(payload, cut, payload.size - cut)
            } catch (_: IOException) {
                // A disconnected client may have already closed the socket.
            }
        }
        val job = transfer(timeout = 4_000)
        val worker = FutureTask { job.run(asset) }
        thread(isDaemon = true) { worker.run() }
        val until = System.nanoTime() + TimeUnit.SECONDS.toNanos(3)
        while (file.length() < cut && System.nanoTime() < until) Thread.sleep(5)
        assertEquals(cut.toLong(), file.length())
        val start = System.nanoTime()
        job.cancel()
        job.cancel()
        assertTrue(TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - start) < 1_000)
        release.countDown()
        assertEquals(Transfer.RETRY, worker.get(3, TimeUnit.SECONDS))
        assertArrayEquals(payload.copyOf(cut), file.readBytes())
        assertEquals(Transfer.RETRY, job.run(asset))
        assertEquals(1, requests.size)
    }

    @Test fun wrongRangeAndChangedTagLeaveTheCheckpointUntouched() {
        serve { i ->
            when (i) {
                0 -> prefix()
                1 -> tail(from = cut + 1)
                2 -> tail(etag = "\"changed\"")
            }
        }
        assertEquals(Transfer.RETRY, transfer().run(asset))
        repeat(2) {
            assertEquals(Transfer.INVALID, transfer().run(asset))
            assertArrayEquals(payload.copyOf(cut), file.readBytes())
            assertEquals(validator, tag)
        }
    }

    @Test fun rangeNotSatisfiableRetriesOnceWithoutRangeAndReplacesRatherThanAppends() {
        file.writeBytes(ByteArray(cut))
        tag = validator
        serve { i ->
            if (i == 0) headers(416) else {
                headers(200, payload.size)
                write(payload)
            }
        }
        assertEquals(Transfer.COMPLETE, transfer().run(asset))
        assertArrayEquals(payload, file.readBytes())
        assertEquals(2, requests.size)
        assertEquals("bytes=$cut-", requests.first()["range"])
        assertNull(requests.last()["range"])
        assertNull(requests.last()["if-range"])
        assertNull(tag)
    }
}

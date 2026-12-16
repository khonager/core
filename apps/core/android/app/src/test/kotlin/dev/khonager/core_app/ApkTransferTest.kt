package dev.khonager.core_app

import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.net.HttpURLConnection
import java.net.URL

class ApkTransferTest {
    @get:Rule val folder = TemporaryFolder()
    private val file by lazy { folder.newFile() }
    private val source = "https://release-assets.githubusercontent.com/test"
    private var tag: String? = null
    private val sha = "sha256:bef57ec7f53a6d40beb640a780a639c83bc29ac8a9816f1fc6c5c6dcd93c4721"

    private fun attempt(
        body: String, status: Int = 206, range: String = "bytes ${file.length()}-5/6",
        responseTag: String = "\"v1\"", digest: String? = sha,
    ): Transfer {
        val offset = file.length()
        val previous = tag
        val response = object : HttpURLConnection(URL(source)) {
            override fun disconnect() {}
            override fun connect() {}
            override fun usingProxy() = false
            override fun getResponseCode() = status
            override fun getInputStream() = body.byteInputStream()
            override fun getHeaderField(name: String) = when (name) {
                "ETag" -> responseTag
                "Content-Range" -> range
                else -> null
            }
        }
        val result = ApkTransfer(file, 6, digest, tag, { tag = it }, { false }) { response }.run(source)
        if (offset in 1..5) {
            assertEquals("bytes=$offset-", response.getRequestProperty("Range"))
            assertEquals(previous, response.getRequestProperty("If-Range"))
        }
        return result
    }

    @Test fun survivesRepeatedShortReadsAndExpiredLinks() {
        assertEquals(Transfer.RETRY, attempt("a", 200))
        assertEquals(Transfer.RETRY, attempt("bc"))
        assertEquals(Transfer.REFRESH, attempt("", 403))
        assertEquals(Transfer.RETRY, attempt("", 503))
        assertEquals("abc", file.readText())
        assertEquals(Transfer.COMPLETE, attempt("def"))
        assertEquals("abcdef", file.readText())
        assertEquals(Transfer.COMPLETE, attempt("", 503))
    }

    @Test fun neverAppendsAnUnrelatedResponse() {
        assertEquals(Transfer.RETRY, attempt("abc", 200))
        assertEquals(Transfer.INVALID, attempt("abcdef", 200))
        assertEquals(Transfer.INVALID, attempt("def", range = "bytes 0-5/6"))
        assertEquals(Transfer.INVALID, attempt("def", responseTag = "\"v2\""))
        assertEquals("abc", file.readText())
    }

    @Test fun rejectsBadDigest() {
        assertEquals(Transfer.INVALID, attempt("abcdef", 200, digest = "sha256:wrong"))
    }

    @Test fun olderAssetsCanResumeWithStrongValidator() {
        assertEquals(Transfer.RETRY, attempt("ab", 200, digest = null))
        assertEquals(Transfer.COMPLETE, attempt("cdef", digest = null))
    }
}

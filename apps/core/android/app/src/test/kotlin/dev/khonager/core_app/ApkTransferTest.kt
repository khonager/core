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
        responseTag: String? = "\"v1\"", digest: String? = sha,
        length: String? = null, encoding: String? = null,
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
                "Content-Range" -> if (status == 206) range else null
                "Content-Length" -> length
                "Content-Encoding" -> encoding
                else -> null
            }
        }
        val result = ApkTransfer(file, 6, digest, tag, { tag = it }, { false }) { response }.run(source)
        if (offset in 1..5 && previous == "\"v1\"") {
            assertEquals("bytes=$offset-", response.getRequestProperty("Range"))
            assertEquals(previous, response.getRequestProperty("If-Range"))
        } else {
            assertNull(response.getRequestProperty("Range"))
            assertNull(response.getRequestProperty("If-Range"))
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
        assertEquals(Transfer.INVALID, attempt("abcdef", 200, length = "5"))
        assertEquals(Transfer.INVALID, attempt("def", range = "bytes 0-5/6"))
        assertEquals(Transfer.INVALID, attempt("def", responseTag = "\"v2\""))
        for (badTag in listOf(null, "W/\"v1\"", "\"a\", \"b\"", "\"a\r\nb\"")) {
            assertEquals(Transfer.INVALID, attempt("def", responseTag = badTag))
        }
        assertEquals(Transfer.INVALID, attempt("def", range = "bytes 3-5/*"))
        assertEquals(Transfer.INVALID, attempt("def", length = "2"))
        assertEquals(Transfer.INVALID, attempt("def", length = "bad"))
        assertEquals(Transfer.INVALID, attempt("def", encoding = "gzip"))
        assertEquals("abc", file.readText())
        assertEquals(Transfer.COMPLETE, attempt("abcdef", 200))
        assertEquals("abcdef", file.readText())
    }

    @Test fun missingOrWeakValidatorsNeverCauseAnAppend() {
        for (badTag in listOf(null, "W/\"v1\"", "\"a\r\nb\"", "\"a\", \"b\"")) {
            file.writeText("old")
            tag = badTag
            assertEquals(Transfer.INVALID, attempt("def"))
            assertEquals("old", file.readText())
            assertEquals(Transfer.COMPLETE, attempt("abcdef", 200, responseTag = null))
            assertEquals("abcdef", file.readText())
            assertNull(tag)
        }
    }

    @Test fun changedIdentityCannotReplaceAnUnpinnedLegacyAsset() {
        assertEquals(Transfer.RETRY, attempt("abc", 200, digest = null))
        assertEquals(Transfer.INVALID, attempt("abcdef", 200, responseTag = "\"v2\"", digest = null))
        assertEquals(Transfer.INVALID, attempt("abcdef", 200, responseTag = null, digest = null))
        assertEquals("abc", file.readText())
    }

    @Test fun rejectsBadDigest() {
        assertEquals(Transfer.INVALID, attempt("abcdef", 200, digest = "sha256:wrong"))
        file.writeText("abc")
        assertEquals(Transfer.INVALID, attempt("deX"))
        assertEquals(Transfer.INVALID, attempt("ignored", 200))
    }

    @Test fun longBodyNeverCreatesACompleteCheckpoint() {
        assertEquals(Transfer.INVALID, attempt("abcdefg", 200))
        assertEquals(0L, file.length())
    }

    @Test fun olderAssetsCanResumeWithStrongValidator() {
        assertEquals(Transfer.RETRY, attempt("ab", 200, digest = null))
        assertEquals(Transfer.COMPLETE, attempt("cdef", digest = null))
    }
}

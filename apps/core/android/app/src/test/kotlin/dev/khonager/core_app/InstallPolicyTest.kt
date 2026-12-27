package dev.khonager.core_app

import org.junit.Assert.*
import org.junit.Test
import java.io.ByteArrayOutputStream

class InstallPolicyTest {
    @Test fun verifiedBytesOnly() {
        val hash = "sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        fun attempt(body: String, active: Boolean = true) = runCatching {
            val output = ByteArrayOutputStream()
            InstallPolicy.copy(body.byteInputStream(), output, 3, hash) { active }
            output.toString()
        }
        assertEquals("abc", attempt("abc").getOrThrow())
        for (bad in listOf("a", "abcd", "abd")) assertTrue(attempt(bad).isFailure)
        assertTrue(attempt("abc", false).isFailure)
    }

    @Test fun callbackIsBoundToCurrentSessionAndVersion() {
        assertTrue(InstallPolicy.current("demo", "demo", 3, 3))
        assertFalse(InstallPolicy.current("demo", "demo", 4, 3))
        assertFalse(InstallPolicy.current(null, "demo", 3, 3))
        assertFalse(InstallPolicy.verified(false, "demo", "demo", 2, 2))
        assertFalse(InstallPolicy.verified(true, "demo", "demo", 2, 1))
        assertFalse(InstallPolicy.verified(true, "demo", "other", 2, 2))
        assertTrue(InstallPolicy.verified(true, "demo", "demo", 2, 2))
        assertFalse(InstallPolicy.compatible(setOf("old"), setOf("different")))
        assertTrue(InstallPolicy.compatible(setOf("old"), setOf("old", "rotated")))
    }

    @Test fun restartDoesNotDuplicateAnActiveCommit() {
        assertFalse(InstallPolicy.interrupted(false,false,true,false,false,8000))
        assertTrue(InstallPolicy.interrupted(true,false,true,false,false,8000))
        assertTrue(InstallPolicy.interrupted(false,false,true,true,false,8000))
        assertTrue(InstallPolicy.interrupted(false,false,false,false,false,31000))
        assertTrue(InstallPolicy.interrupted(false,false,true,false,false,910000))
    }
}

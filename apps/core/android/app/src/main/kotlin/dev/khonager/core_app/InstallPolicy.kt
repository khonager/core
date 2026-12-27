package dev.khonager.core_app

import java.io.InputStream
import java.io.OutputStream
import java.security.MessageDigest

internal object InstallPolicy {
    fun compatible(existing: Set<String>, incoming: Set<String>) =
        existing.isNotEmpty() && incoming.isNotEmpty() && existing.intersect(incoming).isNotEmpty()

    fun current(active: String?, id: String, expected: Int, actual: Int) =
        active == id && expected >= 0 && expected == actual

    fun verified(success: Boolean, expected: String, actual: String?, version: Long, installed: Long?) =
        success && expected == actual && version >= 0 && installed == version

    fun interrupted(writing: Boolean, activeWorker: Boolean, sessionExists: Boolean,
                    awaiting: Boolean, hasPrompt: Boolean, age: Long): Boolean =
        (writing && !activeWorker) || (!sessionExists && age > 30000) ||
            (awaiting && !hasPrompt) || age !in 0..900000

    fun copy(input: InputStream, output: OutputStream, expected: Long, digest: String, active: () -> Boolean) {
        require(expected > 0 && digest.matches(Regex("sha256:[0-9a-fA-F]{64}")))
        val hash = MessageDigest.getInstance("SHA-256")
        val buffer = ByteArray(65536)
        var size = 0L
        while (true) {
            check(active())
            val n = input.read(buffer)
            if (n < 0) break
            size += n
            require(n > 0 && size <= expected)
            output.write(buffer, 0, n)
            hash.update(buffer, 0, n)
        }
        val actual = hash.digest().joinToString("") { "%02x".format(it) }
        require(size == expected && digest.equals("sha256:$actual", ignoreCase = true))
    }
}

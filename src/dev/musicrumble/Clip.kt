package dev.musicrumble

import android.content.Context
import android.os.Build
import android.util.AtomicFile
import java.io.*
import java.util.UUID

data class Clip(val id: String, val title: String, val offset: Int, val pcm: ShortArray,
                val patterns: Map<Mode, List<Pulse>>) {
    val valid get() = Mode.values().all { !patterns[it].isNullOrEmpty() }
}

/** All I/O runs on the single import worker. Keep only the selected six seconds.
 * Each file contains a clip, the analysis version and all its abstract patterns.
 * Comfort is applied by Motor at play time, never baked into the cache. */
class Vault(context: Context) {
    private val dir = File(context.noBackupFilesDir, "clips").apply { mkdirs() }
    private val version = "pulse-1/" + Build.FINGERPRINT.take(256)
    private fun file(id: String) = AtomicFile(File(dir, "$id.clip"))

    fun demos(): List<Clip> = Dsp.names.mapIndexed { i, name ->
        val id = "exercise$i"
        read(id) ?: Clip(id, name, 0, Dsp.fixture(i), emptyMap()).let {
            it.copy(patterns = Dsp.analyze(it.pcm)).also(::save)
        }
    }

    fun local(): List<Clip> = dir.listFiles().orEmpty().filter {
        it.name.endsWith(".clip") && !it.name.startsWith("exercise")
    }.sortedBy { it.lastModified() }.take(10).mapNotNull { read(it.nameWithoutExtension) }

    fun create(title: String, offset: Int, pcm: ShortArray): Clip =
        Clip(UUID.randomUUID().toString(), title, offset, pcm, Dsp.analyze(pcm))

    fun delete(clip: Clip) = file(clip.id).delete()

    fun save(clip: Clip) {
        val dest = file(clip.id)
        val out = dest.startWrite()
        try {
            val b = DataOutputStream(BufferedOutputStream(out))
            b.writeUTF(clip.title)
            b.writeInt(clip.offset)
            for (s in clip.pcm) b.writeShort(s.toInt())
            b.writeUTF(version)
            for (m in Mode.values()) {
                val pulses = clip.patterns.getValue(m)
                b.writeInt(pulses.size)
                for (p in pulses) {
                    b.writeInt(p.start)
                    b.writeInt(p.duration)
                    b.writeFloat(p.strength)
                    b.writeFloat(p.tone)
                }
            }
            b.flush()
            dest.finishWrite(out)
        } catch (e: Exception) {
            dest.failWrite(out)
            throw e
        }
    }

    private fun read(id: String): Clip? = try {
        val clip = DataInputStream(BufferedInputStream(file(id).openRead())).use { b ->
            val title = b.readUTF()
            val offset = b.readInt()
            val pcm = ShortArray(Dsp.RATE * 6) { b.readShort() }
            val patterns = if (b.readUTF() == version) Mode.values().associateWith {
                val n = b.readInt()
                require(n in 0..120)
                List(n) { Pulse(b.readInt(), b.readInt(), b.readFloat(), b.readFloat()) }
            } else emptyMap()
            Clip(id, title, offset, pcm, patterns)
        }
        if (clip.patterns.isEmpty()) clip.copy(patterns = Dsp.analyze(clip.pcm)).also(::save) else clip
    } catch (_: IOException) { null } catch (_: IllegalArgumentException) { null }
}

package dev.musicrumble
import java.io.File

// Create long-enough decoder probes from the exact diagnostic exercises repeated twice.
fun main() {
    Dsp.names.forEachIndexed { index,name ->
        val clip=Dsp.fixture(index)
        File("build/$name.raw").outputStream().buffered().use { out ->
            repeat(2) { for(s in clip) { out.write(s.toInt()); out.write(s.toInt() shr 8) } }
        }
    }
}

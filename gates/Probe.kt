package dev.musicrumble

import java.io.DataOutputStream
import java.io.File

// Persist every 16 kHz sample and every event field, including raw Float bits.
fun main(args:Array<String>) {
    val folder=File(args.single()).apply { mkdirs() }
    File(folder,"patterns.bin").outputStream().buffered().use { storage ->
        val out=DataOutputStream(storage)
        Dsp.names.forEachIndexed { i,name ->
            val signal=Dsp.fixture(i)
            require(signal.size==96000)
            out.writeUTF(name)
            signal.forEach { out.writeShort(it.toInt()) }
            val modes=Dsp.analyze(signal)
            require(modes.size==5 && modes==Dsp.analyze(signal))
            Mode.values().forEach { mode ->
                val pulses=modes.getValue(mode)
                require(pulses.isNotEmpty())
                out.writeUTF(mode.name)
                out.writeInt(pulses.size)
                pulses.forEach { p ->
                    out.writeInt(p.start)
                    out.writeInt(p.duration)
                    out.writeInt(p.strength.toRawBits())
                    out.writeInt(p.tone.toRawBits())
                }
            }
            File(folder,"$name.raw").outputStream().buffered().use { stream ->
                repeat(2) {
                    signal.forEach { sample ->
                        stream.write(sample.toInt())
                        stream.write(sample.toInt() shr 8)
                    }
                }
            }
        }
        out.flush()
    }
}

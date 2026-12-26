package dev.musicrumble

import android.content.ContentResolver
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import android.os.SystemClock
import android.provider.OpenableColumns
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin

private const val RATE_HZ = 16_000
private const val SECONDS = 6
private const val SAMPLES = RATE_HZ * SECONDS
private const val TOO_SHORT = "Choose an earlier start or a file with six seconds of audio."
private const val UNSUPPORTED = "Choose a readable, unprotected WAV, MP3 or FLAC file."
private class BadClip(message: String) : IllegalArgumentException(message)

private fun checkCancelled() {
    if (Thread.currentThread().isInterrupted) throw InterruptedException()
}

/** Called on the import worker. Never hand a file path or a network URL to Android's extractor. */
object Media {
    fun title(context: Context, uri: Uri): String {
        if (uri.scheme != ContentResolver.SCHEME_CONTENT) return "Local clip"
        val name = try {
            context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { cursor -> if (cursor.moveToFirst()) cursor.getString(0) else null }
        } catch (_: RuntimeException) {
            null
        }
        return name?.substringAfterLast('/')?.substringBeforeLast('.')
            ?.replace(Regex("[\\p{Cc}\\p{Cf}]"), "")?.trim()?.take(100)
            ?.takeIf { it.isNotBlank() } ?: "Local clip"
    }

    fun decode(context: Context, uri: Uri, startSeconds: Int): ShortArray {
        checkCancelled()
        if (uri.scheme != ContentResolver.SCHEME_CONTENT || startSeconds < 0) throw BadClip(UNSUPPORTED)
        val reader = Reader(startSeconds * 1_000_000L)
        val extractor = MediaExtractor()
        try {
            context.contentResolver.openAssetFileDescriptor(uri, "r")?.use { file ->
                if (file.declaredLength >= 0) {
                    extractor.setDataSource(file.fileDescriptor, file.startOffset, file.declaredLength)
                } else {
                    extractor.setDataSource(file.fileDescriptor)
                }
                return reader.read(extractor)
            } ?: throw BadClip(UNSUPPORTED)
        } catch (e: BadClip) {
            throw e
        } catch (e: InterruptedException) {
            throw e
        } catch (_: SecurityException) {
            throw BadClip("File access expired. Select the local file again.")
        } catch (_: Exception) {
            checkCancelled()
            throw BadClip(UNSUPPORTED)
        } finally {
            extractor.release()
        }
    }

    private class Reader(private val startUs: Long) {
        private val deadline = SystemClock.elapsedRealtime() + 15_000
        private var bytesLeft = 64 * 1024 * 1024
        private var samples = FloatArray(0)
        private var count = 0
        private val full get() = count != 0 && count == samples.size

        private fun checkBudget() {
            checkCancelled()
            if (SystemClock.elapsedRealtime() >= deadline || bytesLeft < 0) {
                throw BadClip("Decoding took too long. Try a shorter local file.")
            }
        }

        fun read(ex: MediaExtractor): ShortArray {
            checkBudget()
            val index = (0 until ex.trackCount).firstOrNull {
                ex.getTrackFormat(it).getString(MediaFormat.KEY_MIME) in
                    setOf("audio/raw", "audio/mpeg", "audio/flac", "audio/x-flac")
            } ?: throw BadClip(UNSUPPORTED)
            ex.selectTrack(index)
            val format = ex.getTrackFormat(index)
            val mime = format.getString(MediaFormat.KEY_MIME) ?: throw BadClip(UNSUPPORTED)
            if (startUs > 0) ex.seekTo(startUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
            if (mime == "audio/raw") {
                val buffer = ByteBuffer.allocateDirect(1024 * 1024)
                while (!full) {
                    checkBudget()
                    val time = ex.sampleTime
                    val size = packet(ex, buffer)
                    if (size < 0) break
                    buffer.position(0).limit(size)
                    accept(buffer, format, time)
                    if (!ex.advance()) break
                }
            } else {
                val codec = MediaCodec.createDecoderByType(mime)
                try {
                    codec.configure(format, null, null, 0)
                    codec.start()
                    drain(codec, ex)
                } finally {
                    codec.release()
                }
            }
            if (!full) throw BadClip(TOO_SHORT)
            return resample(samples)
        }

        private fun packet(ex: MediaExtractor, buffer: ByteBuffer): Int {
            if (ex.sampleTime < 0) return -1
            if (ex.sampleFlags and MediaExtractor.SAMPLE_FLAG_ENCRYPTED != 0) throw BadClip(UNSUPPORTED)
            buffer.clear()
            val size = ex.readSampleData(buffer, 0)
            if (size > 0) bytesLeft -= size
            return size
        }

        private fun drain(codec: MediaCodec, ex: MediaExtractor) {
            val info = MediaCodec.BufferInfo()
            var output: MediaFormat? = null
            var eos = false
            while (!full) {
                checkBudget()
                if (!eos) {
                    val slot = codec.dequeueInputBuffer(5_000)
                    if (slot >= 0) {
                        val time = ex.sampleTime
                        val size = packet(ex, codec.getInputBuffer(slot) ?: throw BadClip(UNSUPPORTED))
                        if (size < 0) {
                            codec.queueInputBuffer(slot, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            eos = true
                        } else {
                            codec.queueInputBuffer(slot, 0, size, time, 0)
                            ex.advance()
                        }
                    }
                }
                val slot = codec.dequeueOutputBuffer(info, 5_000)
                if (slot == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) output = codec.outputFormat
                if (slot >= 0) {
                    try {
                        if (info.size > 0 && info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0) {
                            val buffer = codec.getOutputBuffer(slot) ?: throw BadClip(UNSUPPORTED)
                            buffer.position(info.offset).limit(info.offset + info.size)
                            accept(buffer, output ?: codec.outputFormat, info.presentationTimeUs)
                        }
                    } finally {
                        codec.releaseOutputBuffer(slot, false)
                    }
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
                }
            }
        }

        private fun accept(bytes: ByteBuffer, format: MediaFormat, ptsUs: Long) {
            val channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            val rate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            if (rate !in 8_000..192_000 || channels !in 1..8) throw BadClip(UNSUPPORTED)
            val encoding = if (format.containsKey(MediaFormat.KEY_PCM_ENCODING)) {
                format.getInteger(MediaFormat.KEY_PCM_ENCODING)
            } else AudioFormat.ENCODING_PCM_16BIT
            val width = when (encoding) {
                AudioFormat.ENCODING_PCM_8BIT -> 1
                AudioFormat.ENCODING_PCM_16BIT -> 2
                AudioFormat.ENCODING_PCM_24BIT_PACKED -> 3
                AudioFormat.ENCODING_PCM_32BIT, AudioFormat.ENCODING_PCM_FLOAT -> 4
                else -> throw BadClip(UNSUPPORTED)
            }
            val stride = channels * width
            val frames = bytes.remaining() / stride
            // Seek lands on a codec packet boundary. Trim the leading partial packet to sample precision.
            val skip = if (count == 0 && ptsUs < startUs) {
                ((startUs - ptsUs) * (rate / 1e6)).roundToInt()
            } else 0
            if (skip >= frames) return
            if (samples.isEmpty()) samples = FloatArray(rate * SECONDS)
            if (samples.size != rate * SECONDS) throw BadClip(UNSUPPORTED)
            bytes.order(ByteOrder.LITTLE_ENDIAN)
            bytes.position(bytes.position() + skip * stride)
            repeat(minOf(frames - skip, samples.size - count)) {
                if (count % 4096 == 0) checkBudget()
                var sum = 0f
                repeat(channels) {
                    sum += when (encoding) {
                        AudioFormat.ENCODING_PCM_8BIT -> ((bytes.get().toInt() and 255) - 128) / 128f
                        AudioFormat.ENCODING_PCM_16BIT -> bytes.short / 32768f
                        AudioFormat.ENCODING_PCM_24BIT_PACKED -> {
                            val lo = bytes.get().toInt() and 255
                            (lo + (bytes.short.toInt() shl 8)) / 8388608f
                        }
                        AudioFormat.ENCODING_PCM_32BIT -> bytes.int / 2147483648f
                        else -> bytes.float.let { if (it.isFinite()) it.coerceIn(-1f, 1f) else 0f }
                    }
                }
                samples[count++] = sum / channels
            }
        }
    }

    /** Hann-windowed sinc, 128 fractional phases. Low-pass before downsampling to avoid false treble hits. */
    private fun resample(source: FloatArray): ShortArray {
        val step = source.size.toDouble() / SAMPLES
        val cutoff = 0.9 / maxOf(1.0, step)
        val radius = ceil(8 / cutoff).toInt()
        val kernels = Array(128) { phase ->
            val kernel = FloatArray(radius * 2) { tap ->
                val t = tap - radius + 1 - phase / 128.0
                val sinc = if (t == 0.0) cutoff else sin(PI * cutoff * t) / (PI * t)
                (sinc * (0.5 + 0.5 * cos(PI * t / radius))).toFloat()
            }
            val gain = kernel.sum()
            for (i in kernel.indices) kernel[i] /= gain
            kernel
        }
        var sum = 0.0
        var energy = 0.0
        val result = ShortArray(SAMPLES) { i ->
            if (i % 1024 == 0) checkCancelled()
            val position = i * step
            val frame = position.toInt()
            val kernel = kernels[((position - frame) * 128).toInt()]
            var sample = 0f
            for (tap in kernel.indices) {
                val idx = (frame - radius + 1 + tap).coerceIn(0, source.lastIndex)
                sample += source[idx] * kernel[tap]
            }
            val value = (sample * 32768f).roundToInt().coerceIn(-32768, 32767)
            sum += value
            energy += value.toDouble() * value
            value.toShort()
        }
        val mean = sum / SAMPLES
        if (energy / SAMPLES - mean * mean < 64.0) {
            throw BadClip("That part is silent or too quiet. Try a different start.")
        }
        return result
    }
}

/** UI-thread, explicit preview only. One fixed-size buffer, no queued replays or resume callbacks. */
class Speaker {
    private var track: AudioTrack? = null

    fun play(pcm: ShortArray) {
        stop()
        require(pcm.size == SAMPLES)
        try {
            val next = AudioTrack.Builder()
                .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
                .setAudioFormat(AudioFormat.Builder().setSampleRate(RATE_HZ)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT).build())
                .setBufferSizeInBytes(pcm.size * 2)
                .setTransferMode(AudioTrack.MODE_STATIC)
                .build()
            track = next
            check(next.write(pcm, 0, pcm.size) == pcm.size)
            next.setVolume(0.65f)
            next.play()
        } catch (e: RuntimeException) {
            stop()
            throw IllegalStateException("Audio preview could not start on this device.", e)
        }
    }

    fun stop() {
        val old = track ?: return
        track = null
        try {
            if (old.playState == AudioTrack.PLAYSTATE_PLAYING) old.pause()
        } catch (_: IllegalStateException) {
            // The output may already have been disconnected.
        } finally {
            old.release()
        }
    }
}


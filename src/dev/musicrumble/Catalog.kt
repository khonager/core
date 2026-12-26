package dev.musicrumble

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import android.provider.OpenableColumns
import android.util.AtomicFile
import java.io.*
import java.nio.ByteBuffer
import java.security.MessageDigest
import java.util.ArrayDeque
import java.util.Locale
import java.util.concurrent.CancellationException

/**
 * Only scan explicit SAF selections. No file paths, media-library queries, network
 * sources, or writes to user documents. Mutations run on a worker and publish a
 * single snapshot after the private index is safely replaced.
 */
class Catalog(context: Context) {
    private val app = context.applicationContext
    private val resolver = app.contentResolver
    private val index = AtomicFile(File(app.noBackupFilesDir, "library.bin"))
    private val covers = File(app.cacheDir, "library-covers")
    private val textDir = File(app.noBackupFilesDir, "library-text")
    private data class Entry(val song: Song, val grant: String, val owned: Boolean)
    private data class Snapshot(
        val entries: List<Entry> = emptyList(),
        val lists: Map<String, List<String>> = emptyMap()
    ) {
        val songs = entries.map { it.song }
    }
    @Volatile private var current = Snapshot()
    val songs: List<Song> get() = current.songs
    val lists: Map<String, List<String>> get() = current.lists

    @Synchronized
    fun load() {
        val input = try { index.openRead() } catch (missing: FileNotFoundException) {
            if(index.baseFile.exists())throw missing
            return
        }
        current = DataInputStream(BufferedInputStream(input)).use { data ->
            require(data.readInt() == FORMAT) { "This library needs a different app version." }
            val entries = List(data.readInt().also { require(it in 0..MAX_TRACKS) }) {
                checkpoint()
                val song = Song(data.readUTF(), data.readUTF(), data.readUTF(), data.readUTF(),
                    data.readUTF(), data.readLong(), data.readUTF())
                Entry(song, data.readUTF(), data.readBoolean())
            }
            val lists = linkedMapOf<String, List<String>>()
            repeat(data.readInt().also { require(it in 0..MAX_LISTS) }) {
                val name = data.readUTF()
                lists[name] = List(data.readInt().also { require(it in 0..MAX_TRACKS) }) {
                    entries[data.readInt()].song.uri
                }
            }
            Snapshot(entries, lists)
        }
    }

    private fun commit(snapshot: Snapshot) {
        val ordinals = snapshot.songs.mapIndexed { i, song -> song.uri to i }.toMap()
        atomic(index) { stream ->
            val out = DataOutputStream(BufferedOutputStream(stream))
            out.writeInt(FORMAT)
            out.writeInt(snapshot.entries.size)
            for ((song, grant, owned) in snapshot.entries) {
                checkpoint()
                out.writeUTF(song.uri)
                out.writeUTF(song.title)
                out.writeUTF(song.artist)
                out.writeUTF(song.album)
                out.writeUTF(song.folder)
                out.writeLong(song.duration)
                out.writeUTF(song.art)
                out.writeUTF(grant)
                out.writeBoolean(owned)
            }
            out.writeInt(snapshot.lists.size)
            for ((name, playlist) in snapshot.lists) {
                out.writeUTF(name)
                out.writeInt(playlist.size)
                playlist.forEach { out.writeInt(ordinals.getValue(it)) }
            }
            out.flush()
        }
        current = snapshot
    }

    private fun atomic(file: AtomicFile, write: (FileOutputStream) -> Unit) {
        val output = file.startWrite()
        try {
            write(output)
            checkpoint()
            file.finishWrite(output)
        } catch (e: Throwable) {
            file.failWrite(output)
            throw e
        }
    }

    @Synchronized
    fun saveList(name: String, uris: List<String>) {
        val key = name.trim()
        require(key.isNotBlank() && key.length <= 160) { "Use a playlist name of 1–160 characters." }
        require(key in lists || lists.size < MAX_LISTS) { "Playlist limit reached." }
        require(uris.size <= MAX_TRACKS) { "This playlist is too long." }
        val present = songs.mapTo(hashSetOf()) { it.uri }
        require(uris.all { it in present }) { "Some songs are no longer in this library." }
        commit(current.copy(lists = lists + (key to uris.toList())))
    }

    @Synchronized
    fun deleteList(name: String) {
        if (name in lists) commit(current.copy(lists = lists - name))
    }

    @Synchronized
    fun forget(song: Song) {
        val entry = current.entries.find { it.song.uri == song.uri } ?: return
        val keep = current.entries - entry
        commit(Snapshot(keep, lists.mapValues { (_, rows) -> rows.filterNot { it == song.uri } }))
        if (entry.owned && keep.none { it.grant == entry.grant }) release(entry.grant)
        if (entry.song.art.isNotEmpty() && keep.none { it.song.art == entry.song.art }) {
            File(covers, entry.song.art).delete()
        }
        textFile(song, false).delete()
        textFile(song, true).delete()
        quizFolder(song).deleteRecursively()
    }

    /** All excerpt revisions for one document, including direct/tree aliases. */
    internal fun quizFolder(song: Song): File =
        File(File(app.cacheDir, "quiz-clips"), digest(identity(Uri.parse(song.uri)).toByteArray()))

    // A provider can expose one document through several folder and file pickers.
    private fun identity(uri: Uri): String {
        val id = try { DocumentsContract.getDocumentId(uri) } catch (_: Exception) { null }
        return if (id == null) uri.toString() else uri.authority.orEmpty() + "\u0000" + id
    }

    private fun release(grant: String) {
        try {
            resolver.releasePersistableUriPermission(Uri.parse(grant), Intent.FLAG_GRANT_READ_URI_PERMISSION)
        } catch (_: Exception) {
            // Access might already have been revoked by the provider or by Android.
        }
    }

    @Synchronized
    fun scan(uris: List<Uri>, tree: Boolean, progress: (Int) -> Unit): String {
        val present = current.entries.associateByTo(linkedMapOf()) { identity(Uri.parse(it.song.uri)) }
        val persisted = resolver.persistedUriPermissions.filter { it.isReadPermission }
            .mapTo(hashSetOf()) { it.uri.toString() }
        val owned = current.entries.filter { it.owned }.mapTo(hashSetOf()) { it.grant }
        val changed = mutableMapOf<String, String>()
        val seen = hashSetOf<String>()
        var added = 0
        var refreshed = 0
        var skipped = 0
        var denied = 0
        var examined = 0
        var limited = false

        fun visit(uri: Uri, name: String, mime: String, folder: String, grant: String) {
            checkpoint()
            if (!supported(name, mime)) { skipped++; return }
            val id = identity(uri)
            if (!seen.add(id)) { skipped++; return }
            val old = present[id]
            if (old == null && present.size >= MAX_TRACKS) { limited = true; return }
            // Keep the queue and all existing references valid on repeat or alias imports.
            val keepPath = old != null && old.grant in persisted
            val track = try {
                readMetadata(uri, name, if (keepPath && !tree) old!!.song.folder else folder)
            } catch (_: Exception) {
                checkpoint()
                skipped++
                return
            }
            val next = if (keepPath) old!!.copy(song = track.copy(uri = old.song.uri))
                else Entry(track, grant, grant in owned)
            if (old != null) {
                refreshed++
                if (old.song.uri != next.song.uri) changed[old.song.uri] = next.song.uri
            } else added++
            present[id] = next
            progress(added + refreshed)
        }

        try {
            for (selection in uris.distinct()) {
                checkpoint()
                if (limited) break
                val grant = selection.toString()
                if (selection.scheme != "content" || grant.length > MAX_URI) { skipped++; continue }
                if (grant !in persisted) {
                    try {
                        resolver.takePersistableUriPermission(selection, Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        persisted.add(grant)
                        owned.add(grant)
                    } catch (_: Exception) {
                        checkpoint()
                        denied++
                        continue
                    }
                }
                if (!tree) {
                    val name = displayName(selection) ?: "Audio"
                    val mime = try { resolver.getType(selection).orEmpty() } catch (_: Exception) { "" }
                    visit(selection, name, mime, "Selected files", grant)
                    continue
                }
                val root = try { DocumentsContract.getTreeDocumentId(selection) } catch (_: Exception) {
                    skipped++
                    continue
                }
                val rootName = displayName(DocumentsContract.buildDocumentUriUsingTree(selection, root)) ?: "Folder"
                val pending = ArrayDeque<Pair<String, String>>()
                val directories = hashSetOf(root)
                pending.add(root to rootName)
                while (pending.isNotEmpty() && !limited) {
                    checkpoint()
                    val (id, folder) = pending.removeFirst()
                    val children = DocumentsContract.buildChildDocumentsUriUsingTree(selection, id)
                    val cursor = try { resolver.query(children, COLUMNS, null, null, null) }
                        catch (_: Exception) { checkpoint(); null }
                    if (cursor == null) { skipped++; continue }
                    cursor.use { c ->
                        while (!limited && c.moveToNext()) {
                            checkpoint()
                            if (++examined > MAX_DOCUMENTS) { limited = true; break }
                            val key = c.getString(0) ?: continue
                            val name = clean(c.getString(1), "Audio")
                            val type = c.getString(2).orEmpty()
                            if (type == Document.MIME_TYPE_DIR) {
                                if (directories.size >= MAX_FOLDERS) { limited = true; break }
                                if (directories.add(key)) pending.add(key to "$folder/$name".take(1024))
                            } else {
                                val uri = DocumentsContract.buildDocumentUriUsingTree(selection, key)
                                if (uri.toString().length > MAX_URI) { skipped++; continue }
                                visit(uri, name, type, folder, grant)
                            }
                        }
                    }
                }
            }
            checkpoint()
            if (added + refreshed > 0) {
                val updated = lists.mapValues { (_, rows) -> rows.map { changed[it] ?: it } }
                commit(Snapshot(present.values.toList(), updated))
            }
        } finally {
            // Cancellation discards staged metadata. Never release a grant still
            // needed by a saved track, nor one taken outside the library.
            val retained = current.entries.mapTo(hashSetOf()) { it.grant }
            for (grant in owned) if (grant !in retained) release(grant)
        }
        val readable=resolver.persistedUriPermissions.filter { it.isReadPermission }.mapTo(hashSetOf()) { it.uri.toString() }
        val lost=current.entries.count { it.grant !in readable }
        return buildString {
            append("$added added · $refreshed refreshed · $skipped skipped.")
            if (denied != 0) append(" $denied selections lacked persistent read access.")
            if (limited) append(" Scan limit reached. Try a smaller folder.")
            if (lost>0) append(" Read access expired for $lost tracks. Choose their parent folder to reconnect.")
        }
    }

    private fun displayName(uri: Uri): String? = try {
        resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
            if (it.moveToFirst()) clean(it.getString(0), "").ifEmpty { null } else null
        }
    } catch (_: Exception) { null }

    private fun supported(name: String, mime: String): Boolean =
        name.substringAfterLast('.', "").lowercase(Locale.ROOT) in EXTENSIONS ||
            mime.lowercase(Locale.ROOT) in AUDIO_TYPES

    private fun clean(value: String?, fallback: String) = value.orEmpty().take(256)
        .map { if (it.isISOControl()) ' ' else it }.joinToString("").trim().ifBlank { fallback }

    private fun <T> retrieve(uri: Uri, action: (MediaMetadataRetriever) -> T): T {
        require(uri.scheme == "content")
        val media = MediaMetadataRetriever()
        try {
            val descriptor = resolver.openAssetFileDescriptor(uri, "r")
                ?: throw IOException("Couldn't read the selected audio.")
            descriptor.use { fd ->
                if (fd.declaredLength > 0) media.setDataSource(fd.fileDescriptor, fd.startOffset, fd.declaredLength)
                else media.setDataSource(fd.fileDescriptor)
            }
            return action(media)
        } finally {
            try { media.release() } catch (_: Exception) { }
        }
    }

    private fun readMetadata(uri: Uri, name: String, folder: String): Song = retrieve(uri) { meta ->
        fun tag(key: Int, fallback: String) = clean(meta.extractMetadata(key), fallback)
        val ms = tag(MediaMetadataRetriever.METADATA_KEY_DURATION, "").toLongOrNull() ?: 0L
        require(ms > 0L && meta.extractMetadata(MediaMetadataRetriever.METADATA_KEY_HAS_AUDIO) == "yes")
        val title = tag(MediaMetadataRetriever.METADATA_KEY_TITLE, name.substringBeforeLast('.').ifBlank { name })
        val artist = tag(MediaMetadataRetriever.METADATA_KEY_ARTIST,
            tag(MediaMetadataRetriever.METADATA_KEY_ALBUMARTIST, "Unknown artist"))
        val album = tag(MediaMetadataRetriever.METADATA_KEY_ALBUM, "Unknown album")
        checkpoint()
        Song(uri.toString(), title, artist, album, folder, ms, cacheArtwork(meta))
    }

    // Decode at reduced resolution before allocating pixels. A shared cover is
    // stored once, regardless of how many tracks reference the same image.
    private fun cacheArtwork(meta: MediaMetadataRetriever): String {
        try {
            val bytes = meta.embeddedPicture ?: return ""
            if (bytes.size !in 1..8 * 1024 * 1024) return ""
            val name = digest(bytes) + ".jpg"
            val file = File(covers, name)
            if (file.isFile) return name
            val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
            val extent = maxOf(options.outWidth, options.outHeight)
            if (extent !in 1..16384 || minOf(options.outWidth, options.outHeight) <= 0) return ""
            options.inJustDecodeBounds = false
            options.inSampleSize = 1
            while (extent > 512 * options.inSampleSize) options.inSampleSize *= 2
            val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options) ?: return ""
            try {
                covers.mkdirs()
                atomic(AtomicFile(file)) { out ->
                    if (!bitmap.compress(Bitmap.CompressFormat.JPEG, 85, out)) throw IOException()
                }
            } finally { bitmap.recycle() }
            val files = covers.listFiles().orEmpty().filter { it.extension == "jpg" }
                .sortedByDescending { it.lastModified() }
            var count = 0L
            files.forEachIndexed { i, image ->
                count += image.length()
                if (i >= 128 || count > 16 * 1024 * 1024L) image.delete()
            }
            return name
        } catch (_: OutOfMemoryError) {
            // Android's embeddedPicture call returns the complete encoded cover.
            return ""
        } catch (_: Exception) {
            checkpoint()
            return ""
        }
    }

    @Synchronized
    fun artwork(song: Song): Bitmap? {
        if (song.art.isBlank()) return null
        var file = File(covers, song.art)
        if (!file.isFile) {
            val key = try { retrieve(Uri.parse(song.uri)) { cacheArtwork(it) } }
                catch (_: Exception) { checkpoint(); return null }
            if (key.isEmpty()) return null
            file = File(covers, key)
        }
        file.setLastModified(System.currentTimeMillis())
        return BitmapFactory.decodeFile(file.path)
    }

    private fun digest(bytes: ByteArray): String {
        val hex = "0123456789abcdef"
        return buildString {
            for (byte in MessageDigest.getInstance("SHA-256").digest(bytes)) {
                append(hex[(byte.toInt() ushr 4) and 15])
                append(hex[byte.toInt() and 15])
            }
        }
    }

    private fun textFile(song: Song, translation: Boolean): AtomicFile {
        val key = digest(identity(Uri.parse(song.uri)).toByteArray())
        return AtomicFile(File(textDir, key + if (translation) ".second" else ".first"))
    }

    @Synchronized
    fun attachText(song: Song, uri: Uri, translation: Boolean) {
        require(songs.any { it.uri == song.uri }) { "Choose a song from your library." }
        require(uri.scheme == "content") { "Choose a local LRC or text file." }
        val payload = resolver.openInputStream(uri)?.use { stream ->
            val memory = ByteArrayOutputStream()
            val block = ByteArray(8192)
            while (true) {
                checkpoint()
                val count = stream.read(block)
                if (count < 0) break
                require(count > 0 && memory.size() + count <= 512 * 1024) {
                    "Choose a text file no larger than 512 KiB."
                }
                memory.write(block, 0, count)
            }
            memory.toByteArray()
        } ?: throw IOException("Couldn't read this file.")
        val utf16 = payload.size >= 2 && (
            (payload[0] == (-1).toByte() && payload[1] == (-2).toByte()) ||
            (payload[0] == (-2).toByte() && payload[1] == (-1).toByte()))
        val charset = if (utf16) Charsets.UTF_16 else Charsets.UTF_8
        val text = try { charset.newDecoder().decode(ByteBuffer.wrap(payload)).toString() }
            catch (_: java.nio.charset.CharacterCodingException) {
                throw IllegalArgumentException("Use UTF-8 text or UTF-16 with a byte order mark.")
            }
        require(Lyrics.parse(text).isNotEmpty()) { "No lyric lines found." }
        textDir.mkdirs()
        atomic(textFile(song, translation)) { it.write(text.toByteArray()) }
    }

    @Synchronized
    fun lyrics(song: Song): List<Line> {
        fun read(translation: Boolean): String = try {
            String(textFile(song, translation).readFully(), Charsets.UTF_8)
        } catch (_: FileNotFoundException) { "" }
        return Lyrics.parse(read(false), read(true))
    }

    @Synchronized
    fun clearText(song: Song, translation: Boolean) = textFile(song, translation).delete()

    private fun checkpoint() {
        if (Thread.currentThread().isInterrupted) throw CancellationException()
    }

    private companion object {
        const val FORMAT = 1
        const val MAX_TRACKS = 20_000
        const val MAX_LISTS = 1_000
        const val MAX_DOCUMENTS = 100_000
        const val MAX_FOLDERS = 4_096
        const val MAX_URI = 8_192
        val COLUMNS = arrayOf(Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE)
        val EXTENSIONS = setOf("mp3", "wav", "flac")
        val AUDIO_TYPES = setOf("audio/mpeg", "audio/mp3", "audio/flac", "audio/x-flac",
            "audio/wav", "audio/x-wav", "audio/wave", "audio/vnd.wave")
    }
}

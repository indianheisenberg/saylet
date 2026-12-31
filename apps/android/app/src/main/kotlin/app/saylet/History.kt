package app.saylet

import java.io.File
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.util.TimeZone

class Entry(val id: Long, val at: Long, val text: String, val app: String) {
    val day: LocalDate get() = Instant.ofEpochMilli(at).atZone(ZoneId.systemDefault()).toLocalDate()
}

class Stats(val words: Int, val wpm: Int, val streak: Int)

/** What was dictated: text only, on this device only. Kept by the shared core. */
class History(file: File) {
    /** Called after every change. */
    var onChange: (() -> Unit)? = null
    private val history = Core.historyOpen(file.path.toByteArray())

    fun add(text: String, lang: String, app: String, ms: Long) = changed(Core.historyAdd(history, text.toByteArray(), lang.toByteArray(), app.toByteArray(), ms))

    /** Newest first. */
    fun list(search: String = "", limit: Int = 1000): List<Entry> {
        val a = Core.parse(Core.historyList(history, search.toByteArray(), limit)).getJSONArray("entries")
        return List(a.length()) { a.getJSONObject(it).run { Entry(getLong("id"), getLong("time"), getString("text"), optString("app")) } }
    }

    fun delete(id: Long) = changed(Core.historyDelete(history, id))

    fun clear() = changed(Core.historyClear(history))

    fun stats(): Stats {
        val offset = TimeZone.getDefault().getOffset(System.currentTimeMillis()) / 60_000
        return Core.parse(Core.historyStats(history, offset)).run { Stats(getInt("words"), getInt("wpm"), getInt("streak")) }
    }

    private fun changed(answer: ByteArray) {
        Core.parse(answer)
        onChange?.invoke()
    }
}

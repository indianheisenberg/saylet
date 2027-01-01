package app.saylet

import java.io.File
import java.io.IOException
import org.json.JSONObject

class Language(val code: String, val name: String, val builtIn: Boolean)

class ModelFile(val name: String, val bytes: Long, val url: String)

/** The shared Rust core (core/include/saylet_core.h). Its calls block: use them off the main thread. */
class Core(modelsFolder: File, threads: Int) {
    private val engine = open(modelsFolder.path.toByteArray(), threads)

    fun missing(langs: List<String>): List<ModelFile> {
        val files = parse(missing(engine, langs.csv())).getJSONArray("files")
        return List(files.length()) { files.getJSONObject(it).run { ModelFile(getString("name"), getLong("bytes"), getString("url")) } }
    }

    fun install(name: String, gz: File) { parse(install(engine, name.toByteArray(), gz.path.toByteArray())) }

    fun prepare(langs: List<String>) { parse(prepare(engine, langs.csv())) }

    class Result(val text: String, val lang: String, val undo: Boolean)

    /** A dictation while it is spoken. begin and push return at once, finish waits for the text. */
    inner class Session(langs: List<String>, dictionary: String, flags: Int) : AutoCloseable {
        private var session = begin(engine, langs.csv(), dictionary.toByteArray(), flags)

        @Synchronized fun push(pcm: ShortArray, n: Int) { if (session != 0L) push(session, pcm, n) }

        @Synchronized fun finish(): Result {
            check(session != 0L)
            return parse(finish(session)).run { Result(getString("text"), getString("lang"), getBoolean("undo")) }
        }

        @Synchronized override fun close() { if (session != 0L) end(session); session = 0 }
    }

    companion object {
        const val REMOVE_FILLERS = 1
        const val SPOKEN_COMMANDS = 2
        const val LATIN = 4

        init { System.loadLibrary("saylet") }

        val languages: List<Language> by lazy {
            val l = parse(languages()).getJSONArray("languages")
            List(l.length()) { l.getJSONObject(it).run { Language(getString("code"), getString("name"), getBoolean("built_in")) } }
        }

        fun name(code: String) = languages.find { it.code == code }?.name ?: code

        /** Cores faster than the slowest kind: more threads than that make it slower. */
        fun fastCores(): Int {
            val all = Runtime.getRuntime().availableProcessors()
            val speeds = (0 until all).mapNotNull {
                runCatching { File("/sys/devices/system/cpu/cpu$it/cpufreq/cpuinfo_max_freq").readText().trim().toLong() }.getOrNull()
            }
            val fast = speeds.count { it > (speeds.minOrNull() ?: 0) }
            return (if (fast > 0) fast else all).coerceIn(1, 4)
        }

        private fun List<String>.csv() = joinToString(",").toByteArray()

        internal fun parse(answer: ByteArray): JSONObject {
            val o = JSONObject(String(answer))
            if (o.has("error")) throw IOException(o.getString("error"))
            return o
        }

        @JvmStatic private external fun open(dir: ByteArray, threads: Int): Long
        @JvmStatic private external fun languages(): ByteArray
        @JvmStatic private external fun missing(engine: Long, langs: ByteArray): ByteArray
        @JvmStatic private external fun install(engine: Long, name: ByteArray, path: ByteArray): ByteArray
        @JvmStatic private external fun prepare(engine: Long, langs: ByteArray): ByteArray
        @JvmStatic private external fun begin(engine: Long, langs: ByteArray, dictionary: ByteArray, flags: Int): Long
        @JvmStatic private external fun push(session: Long, pcm: ShortArray, n: Int)
        @JvmStatic private external fun finish(session: Long): ByteArray
        @JvmStatic private external fun end(session: Long)
        @JvmStatic external fun historyOpen(path: ByteArray): Long
        @JvmStatic external fun historyAdd(history: Long, text: ByteArray, lang: ByteArray, app: ByteArray, ms: Long): ByteArray
        @JvmStatic external fun historyList(history: Long, query: ByteArray, limit: Int): ByteArray
        @JvmStatic external fun historyDelete(history: Long, id: Long): ByteArray
        @JvmStatic external fun historyClear(history: Long): ByteArray
        @JvmStatic external fun historyStats(history: Long, offset: Int): ByteArray
        @JvmStatic external fun updateFind(release: ByteArray, asset: ByteArray, version: ByteArray): ByteArray
        @JvmStatic external fun updateVerify(path: ByteArray, signature: ByteArray): ByteArray
    }
}

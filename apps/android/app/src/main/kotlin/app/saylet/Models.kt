package app.saylet

import android.os.Handler
import android.os.Looper
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

/** Puts the speech models in place: from inside the app, else by download when the user added a language. */
class Models(private val app: App) {
    sealed interface State {
        data object Loading : State
        class Downloading(val part: Float) : State
        data object Ready : State
        class Failed(val why: String) : State
    }

    var state: State = State.Loading
        private set(v) { field = v; listeners.toList().forEach { it() } }
    val listeners = mutableListOf<() -> Unit>()

    val core by lazy { Core(File(app.noBackupFilesDir, "models"), Core.fastCores()) }
    private val main = Handler(Looper.getMainLooper())
    /** Everything the engine does happens here, one after the other. */
    val work = Executors.newSingleThreadExecutor { r ->
        Thread({ android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_URGENT_DISPLAY); r.run() }, "engine")
    }
    private val net = Executors.newSingleThreadExecutor()
    @Volatile private var round = 0

    /** Installs and loads what the chosen languages need. Call again after changing them. */
    fun load() {
        val mine = ++round
        val langs = app.settings.languages
        state = State.Loading
        work.execute {
            attempt(mine) {
                var missing = core.missing(langs)
                for (f in missing) {
                    val gz = File(app.cacheDir, f.name)
                    try {
                        app.assets.open("models/${f.name}.bin").use { from -> gz.outputStream().use { from.copyTo(it) } }
                        core.install(f.name, gz)
                    } catch (_: java.io.FileNotFoundException) { // not one of the languages inside the app
                    } finally { gz.delete() }
                }
                missing = core.missing(langs)
                if (missing.isEmpty()) prepare(mine, langs) else net.execute { download(mine, langs, missing) }
            }
        }
    }

    /** Lets go of memory. The next dictation loads what it needs again. */
    fun release() = work.execute { runCatching { core.prepare(emptyList()) } }

    private fun prepare(mine: Int, langs: List<String>) {
        core.prepare(langs)
        set(mine, State.Ready)
    }

    private fun download(mine: Int, langs: List<String>, files: List<ModelFile>) = attempt(mine) {
        val total = files.sumOf { it.bytes }.coerceAtLeast(1)
        var before = 0L
        for (f in files) {
            val gz = File(app.cacheDir, f.name)
            try {
                fetch(f.url, gz) { got ->
                    if (mine != round) throw IOException("stopped")
                    set(mine, State.Downloading((before + got).toFloat() / total))
                }
                work.submit { core.install(f.name, gz) }.get()
            } catch (e: java.util.concurrent.ExecutionException) {
                throw e.cause ?: e
            } finally { gz.delete() }
            before += f.bytes
        }
        work.execute { attempt(mine) { prepare(mine, langs) } }
    }

    private fun attempt(mine: Int, body: () -> Unit) {
        try { body() } catch (e: Exception) {
            val why = when (e) {
                is java.net.UnknownHostException, is java.net.SocketException, is java.net.SocketTimeoutException -> "The language couldn't be downloaded. Check your internet connection."
                else -> e.message ?: "Something went wrong"
            }
            set(mine, State.Failed(why))
        }
    }

    private fun set(mine: Int, s: State) = main.post { if (mine == round) state = s }

    companion object {
        /** Downloads to a file. `progress` gets the bytes so far, a few times per second at most. */
        fun fetch(url: String, to: File, progress: (Long) -> Unit) {
            val c = URL(url).openConnection() as HttpURLConnection
            c.connectTimeout = 15_000
            c.readTimeout = 30_000
            // Android's own would tell the phone's model
            c.setRequestProperty("User-Agent", "Saylet")
            try {
                if (c.responseCode != 200) throw IOException("The download failed (${c.responseCode})")
                c.inputStream.use { from ->
                    to.outputStream().use { out ->
                        val buffer = ByteArray(64 * 1024)
                        var got = 0L
                        var told = 0L
                        while (true) {
                            val n = from.read(buffer)
                            if (n < 0) break
                            out.write(buffer, 0, n)
                            got += n
                            val now = System.nanoTime()
                            if (now - told > 200_000_000) { told = now; progress(got) }
                        }
                    }
                }
            } finally { c.disconnect() }
        }
    }
}

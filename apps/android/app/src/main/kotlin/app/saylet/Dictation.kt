package app.saylet

import android.Manifest
import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper

/** One dictation after the other: microphone, engine, text. */
class Dictation(private val app: App) {
    enum class Phase { IDLE, LISTENING, HANDS_FREE, WORKING }

    /** Where the button is shown and the text goes. */
    interface Screen {
        fun show(phase: Phase)
        fun level(level: Float)
        fun say(message: String)
        /** The name of the app that has the cursor. */
        val target: String
        /** False when there is nowhere to put it. */
        fun insert(text: String): Boolean
        /** Takes the last dictated text away again. */
        fun scratch()
    }

    var screen: Screen? = null
    var phase = Phase.IDLE
        private set(v) { field = v; screen?.show(v) }

    /** Tests, which have no voice, put a recording here: it is heard instead of the microphone, at the same pace. */
    var instead: ShortArray? = null
    private var givenUpTo = 0

    private val main = Handler(Looper.getMainLooper())
    private val recorder = Recorder(app).apply { onLevel = { screen?.level(it) } }
    private val limit = Runnable { finish() }
    private var session: Core.Session? = null

    /** False when it can't: the reason was shown. */
    fun start(): Boolean {
        if (phase != Phase.IDLE) return false
        val problem = when (val s = app.models.state) {
            is Models.State.Failed -> s.why
            is Models.State.Downloading -> "Still downloading the language"
            Models.State.Loading -> "Getting ready, one moment"
            Models.State.Ready -> null
        }
        if (app.checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) return refuse("Open Saylet and allow the microphone")
        if (problem != null) return refuse(problem)
        phase = Phase.LISTENING
        val s = app.models.core.Session(app.settings.languages, app.settings.words(), app.settings.flags)
        session = s
        val given = instead
        givenUpTo = 0
        val heard: (ShortArray, Int) -> Unit = if (given == null) s::push else { _, n -> give(s, given, n) }
        recorder.start(heard) { why ->
            if (listening) { cancel(); screen?.say(why) }
        }
        main.postDelayed(limit, MAX_MS)
        return true
    }

    private val listening get() = phase == Phase.LISTENING || phase == Phase.HANDS_FREE

    private fun refuse(why: String): Boolean { screen?.say(why); return false }

    fun handsFree() { if (phase == Phase.LISTENING) phase = Phase.HANDS_FREE }

    fun cancel() {
        if (!listening) return
        main.removeCallbacks(limit)
        recorder.discard()
        session?.let { app.models.work.execute(it::close) } // it may be in the middle of a sentence
        session = null
        phase = Phase.IDLE
    }

    fun finish() {
        if (!listening) return
        main.removeCallbacks(limit)
        phase = Phase.WORKING
        val s = session ?: return ended()
        session = null
        recorder.stop { ms ->
            val given = instead
            if (ms == null && given == null) {
                app.models.work.execute(s::close)
                return@stop ended("The microphone is off or used by another app")
            }
            app.models.work.execute {
                if (given != null) while (givenUpTo < given.size) give(s, given, 1600)
                val r = runCatching { s.use { it.finish() } }
                main.post {
                    r.onFailure { ended(it.message ?: "Something went wrong") }
                    r.onSuccess { deliver(it, ms ?: 0) }
                }
            }
        }
    }

    private fun give(s: Core.Session, from: ShortArray, n: Int) {
        val part = from.copyOfRange(givenUpTo, minOf(from.size, givenUpTo + n))
        givenUpTo += part.size
        s.push(part, part.size)
    }

    private fun ended(message: String? = null) {
        phase = Phase.IDLE
        if (message != null) screen?.say(message)
    }

    private fun deliver(r: Core.Result, ms: Long) {
        ended()
        when {
            r.undo -> screen?.scratch()
            r.text.isEmpty() -> screen?.say("Didn't catch that")
            else -> {
                val target = screen?.target ?: ""
                val typed = screen?.insert(r.text) ?: false
                val keep = app.settings.keepHistory && runCatching { app.history.add(r.text, r.lang, target, ms) }.isSuccess // or the storage is full
                if (!typed) {
                    if (!keep) app.copy(r.text)
                    screen?.say(if (keep) "No text field here. Your words are in Saylet's history" else "No text field here. Your words are copied")
                }
                app.updater.checkSometimes()
            }
        }
    }

    companion object {
        private const val MAX_MS = 10 * 60_000L
    }
}

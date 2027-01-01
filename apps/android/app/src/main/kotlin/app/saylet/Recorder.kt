package app.saylet

import android.annotation.SuppressLint
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Handler
import android.os.Looper
import kotlin.math.log10
import kotlin.math.sqrt

/** Records the microphone, mono at 16 kHz, on a thread of its own. */
class Recorder(private val app: App) {
    /** Loudness, 0 to 1, about 20 times per second. On the main thread. */
    var onLevel: ((Float) -> Unit)? = null

    private val main = Handler(Looper.getMainLooper())
    private var current: Take? = null
    private val focus = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_EXCLUSIVE)
        .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ASSISTANT).setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build())
        .build()

    /** `heard` gets every piece of sound, on the recording thread. */
    fun start(heard: (ShortArray, Int) -> Unit, failed: (String) -> Unit) {
        // music would be heard as well
        app.getSystemService(AudioManager::class.java).requestAudioFocus(focus)
        current = Take(heard, failed).also { it.start() }
    }

    /** Stops, and says on the main thread when the last sound was heard and how long it was, or null for plain silence. It listens a moment longer first, for the end of the last word. */
    fun stop(done: (Long?) -> Unit) = end(TAIL_MS, done)

    fun discard() = end(0) {}

    private fun end(tail: Long, done: (Long?) -> Unit) {
        app.getSystemService(AudioManager::class.java).abandonAudioFocusRequest(focus)
        val take = current ?: return
        current = null
        take.done = done
        main.postDelayed({ take.running = false }, tail)
    }

    private inner class Take(val heard: (ShortArray, Int) -> Unit, val failed: (String) -> Unit) : Thread("microphone") {
        @Volatile var running = true
        @Volatile var done: ((Long?) -> Unit)? = null
        private var samples = 0L
        private var silent = true

        override fun run() {
            android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_AUDIO)
            val problem = try { record() } catch (e: Exception) { "The microphone couldn't be started" }
            // waits for stop() when the microphone gave up by itself
            main.post { if (problem != null && done == null) failed(problem) else done?.invoke(if (silent && samples > 0) null else samples * 1000 / RATE) }
        }

        @SuppressLint("MissingPermission") // Dictation asks before it starts
        private fun record(): String? {
            val size = maxOf(AudioRecord.getMinBufferSize(RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT), RATE / 2)
            val mic = AudioRecord(MediaRecorder.AudioSource.VOICE_RECOGNITION, RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT, size)
            try {
                if (mic.state != AudioRecord.STATE_INITIALIZED) return "The microphone couldn't be started"
                mic.startRecording()
                if (mic.recordingState != AudioRecord.RECORDSTATE_RECORDING) return "Another app is using the microphone"
                val chunk = ShortArray(RATE / 20)
                while (running) {
                    val got = mic.read(chunk, 0, chunk.size)
                    if (got < 0) return "The microphone stopped working"
                    samples += got
                    // Android gives nothing but zeros when the microphone is switched off for all apps or taken by a call
                    if (silent) for (i in 0 until got) if (chunk[i] != 0.toShort()) { silent = false; break }
                    heard(chunk, got)
                    val level = level(chunk, got)
                    main.post { if (current === this) onLevel?.invoke(level) }
                }
                return null
            } finally { mic.release() }
        }
    }

    companion object {
        const val RATE = 16_000
        private const val TAIL_MS = 150L

        fun level(pcm: ShortArray, n: Int): Float {
            var sum = 0.0
            for (i in 0 until n) { val v = pcm[i] / 32768.0; sum += v * v }
            val rms = sqrt(sum / maxOf(1, n)).toFloat()
            return ((20 * log10(maxOf(rms, 1e-6f)) + 55) / 40).coerceIn(0f, 1f) // -55 to -15 dB
        }
    }
}

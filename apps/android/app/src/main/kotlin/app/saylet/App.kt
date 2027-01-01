package app.saylet

import android.app.Application
import android.content.ComponentCallbacks2

/** Holds what the floating button and the app's own screens share. Everything here belongs to the main thread. */
class App : Application() {
    lateinit var settings: Settings private set
    lateinit var history: History private set
    lateinit var models: Models private set
    lateinit var dictation: Dictation private set
    lateinit var updater: Updater private set

    /** The floating button's service, while the user has it turned on. */
    var bubble: BubbleService? = null

    override fun onCreate() {
        super.onCreate()
        settings = Settings(this)
        history = History(noBackupFilesDir.resolve("history"))
        models = Models(this)
        dictation = Dictation(this)
        updater = Updater(this)
        models.load()
    }

    fun copy(text: String) = getSystemService(android.content.ClipboardManager::class.java)
        .setPrimaryClip(android.content.ClipData.newPlainText("Saylet", text))

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        // with the button on, being ready at once matters more
        if (level >= ComponentCallbacks2.TRIM_MEMORY_BACKGROUND && bubble == null) models.release()
    }
}

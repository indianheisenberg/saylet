package app.saylet

import android.os.Handler
import android.os.Looper
import java.io.File
import java.util.concurrent.Executors

/**
 * Looks for new versions on GitHub. Sends nothing about the user. The browser downloads a new version and Android
 * installs it, only when it is signed with the same key as this one. Saylet doesn't do that itself, because Play Protect
 * distrusts an app that has an Accessibility service and can also install apps. The copy from Google Play never looks.
 */
class Updater(private val app: App) {
    class Update(val version: String, val url: String)

    var available: Update? = null
        private set(v) { field = v; listeners.toList().forEach { it() } }
    val listeners = mutableListOf<() -> Unit>()

    private val main = Handler(Looper.getMainLooper())
    private val net = Executors.newSingleThreadExecutor()

    /** Once a day at most, and not when the user turned it off. */
    fun checkSometimes() {
        if (!BuildConfig.PLAY && app.settings.checkForUpdates && System.currentTimeMillis() - app.settings.lastUpdateCheck > 24 * 3600_000L) check()
    }

    /** `answer`: gets a sentence when there is nothing to install. */
    fun check(answer: (String) -> Unit = {}) {
        app.settings.lastUpdateCheck = System.currentTimeMillis()
        net.execute {
            val r = runCatching {
                val file = File(app.cacheDir, "release.json")
                try {
                    Models.fetch(LATEST, file) {}
                    Core.parse(Core.updateFind(file.readBytes(), ASSET.toByteArray(), BuildConfig.VERSION_NAME.toByteArray()))
                } finally { file.delete() }
            }
            main.post {
                r.onFailure { answer("Couldn't look for a new version. Check your internet connection.") }
                r.onSuccess {
                    available = if (it.has("version")) Update(it.getString("version"), it.getString("url")) else null
                    if (available == null) answer("You have the newest version")
                }
            }
        }
    }

    companion object {
        const val ASSET = "Saylet-android.apk"
        private const val LATEST = "https://api.github.com/repos/indianheisenberg/saylet/releases/latest"
    }
}

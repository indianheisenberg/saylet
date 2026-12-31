package app.saylet

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.os.Build
import android.os.Handler
import android.os.Looper
import java.io.File
import java.util.concurrent.Executors

/** Looks for new versions on GitHub and installs one when the user asks. Sends nothing about the user. */
class Updater(private val app: App) {
    sealed interface State {
        data object None : State
        class Available(val version: String, val url: String, val signatureUrl: String, val bytes: Long) : State
        class Fetching(val part: Float) : State
        data object Installing : State
        class Failed(val why: String) : State
    }

    var state: State = State.None
        private set(v) { field = v; listeners.toList().forEach { it() } }
    val listeners = mutableListOf<() -> Unit>()

    private val main = Handler(Looper.getMainLooper())
    private val net = Executors.newSingleThreadExecutor()

    /** Once a day at most, and not when the user turned it off. */
    fun checkSometimes() {
        if (app.settings.checkForUpdates && System.currentTimeMillis() - app.settings.lastUpdateCheck > 24 * 3600_000L) check()
    }

    /** `answer`: gets a sentence when there is nothing to install. */
    fun check(answer: (String) -> Unit = {}) {
        if (state is State.Fetching || state is State.Installing) return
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
                    if (it.has("version")) state = State.Available(it.getString("version"), it.getString("url"), it.getString("signature_url"), it.optLong("bytes"))
                    else { state = State.None; answer("You have the newest version") }
                }
            }
        }
    }

    fun install(update: State.Available) {
        state = State.Fetching(0f)
        net.execute {
            val apk = File(app.cacheDir, ASSET)
            val sig = File(app.cacheDir, "$ASSET.sig")
            val r = runCatching {
                try {
                    Models.fetch(update.signatureUrl, sig) {}
                    Models.fetch(update.url, apk) { got -> main.post { state = State.Fetching(got.toFloat() / maxOf(got, update.bytes)) } }
                    Core.parse(Core.updateVerify(apk.path.toByteArray(), sig.readBytes()))
                    main.post { state = State.Installing }
                    hand(apk)
                } finally { apk.delete(); sig.delete() }
            }
            r.onFailure { e -> main.post { state = State.Failed(e.message ?: "The update couldn't be installed") } }
        }
    }

    private fun hand(apk: File) {
        val installer = app.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
        params.setAppPackageName(app.packageName)
        if (Build.VERSION.SDK_INT >= 31) params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
        installer.openSession(installer.createSession(params)).use { s ->
            s.openWrite("saylet", 0, apk.length()).use { out ->
                apk.inputStream().use { it.copyTo(out) }
                s.fsync(out)
            }
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0
            s.commit(PendingIntent.getBroadcast(app, 0, Intent(app, InstallReceiver::class.java), flags).intentSender)
        }
    }

    fun ended(problem: String?) { state = if (problem == null) State.None else State.Failed(problem) }

    companion object {
        const val ASSET = "Saylet-android.apk"
        private const val LATEST = "https://api.github.com/repos/indianheisenberg/saylet/releases/latest"
    }
}

/** What Android says about an installation: mostly that the user has to confirm it. */
class InstallReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val app = context.applicationContext as App
        when (intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                val confirm = if (Build.VERSION.SDK_INT >= 33) intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
                else @Suppress("DEPRECATION") intent.getParcelableExtra(Intent.EXTRA_INTENT)
                confirm?.let { context.startActivity(it.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
            }
            PackageInstaller.STATUS_SUCCESS -> app.updater.ended(null)
            PackageInstaller.STATUS_FAILURE_ABORTED -> app.updater.ended("The update was cancelled")
            else -> app.updater.ended("The update couldn't be installed")
        }
    }
}

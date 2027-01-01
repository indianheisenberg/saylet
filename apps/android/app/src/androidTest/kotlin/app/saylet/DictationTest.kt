package app.saylet

import android.Manifest
import android.app.UiAutomation
import android.content.Intent
import android.graphics.Rect
import android.media.AudioManager
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.text.InputType
import android.util.Log
import android.view.InputDevice
import android.view.MotionEvent
import android.view.ViewGroup
import android.widget.EditText
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.Configurator
import androidx.test.uiautomator.UiDevice
import androidx.test.uiautomator.UiObject2
import androidx.test.uiautomator.Until
import java.nio.ByteBuffer
import java.nio.ByteOrder
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

/** The app as a person uses it: real touches on the real button, over real apps. Only the voice is a recording. */
@RunWith(AndroidJUnit4::class)
class DictationTest {
    private val test = InstrumentationRegistry.getInstrumentation()
    private val app = test.targetContext.applicationContext as App
    private lateinit var auto: UiAutomation
    private lateinit var device: UiDevice

    @Before fun setUp() {
        // without this flag Android turns every accessibility service off during a test
        Configurator.getInstance().uiAutomationFlags = UiAutomation.FLAG_DONT_SUPPRESS_ACCESSIBILITY_SERVICES
        auto = test.getUiAutomation(UiAutomation.FLAG_DONT_SUPPRESS_ACCESSIBILITY_SERVICES)
        device = UiDevice.getInstance(test)
        auto.grantRuntimePermission(app.packageName, Manifest.permission.RECORD_AUDIO)
        shell("settings put secure enabled_accessibility_services app.saylet/app.saylet.BubbleService")
        shell("settings put secure accessibility_enabled 1")
        until("the service runs") { app.bubble != null }
        until("the models are ready", 90_000) { app.models.state == Models.State.Ready }
        test.runOnMainSync {
            app.dictation.instead = voice()
            app.settings.languages = listOf("en")
            app.settings.keepHistory = true
            app.history.clear()
        }
    }

    @After fun tearDown() {
        test.runOnMainSync { app.dictation.cancel() }
        device.pressHome()
    }

    @Test fun holdingTypesIntoAnotherApp() {
        app.startActivity(Intent(Intent.ACTION_INSERT).setType("vnd.android.cursor.dir/contact").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK))
        // some versions offer to add an account first
        device.wait(Until.findObject(By.text(java.util.regex.Pattern.compile("cancel", java.util.regex.Pattern.CASE_INSENSITIVE))), 5000)?.click()
        val field = device.wait(Until.findObject(By.clazz(EditText::class.java)), 15_000)
        if (field == null) shot("failed-contacts")
        assertNotNull("a text field in Contacts", field)
        val other = field.applicationPackage
        assertTrue(other, other != app.packageName)
        field.click()
        val at = button("Dictate")
        shot("contacts")
        touch(MotionEvent.ACTION_DOWN, at)
        SystemClock.sleep(900)
        shot("holding")
        // Android must let the button hear while another app is in front
        val recordings = app.getSystemService(AudioManager::class.java).activeRecordingConfigurations
        assertTrue("the microphone is on", recordings.isNotEmpty())
        assertFalse("Android silenced the microphone", recordings.any { it.isClientSilenced })
        touch(MotionEvent.ACTION_UP, at)
        until("the words are in $other", 20_000) { typed(other).contains(WORDS, ignoreCase = true) }
        shot("typed")
        until("the history has it") { app.history.list().size == 1 }
        val entry = app.history.list().single()
        assertTrue(entry.text, entry.text.contains(WORDS, ignoreCase = true))
        assertTrue("the app's name is kept", entry.app.isNotEmpty())
        assertFalse("the microphone is off again", app.getSystemService(AudioManager::class.java).activeRecordingConfigurations.isNotEmpty())
    }

    @Test fun doubleTapListensUntilTheNextTap() {
        openSaylet()
        trial().click()
        val at = button("Dictate")
        tap(at); SystemClock.sleep(80); tap(at)
        SystemClock.sleep(500)
        assertEquals(Dictation.Phase.HANDS_FREE, app.dictation.phase)
        shot("hands-free")
        val pill = device.findObject(By.desc("Stop and type")).visibleBounds
        tap(pill.centerX() to pill.centerY())
        until("the words are typed", 20_000) { trial().text.orEmpty().contains(WORDS, ignoreCase = true) }

        // again, and cancelled with the cross
        val before = trial().text
        val again = button("Dictate")
        tap(again); SystemClock.sleep(80); tap(again)
        SystemClock.sleep(500)
        val wide = device.findObject(By.desc("Stop and type")).visibleBounds
        tap(wide.left + 30 to wide.centerY())
        SystemClock.sleep(1500)
        assertEquals(Dictation.Phase.IDLE, app.dictation.phase)
        assertEquals(before, trial().text)
        assertEquals(1, app.history.list().size)
    }

    /** How long the person waits when they let go after 11 seconds of speaking. */
    @Test fun theTextIsReadySoon() {
        openSaylet()
        trial().click()
        val at = button("Dictate")
        touch(MotionEvent.ACTION_DOWN, at)
        SystemClock.sleep(app.dictation.instead!!.size * 1000L / Recorder.RATE + 300)
        touch(MotionEvent.ACTION_UP, at)
        val released = SystemClock.uptimeMillis()
        until("the text is ready", 20_000) { app.history.list().isNotEmpty() }
        val waited = SystemClock.uptimeMillis() - released
        Log.i("SayletTest", "ready $waited ms after letting go")
        assertTrue("$waited ms", waited < 5000)
    }

    @Test fun oneTapOnlyExplains() {
        openSaylet()
        trial().click()
        tap(button("Dictate"))
        assertNotNull(device.wait(Until.findObject(By.textContains("Hold to talk")), 3000))
        shot("one-tap")
        assertEquals(Dictation.Phase.IDLE, app.dictation.phase)
        assertTrue(app.history.list().isEmpty())
    }

    @Test fun passwordFieldsAreLeftAlone() {
        openSaylet()
        val plain = trial()
        plain.click()
        button("Dictate")
        val activity = activity()
        lateinit var secret: EditText
        test.runOnMainSync {
            secret = EditText(activity).apply { inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD; contentDescription = "secret" }
            activity.findViewById<ViewGroup>(android.R.id.content).addView(secret, ViewGroup.LayoutParams(600, 200))
        }
        val password = device.wait(Until.findObject(By.desc("secret")), 5000)
        repeat(5) {
            if (it > 0) {
                plain.click()
                until("the button is back", 5000) { onScreen("Dictate") }
            }
            password.click()
            until("the password field has the cursor", 5000) { secret.isFocused }
            until("no button is over a password", 5000) { !onScreen("Dictate") }
        }
        test.runOnMainSync { assertFalse(app.dictation.screen!!.insert("hello")) }
        test.runOnMainSync { assertEquals("", secret.text.toString()) }
    }

    @Test fun insertsAtTheCursorAndTakesBack() {
        openSaylet()
        trial().click()
        button("Dictate")
        val screen = app.dictation.screen!!
        fun say(s: String) { test.runOnMainSync { assertTrue(screen.insert(s)) }; SystemClock.sleep(600) }
        say("Hello there.")
        say("How are you? 😀")
        assertEquals("Hello there. How are you? 😀", trial().text)
        test.runOnMainSync { screen.scratch() }
        SystemClock.sleep(600)
        assertEquals("Hello there.", trial().text)
        test.runOnMainSync { screen.scratch() } // only one step back
        SystemClock.sleep(600)
        assertEquals("Hello there.", trial().text)
    }

    @Test fun draggingMovesTheButton() {
        openSaylet()
        trial().click()
        val (x, y) = button("Dictate")
        touch(MotionEvent.ACTION_DOWN, x to y)
        for (i in 1..10) { SystemClock.sleep(12); touch(MotionEvent.ACTION_MOVE, x - i * (x - 60) / 10 to y - i * 30) }
        touch(MotionEvent.ACTION_UP, 60 to y - 300)
        SystemClock.sleep(500)
        assertTrue(app.settings.bubbleOnLeft)
        assertTrue("it went to the left", button("Dictate").first < device.displayWidth / 3)
        assertEquals(Dictation.Phase.IDLE, app.dictation.phase)
        test.runOnMainSync { app.settings.bubbleOnLeft = false; app.settings.bubbleHeight = 1f }
    }

    @Test fun dictionaryAndSnippetsApply() {
        test.runOnMainSync { app.settings.dictionary = "fellow Americans => friends"; app.settings.snippets = listOf(Snippet("your country", "Line one\nLine two")) }
        try {
            openSaylet()
            trial().click()
            val at = button("Dictate")
            touch(MotionEvent.ACTION_DOWN, at); SystemClock.sleep(500); touch(MotionEvent.ACTION_UP, at)
            until("the replacements are typed", 20_000) { trial().text.orEmpty().let { "friends" in it && "Line one\nLine two" in it } }
        } finally { test.runOnMainSync { app.settings.dictionary = ""; app.settings.snippets = emptyList() } }
    }

    @Test fun spacesOnlyWhereNeeded() {
        assertTrue(needsSpace('.', "Hello"))
        assertTrue(needsSpace('ी', "नमस्ते"))
        assertTrue(needsSpace('।', "नमस्ते"))
        assertFalse(needsSpace(null, "Hello"))
        assertFalse(needsSpace(' ', "Hello"))
        assertFalse(needsSpace('(', "Hello"))
        assertFalse(needsSpace('a', ", and"))
        assertFalse(needsSpace('你', "好"))
    }

    /** For people to look at: every page, light and dark. */
    @Test fun pictures() {
        test.runOnMainSync {
            app.settings.snippets = listOf(Snippet("my address", "12 Example Street\nSampletown"), Snippet("sign off", "Best wishes,\nSam"))
            app.settings.dictionary = "Saylet\ncube control => kubectl"
            app.settings.languages = listOf("en", "hi")
            listOf("Can we move the meeting to three?", "Remember to buy milk, eggs and some bread on the way home.",
                "The new version is ready. Please try it on your phone and tell me what you think of the button.").forEach { app.history.add(it, "en", "Messages", 4000) }
        }
        try {
            for (dark in listOf(false, true)) {
                shell("cmd uimode night ${if (dark) "yes" else "no"}")
                SystemClock.sleep(1500)
                openSaylet()
                for (p in listOf("Home", "Dictionary", "Snippets", "Languages", "Settings")) {
                    if (dark && p != "Home" && p != "Settings") continue
                    device.wait(Until.findObject(By.text(p)), 5000).click()
                    SystemClock.sleep(700)
                    shot("$p${if (dark) "-dark" else ""}".lowercase())
                }
            }
        } finally {
            shell("cmd uimode night no")
            // as on the first day; the next test turns it on again
            shell("settings put secure enabled_accessibility_services none")
            SystemClock.sleep(1500)
            openSaylet()
            assertNotNull(device.wait(Until.findObject(By.text("Set up Saylet")), 5000))
            SystemClock.sleep(1500)
            shot("setup")
            device.findObject(By.text("Continue")).click()
            assertNotNull(device.wait(Until.findObject(By.textContains("AccessibilityService")), 5000))
            SystemClock.sleep(700)
            shot("accessibility")
            device.findObject(By.text("Not now")).click()
            assertTrue("saying no goes back", device.wait(Until.gone(By.textContains("AccessibilityService")), 5000))
            assertNotNull(device.wait(Until.findObject(By.text("Set up Saylet")), 5000))
            test.runOnMainSync { app.settings.snippets = emptyList(); app.settings.dictionary = "" }
        }
    }

    // MARK: helpers

    private fun openSaylet() {
        app.startActivity(Intent(app, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK))
        assertNotNull(device.wait(Until.findObject(By.pkg(app.packageName).text("Home")), 10_000))
        SystemClock.sleep(500)
    }

    private fun trial(): UiObject2 = device.wait(Until.findObject(By.pkg(app.packageName).clazz(EditText::class.java)), 5000)

    private fun activity(): MainActivity {
        var found: MainActivity? = null
        test.runOnMainSync {
            found = androidx.test.runner.lifecycle.ActivityLifecycleMonitorRegistry.getInstance()
                .getActivitiesInStage(androidx.test.runner.lifecycle.Stage.RESUMED).filterIsInstance<MainActivity>().first()
        }
        return found!!
    }

    private fun typed(pkg: String) = runCatching { device.findObjects(By.pkg(pkg).clazz(EditText::class.java)).joinToString("\n") { it.text ?: "" } }.getOrDefault("")

    private fun button(name: String): Pair<Int, Int> {
        val b = device.wait(Until.findObject(By.desc(name)), 10_000)
        if (b == null) shot("no-button")
        assertNotNull("the button is there", b)
        SystemClock.sleep(700) // until the keyboard has settled
        val r: Rect = device.findObject(By.desc(name)).visibleBounds
        return r.centerX() to r.centerY()
    }

    /** Setting the service info empties the test's own list of windows, which on Android 11 can still hold a button that is gone. */
    private fun onScreen(name: String): Boolean {
        auto.serviceInfo = auto.serviceInfo
        return device.hasObject(By.desc(name))
    }

    private var downAt = 0L
    private fun touch(action: Int, at: Pair<Int, Int>) {
        val now = SystemClock.uptimeMillis()
        if (action == MotionEvent.ACTION_DOWN) downAt = now
        val e = MotionEvent.obtain(downAt, now, action, at.first.toFloat(), at.second.toFloat(), 0).apply { source = InputDevice.SOURCE_TOUCHSCREEN }
        assertTrue(auto.injectInputEvent(e, true))
    }
    private fun tap(at: Pair<Int, Int>) { touch(MotionEvent.ACTION_DOWN, at); SystemClock.sleep(50); touch(MotionEvent.ACTION_UP, at) }

    private fun shell(command: String) = ParcelFileDescriptor.AutoCloseInputStream(auto.executeShellCommand(command)).use { String(it.readBytes()) }
    private fun shot(name: String) = shell("screencap -p /data/local/tmp/shots/$name.png")

    private fun until(what: String, ms: Long = 10_000, done: () -> Boolean) {
        val end = SystemClock.uptimeMillis() + ms
        while (!done()) {
            if (SystemClock.uptimeMillis() > end) { shot("failed-" + what.filter { it.isLetter() }); throw AssertionError("Waited $ms ms until $what. State: ${app.models.state}, ${app.dictation.phase}") }
            SystemClock.sleep(50)
        }
    }

    private fun voice(): ShortArray {
        val b = test.context.assets.open("jfk.wav").use { it.readBytes() }
        val at = String(b, 0, 400, Charsets.ISO_8859_1).indexOf("data") + 8
        return ShortArray((b.size - at) / 2).also { ByteBuffer.wrap(b, at, b.size - at).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer().get(it) }
    }

    companion object { private const val WORDS = "your country can do for you" }
}

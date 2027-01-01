package app.saylet

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.InputMethod
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.res.Configuration
import android.graphics.PixelFormat
import android.graphics.Rect
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.InputType
import android.view.Gravity
import android.view.WindowManager
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityWindowInfo
import android.view.inputmethod.EditorInfo
import android.widget.TextView

/**
 * Shows the floating button while the user can type, and types what they said. It runs as an accessibility service:
 * only those may see that a text field is active and put text into other apps.
 */
class BubbleService : AccessibilityService(), Dictation.Screen, BubbleView.Actions {
    private val app get() = application as App
    private val main = Handler(Looper.getMainLooper())
    private lateinit var windows: WindowManager
    private var bubble: BubbleView? = null
    private var bubbleAt: WindowManager.LayoutParams? = null
    private var note: TextView? = null
    private var ime: Any? = null // an Ime, on Android 13 and later
    private var dragged = false
    private var keyboardTop = 0 // 0: no keyboard on the screen
    private var lastTyped = ""
    private var startedIn = "" // the app the user was in when they began to speak

    private val screenOff = object : BroadcastReceiver() {
        override fun onReceive(c: Context, i: Intent) = app.dictation.finish()
    }

    override fun onServiceConnected() {
        windows = getSystemService(WindowManager::class.java)
        app.bubble = this
        app.dictation.screen = this
        registerReceiver(screenOff, IntentFilter(Intent.ACTION_SCREEN_OFF))
        if (app.models.state is Models.State.Failed) app.models.load()
        look()
    }

    override fun onDestroy() {
        if (app.bubble === this) {
            app.dictation.cancel()
            app.dictation.screen = null
            app.bubble = null
            unregisterReceiver(screenOff)
        }
        main.removeCallbacksAndMessages(null)
        hide()
        hideNote()
        super.onDestroy()
    }

    override fun onInterrupt() {}

    override fun onConfigurationChanged(c: Configuration) {
        super.onConfigurationChanged(c)
        lookSoon()
    }

    // MARK: when to show it

    override fun onAccessibilityEvent(e: AccessibilityEvent) = lookSoon()

    private val lookNow = Runnable { look() }
    private val lookAgain = Runnable { look() }

    private fun lookSoon(ms: Long = 60) {
        main.removeCallbacks(lookNow)
        main.postDelayed(lookNow, ms)
        // Right after a change Android may not know the field yet, and no further event has to follow.
        main.removeCallbacks(lookAgain)
        for (later in longArrayOf(500, 1500)) main.postDelayed(lookAgain, ms + later)
    }

    private fun look() {
        val keyboard = runCatching { getWindows() }.getOrNull()?.find { it.type == AccessibilityWindowInfo.TYPE_INPUT_METHOD }
        keyboardTop = keyboard?.let { w -> Rect().also(w::getBoundsInScreen).top } ?: 0
        if (app.dictation.phase != Dictation.Phase.IDLE || canType(keyboard != null)) show() else hide()
    }

    private fun canType(keyboard: Boolean): Boolean {
        val typed = resources.configuration.run { this.keyboard != Configuration.KEYBOARD_NOKEYS && hardKeyboardHidden == Configuration.HARDKEYBOARDHIDDEN_NO }
        if (!keyboard && !typed) return false
        val field = field()
        if (field != null) return !field.password && (keyboard || field.text)
        return keyboard
    }

    private class Field(val app: String, val text: Boolean, val password: Boolean)

    /** The text field with the cursor, as far as Android tells. */
    private fun field(): Field? {
        if (Build.VERSION.SDK_INT >= 33) (ime as? Ime)?.let { return if (it.currentInputStarted) it.currentInputEditorInfo?.let(::fieldOf) else null }
        val node = focused() ?: return null
        return Field(node.packageName?.toString() ?: "", node.isEditable, node.isPassword)
    }

    private fun fieldOf(info: EditorInfo): Field {
        val kind = info.inputType and InputType.TYPE_MASK_CLASS
        val variation = info.inputType and InputType.TYPE_MASK_VARIATION
        val password = when (kind) {
            InputType.TYPE_CLASS_TEXT -> variation == InputType.TYPE_TEXT_VARIATION_PASSWORD ||
                variation == InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD || variation == InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD
            InputType.TYPE_CLASS_NUMBER -> variation == InputType.TYPE_NUMBER_VARIATION_PASSWORD
            else -> false
        }
        return Field(info.packageName ?: "", info.inputType != InputType.TYPE_NULL, password)
    }

    private fun focused(): AccessibilityNodeInfo? = runCatching { findFocus(AccessibilityNodeInfo.FOCUS_INPUT) }.getOrNull()

    @android.annotation.TargetApi(33)
    override fun onCreateInputMethod(): InputMethod = Ime().also { ime = it }

    @android.annotation.TargetApi(33)
    private inner class Ime : InputMethod(this) {
        override fun onStartInput(attribute: EditorInfo, restarting: Boolean) = lookSoon()
        override fun onFinishInput() = lookSoon()
    }

    // MARK: the button's window

    private fun overlay(w: Int, h: Int, flags: Int = 0) = WindowManager.LayoutParams(
        w, h, WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
        WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
            WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS or flags, PixelFormat.TRANSLUCENT,
    ).apply {
        layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
        title = "Saylet"
    }

    private val dp get() = resources.displayMetrics.density
    private val size get() = (BubbleView.SIZE * dp).toInt()

    private fun screen(): Rect = if (Build.VERSION.SDK_INT >= 30) windows.maximumWindowMetrics.bounds
    else android.graphics.Point().let { @Suppress("DEPRECATION") windows.defaultDisplay.getRealSize(it); Rect(0, 0, it.x, it.y) }

    /** The highest and lowest place for the button's top edge. Above the keyboard it leaves out the row where apps have their send button. */
    private fun range(): IntRange {
        val top = (48 * dp).toInt()
        val bottom = if (keyboardTop > 0) keyboardTop - size - (8 * dp).toInt() else screen().height() - size - (96 * dp).toInt()
        return top..maxOf(top, bottom)
    }

    private fun show() {
        val s = app.settings
        val view = bubble ?: BubbleView(this, this).also { it.phase = app.dictation.phase }
        val at = bubbleAt ?: overlay(size, size)
        if (!dragged) {
            val r = range()
            val free = maxOf(r.first, r.last - (64 * dp).toInt())
            at.gravity = Gravity.TOP or if (s.bubbleOnLeft) Gravity.LEFT else Gravity.RIGHT
            at.x = (8 * dp).toInt()
            // at 1 it rests a little above the keyboard; dragged lower it may touch it
            at.y = if (s.bubbleHeight <= 1) r.first + ((free - r.first) * s.bubbleHeight).toInt() else free + ((r.last - free) * (s.bubbleHeight - 1)).toInt()
        }
        at.width = ((if (view.wide) BubbleView.WIDE else BubbleView.SIZE) * dp).toInt()
        if (bubble == null) {
            runCatching { windows.addView(view, at) }.onSuccess { bubble = view; bubbleAt = at }
        } else windows.updateViewLayout(view, at)
    }

    private fun hide() {
        bubble?.let { windows.removeView(it) }
        bubble = null
        bubbleAt = null
        dragged = false
    }

    override fun drag(dx: Float, dy: Float) {
        val at = bubbleAt ?: return
        dragged = true
        at.x += (if (at.gravity and Gravity.HORIZONTAL_GRAVITY_MASK == Gravity.LEFT) dx else -dx).toInt()
        at.y = (at.y + dy.toInt()).coerceIn(range())
        windows.updateViewLayout(bubble, at)
    }

    override fun drop() {
        val at = bubbleAt ?: return
        val left = at.gravity and Gravity.HORIZONTAL_GRAVITY_MASK == Gravity.LEFT
        val far = at.x + size / 2 > screen().width() / 2
        app.settings.bubbleOnLeft = if (far) !left else left
        val r = range()
        val free = maxOf(r.first, r.last - (64 * dp).toInt())
        app.settings.bubbleHeight = if (at.y <= free) (at.y - r.first) / maxOf(1f, (free - r.first).toFloat()) else 1 + (at.y - free) / maxOf(1f, (r.last - free).toFloat())
        dragged = false
        show()
    }

    // MARK: BubbleView.Actions

    override fun start() = app.dictation.start().also { if (it) startedIn = field()?.app ?: "" }
    override fun handsFree() = app.dictation.handsFree()
    override fun finish() = app.dictation.finish()
    override fun cancel() = app.dictation.cancel()

    // MARK: Dictation.Screen

    override fun show(phase: Dictation.Phase) {
        if (phase != Dictation.Phase.IDLE) hideNote()
        bubble?.phase = phase
        if (bubble != null) show()
        if (phase == Dictation.Phase.IDLE) lookSoon(400)
    }

    override fun level(level: Float) { bubble?.level(level) }

    override fun say(message: String) {
        hideNote()
        val at = bubbleAt
        val view = TextView(this).apply {
            text = message
            textSize = 14f
            typeface = Look.text(context, 500)
            setTextColor(0xFFFFFFFF.toInt())
            background = Look.round(0xFF1A1A1A.toInt(), 14 * dp, 0x66FFFFFF, dp)
            val p = (12 * dp).toInt()
            setPadding(p, p * 3 / 4, p, p * 3 / 4)
            maxWidth = (260 * dp).toInt()
            setOnClickListener { hideNote() } // and screen readers only see windows that can be touched
            accessibilityLiveRegion = TextView.ACCESSIBILITY_LIVE_REGION_ASSERTIVE
        }
        val place = overlay(WindowManager.LayoutParams.WRAP_CONTENT, WindowManager.LayoutParams.WRAP_CONTENT)
        if (at != null) {
            place.gravity = at.gravity
            place.x = at.x + at.width + (8 * dp).toInt()
            place.y = at.y + (6 * dp).toInt()
        } else {
            place.gravity = Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL
            place.y = (120 * dp).toInt()
        }
        runCatching { windows.addView(view, place) }.onSuccess { note = view }
        main.postDelayed(hideNoteLater, 3000)
    }

    private val hideNoteLater = Runnable { hideNote() }

    private fun hideNote() {
        main.removeCallbacks(hideNoteLater)
        note?.let { windows.removeView(it) }
        note = null
    }

    override val target: String get() {
        val name = field()?.app ?: return ""
        return runCatching { packageManager.getApplicationLabel(packageManager.getApplicationInfo(name, 0)).toString() }.getOrDefault("")
    }

    override fun insert(text: String): Boolean {
        val field = field()
        // never into another app than the one it was said for
        if (field == null || field.password || (startedIn.isNotEmpty() && field.app != startedIn)) return false
        if (Build.VERSION.SDK_INT >= 33) (ime as? Ime)?.let { ime ->
            val c = ime.currentInputConnection
            if (ime.currentInputStarted && c != null) {
                val around = c.getSurroundingText(1, 0, 0)
                val before = around?.run { this.text.getOrNull(minOf(selectionStart, selectionEnd) - 1) }
                val typed = if (needsSpace(before, text)) " $text" else text
                c.commitText(typed, 1, null)
                lastTyped = typed
                return true
            }
        }
        val node = focused()?.takeIf { it.isEditable && !it.isPassword } ?: return false
        val now = content(node)
        val (from, to) = selection(node, now)
        val typed = if (needsSpace(now.getOrNull(from - 1), text)) " $text" else text
        if (!put(node, now.replaceRange(from, to, typed), from + typed.length)) return false
        lastTyped = typed
        return true
    }

    override fun scratch() {
        val last = lastTyped
        lastTyped = ""
        if (last.isNotEmpty() && takeBack(last)) return
        say("Nothing to take back")
    }

    /** Only when it still stands right before the cursor. */
    private fun takeBack(last: String): Boolean {
        if (Build.VERSION.SDK_INT >= 33) (ime as? Ime)?.let { ime ->
            val c = ime.currentInputConnection
            if (ime.currentInputStarted && c != null) {
                val around = c.getSurroundingText(last.length, 0, 0) ?: return false
                if (around.selectionStart != around.selectionEnd || !around.text.substring(0, around.selectionStart).endsWith(last)) return false
                c.deleteSurroundingText(last.length, 0)
                return true
            }
        }
        val node = focused()?.takeIf { it.isEditable } ?: return false
        val now = content(node)
        val (from, to) = selection(node, now)
        if (from != to || !now.substring(0, from).endsWith(last)) return false
        return put(node, now.removeRange(from - last.length, from), from - last.length)
    }

    // Before Android 13 the whole text of the field is set again. That leaves the clipboard alone, which pasting wouldn't.

    private fun content(node: AccessibilityNodeInfo) = if (node.isShowingHintText) "" else node.text?.toString() ?: ""

    private fun selection(node: AccessibilityNodeInfo, text: String): Pair<Int, Int> {
        val (a, b) = node.textSelectionStart to node.textSelectionEnd
        if (a < 0 || b < 0) return text.length to text.length
        return minOf(a, b).coerceAtMost(text.length) to maxOf(a, b).coerceAtMost(text.length)
    }

    private fun put(node: AccessibilityNodeInfo, text: String, cursor: Int): Boolean {
        val set = Bundle().apply { putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, text) }
        if (!node.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, set)) return false
        node.performAction(AccessibilityNodeInfo.ACTION_SET_SELECTION, Bundle().apply {
            putInt(AccessibilityNodeInfo.ACTION_ARGUMENT_SELECTION_START_INT, cursor)
            putInt(AccessibilityNodeInfo.ACTION_ARGUMENT_SELECTION_END_INT, cursor)
        })
        return true
    }
}

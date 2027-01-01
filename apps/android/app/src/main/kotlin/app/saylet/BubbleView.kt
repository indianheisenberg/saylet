package app.saylet

import android.animation.ValueAnimator
import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.os.Bundle
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityNodeInfo.AccessibilityAction
import app.saylet.Dictation.Phase
import kotlin.math.hypot
import kotlin.math.sin

/**
 * The floating button. Hold it to talk, or double-tap it to keep listening until the next tap. While it keeps
 * listening it is a wider pill with a cross to cancel. Dragging it before talking moves it.
 */
@SuppressLint("ViewConstructor")
class BubbleView(context: Context, private val actions: Actions) : View(context) {
    interface Actions {
        fun start(): Boolean
        fun handsFree()
        fun finish()
        fun cancel()
        fun say(message: String)
        fun drag(dx: Float, dy: Float)
        fun drop()
    }

    var phase = Phase.IDLE
        set(v) {
            if (field == v) return
            field = v
            leaving = false
            if (v == Phase.IDLE || v == Phase.LISTENING) levels.fill(0f)
            contentDescription = when (v) {
                Phase.IDLE -> "Dictate"
                Phase.LISTENING, Phase.HANDS_FREE -> "Stop and type"
                Phase.WORKING -> "Writing"
            }
            invalidate()
        }

    /** The pill's cross is at its left end. */
    val wide get() = phase == Phase.HANDS_FREE

    private val dp = resources.displayMetrics.density
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val box = RectF()
    private val levels = FloatArray(BARS)
    private val slop = ViewConfiguration.get(context).scaledTouchSlop * 1.5f
    private val still = !ValueAnimator.areAnimatorsEnabled()

    private var downX = 0f
    private var downY = 0f
    private var lastX = 0f
    private var lastY = 0f
    private var pressed = false
    private var dragging = false
    private var talking = false // held long enough to count as talking
    private var leaving = false // slid off: letting go cancels
    private var stopping = false // this touch is the tap that ends hands-free listening
    private var tapped = false // one short tap so far; still listening in case a second follows

    private val held = Runnable {
        talking = true
        performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
        invalidate()
    }
    private val onlyOneTap = Runnable {
        tapped = false
        actions.cancel()
        actions.say("Hold to talk, or double-tap to keep listening")
    }

    init {
        contentDescription = "Dictate"
        elevation = 0f
    }

    fun level(l: Float) {
        levels.copyInto(levels, 0, 1)
        levels[BARS - 1] = l
        invalidate()
    }

    override fun onMeasure(w: Int, h: Int) = setMeasuredDimension(((if (wide) WIDE else SIZE) * dp).toInt(), (SIZE * dp).toInt())

    @SuppressLint("ClickableViewAccessibility") // performClick is there for accessibility services
    override fun onTouchEvent(e: MotionEvent): Boolean {
        when (e.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                downX = e.rawX; downY = e.rawY; lastX = downX; lastY = downY
                pressed = true; dragging = false; talking = false; leaving = false; stopping = false
                when {
                    phase == Phase.HANDS_FREE -> stopping = true
                    tapped && phase == Phase.LISTENING -> {
                        removeCallbacks(onlyOneTap)
                        tapped = false
                        stopping = false
                        pressed = false
                        performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
                        actions.handsFree()
                    }
                    // listening starts with the touch, so that no word is lost
                    phase == Phase.IDLE -> if (actions.start()) postDelayed(held, HOLD_MS)
                }
                invalidate()
            }
            MotionEvent.ACTION_MOVE -> if (pressed) {
                val far = hypot(e.rawX - downX, e.rawY - downY)
                if (!dragging && !talking && !stopping && far > slop && phase != Phase.WORKING) {
                    dragging = true
                    removeCallbacks(held)
                    actions.cancel()
                }
                if (dragging) actions.drag(e.rawX - lastX, e.rawY - lastY)
                if (talking) {
                    val now = far > LEAVE * dp
                    if (now != leaving) { leaving = now; invalidate() }
                }
                lastX = e.rawX; lastY = e.rawY
            }
            MotionEvent.ACTION_UP -> if (pressed) {
                pressed = false
                removeCallbacks(held)
                when {
                    dragging -> actions.drop()
                    stopping -> if (e.x < SIZE * dp) actions.cancel() else actions.finish()
                    talking -> if (leaving) { actions.cancel(); actions.say("Cancelled") } else actions.finish()
                    phase == Phase.LISTENING -> { tapped = true; postDelayed(onlyOneTap, DOUBLE_TAP_MS) }
                }
                invalidate()
            }
            MotionEvent.ACTION_CANCEL -> {
                pressed = false
                removeCallbacks(held)
                if (dragging) actions.drop() else if (!stopping) actions.cancel()
                invalidate()
            }
        }
        return true
    }

    // With a screen reader there is no holding: one activation starts, the next one stops.
    override fun performClick(): Boolean {
        super.performClick()
        when (phase) {
            Phase.IDLE -> if (actions.start()) actions.handsFree()
            Phase.LISTENING, Phase.HANDS_FREE -> actions.finish()
            Phase.WORKING -> return false
        }
        return true
    }

    override fun onInitializeAccessibilityNodeInfo(info: AccessibilityNodeInfo) {
        super.onInitializeAccessibilityNodeInfo(info)
        info.className = "android.widget.Button"
        info.isClickable = true
        info.addAction(AccessibilityAction.ACTION_CLICK)
        if (phase == Phase.HANDS_FREE) info.addAction(AccessibilityAction(R.id.cancel_dictation, "Cancel"))
    }

    override fun performAccessibilityAction(action: Int, arguments: Bundle?): Boolean = when (action) {
        R.id.cancel_dictation -> { actions.cancel(); true }
        AccessibilityNodeInfo.ACTION_CLICK -> performClick()
        else -> super.performAccessibilityAction(action, arguments)
    }

    override fun onDraw(c: Canvas) {
        val active = phase == Phase.HANDS_FREE || phase == Phase.LISTENING && (talking || tapped)
        val inset = (if (pressed && !talking) 6 else if (active) 1 else 4) * dp
        box.set(inset, inset, width - inset, height - inset)
        val r = box.height() / 2
        paint.style = Paint.Style.FILL
        paint.color = when {
            leaving -> 0xFF71716E.toInt()
            active -> AMBER
            else -> DARK
        }
        c.drawRoundRect(box, r, r, paint)
        // a rim, so that it stands out on dark and on light apps
        paint.style = Paint.Style.STROKE
        paint.strokeWidth = 1.25f * dp
        paint.color = if (active) DARK else 0x66FFFFFF
        c.drawRoundRect(box, r, r, paint)

        val ink = if (active && !leaving) DARK else 0xFFFFFFFF.toInt()
        var middle = width / 2f
        if (wide) {
            cross(c, SIZE * dp / 2, height / 2f, 6 * dp, ink)
            middle = width / 2f
            paint.style = Paint.Style.FILL
            paint.color = ink
            val s = 6 * dp
            val x = width - SIZE * dp / 2
            c.drawRoundRect(x - s, height / 2f - s, x + s, height / 2f + s, 2 * dp, 2 * dp, paint)
        }
        if (leaving) cross(c, middle, height / 2f, 7 * dp, ink) else bars(c, middle, active, ink)
        if (phase == Phase.WORKING && !still) postInvalidateOnAnimation()
    }

    /** The bars of Saylet's icon, which follow the voice while listening. */
    private fun bars(c: Canvas, middle: Float, active: Boolean, ink: Int) {
        val w = 3.2f * dp
        val gap = 2.8f * dp
        val tall = 23 * dp
        var x = middle - (BARS * w + (BARS - 1) * gap) / 2
        val time = System.nanoTime() / 1e9
        paint.style = Paint.Style.FILL
        for (i in 0 until BARS) {
            val part = when {
                active -> 0.2f + 0.8f * levels[i]
                phase == Phase.WORKING -> if (still) 0.3f else 0.35f + 0.25f * sin(time * 9 - i * 0.9).toFloat()
                else -> MARK[i]
            }
            paint.color = if (!active && i == BARS - 1) AMBER else ink
            val h = maxOf(w, tall * part)
            c.drawRoundRect(x, height / 2f - h / 2, x + w, height / 2f + h / 2, w / 2, w / 2, paint)
            x += w + gap
        }
    }

    private fun cross(c: Canvas, x: Float, y: Float, s: Float, ink: Int) {
        paint.style = Paint.Style.STROKE
        paint.strokeWidth = 2 * dp
        paint.strokeCap = Paint.Cap.ROUND
        paint.color = ink
        c.drawLine(x - s, y - s, x + s, y + s, paint)
        c.drawLine(x - s, y + s, x + s, y - s, paint)
    }

    companion object {
        const val SIZE = 56
        const val WIDE = 176
        private const val BARS = 5
        private const val HOLD_MS = 250L
        private const val DOUBLE_TAP_MS = 350L
        private const val LEAVE = 110
        private const val DARK = 0xFF1A1A1A.toInt()
        private const val AMBER = 0xFFF3AD5A.toInt()
        private val MARK = floatArrayOf(0.28f, 0.67f, 1f, 0.52f, 1f)
    }
}

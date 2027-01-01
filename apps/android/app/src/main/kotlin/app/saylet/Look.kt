package app.saylet

import android.content.Context
import android.content.res.ColorStateList
import android.graphics.Canvas
import android.graphics.ColorFilter
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PixelFormat
import android.graphics.RectF
import android.graphics.Typeface
import android.graphics.drawable.Drawable
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.EditText
import android.widget.ImageButton
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.Switch
import android.widget.TextView

/** Type, shapes and the few kinds of views the app is made of. Colors are in res/values/colors.xml. */
object Look {
    private val faces = HashMap<String, Typeface>()

    private fun face(c: Context, file: String, weight: Int) = faces.getOrPut("$file $weight") {
        Typeface.Builder(c.assets, file).setFontVariationSettings("'wght' $weight").setWeight(weight).build() ?: Typeface.DEFAULT
    }

    fun text(c: Context, weight: Int = 400) = face(c, "Figtree.ttf", weight)
    fun serif(c: Context, italic: Boolean = false) = face(c, if (italic) "EBGaramond-Italic.ttf" else "EBGaramond.ttf", 500)

    fun round(fill: Int, radius: Float, line: Int = 0, width: Float = 0f) = GradientDrawable().apply {
        setColor(fill)
        cornerRadius = radius
        if (width > 0) setStroke(maxOf(1, width.toInt()), line)
    }
}

fun Context.px(dp: Number) = (dp.toFloat() * resources.displayMetrics.density + 0.5f).toInt()
fun View.px(dp: Number) = context.px(dp)

fun Context.column(vararg children: View, gap: Int = 0) = stack(LinearLayout.VERTICAL, children, gap)
fun Context.row(vararg children: View, gap: Int = 0) = stack(LinearLayout.HORIZONTAL, children, gap).apply { gravity = Gravity.CENTER_VERTICAL }

private fun Context.stack(way: Int, children: Array<out View>, gap: Int) = LinearLayout(this).apply {
    orientation = way
    children.forEachIndexed { i, v ->
        val down = way == LinearLayout.VERTICAL
        val p = v.layoutParams as? LinearLayout.LayoutParams
            ?: LinearLayout.LayoutParams(if (down) ViewGroup.LayoutParams.MATCH_PARENT else ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT)
        if (i > 0) if (down) p.topMargin += px(gap) else p.marginStart += px(gap)
        addView(v, p)
    }
}

/** Takes the room that is left in a row. */
fun <V : View> V.fill() = apply { layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f) }
/** As wide as its content, in a column. */
fun <V : View> V.hug() = apply { layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT) }
fun <V : View> V.pad(h: Int, v: Int = h) = apply { setPaddingRelative(px(h), px(v), px(h), px(v)) }

fun Context.label(text: CharSequence, size: Float = 16f, weight: Int = 400, color: Int = R.color.ink) = TextView(this).apply {
    this.text = text
    textSize = size
    typeface = Look.text(context, weight)
    setTextColor(getColor(color))
    setLineSpacing(0f, 1.15f)
}

fun Context.heading(text: String) = label(text, 26f, 600).apply { isAccessibilityHeading = true }
fun Context.soft(text: CharSequence) = label(text, 14.5f, 400, R.color.soft)
fun Context.section(text: String) = label(text.uppercase(), 13f, 600, R.color.soft).apply { letterSpacing = 0.05f; isAccessibilityHeading = true }

private fun Context.ripple(shape: Drawable, radius: Float) =
    RippleDrawable(ColorStateList.valueOf(getColor(R.color.soft) and 0x33FFFFFF), shape, Look.round(-1, radius))

/** The amber one is for the main thing to do; there is at most one in sight. */
fun Context.button(text: String, main: Boolean = false, action: () -> Unit) = TextView(this).apply {
    this.text = text
    textSize = 15f
    typeface = Look.text(context, 600)
    gravity = Gravity.CENTER
    setTextColor(getColor(if (main) R.color.on_amber else R.color.ink))
    val r = px(10).toFloat()
    background = ripple(if (main) Look.round(getColor(R.color.amber), r, getColor(R.color.on_amber), px(1).toFloat()) else Look.round(getColor(R.color.panel), r, getColor(R.color.outline), px(1).toFloat()), r)
    minHeight = px(48)
    pad(18, 10)
    isFocusable = true
    setOnClickListener { action() }
    accessibilityDelegate = object : View.AccessibilityDelegate() {
        override fun onInitializeAccessibilityNodeInfo(host: View, info: android.view.accessibility.AccessibilityNodeInfo) {
            super.onInitializeAccessibilityNodeInfo(host, info)
            info.className = "android.widget.Button"
        }
    }
}

fun Context.icon(image: Int, color: Int = R.color.ink, size: Int = 22) = ImageView(this).apply {
    setImageResource(image)
    imageTintList = ColorStateList.valueOf(getColor(color))
    layoutParams = LinearLayout.LayoutParams(px(size), px(size))
    importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
}

fun Context.iconButton(image: Int, what: String, action: (View) -> Unit) = ImageButton(this).apply {
    setImageResource(image)
    imageTintList = ColorStateList.valueOf(getColor(R.color.soft))
    contentDescription = what
    background = ripple(Look.round(0, px(24).toFloat()), px(24).toFloat())
    scaleType = ImageView.ScaleType.CENTER
    layoutParams = LinearLayout.LayoutParams(px(48), px(48))
    setOnClickListener { action(it) }
}

fun Context.input(hint: String, lines: Int = 1, value: String = "") = EditText(this).apply {
    this.hint = hint
    setText(value)
    textSize = 16f
    typeface = Look.text(context)
    setTextColor(getColor(R.color.ink))
    setHintTextColor(getColor(R.color.soft))
    background = Look.round(getColor(R.color.raised), px(10).toFloat(), getColor(R.color.outline), px(1).toFloat())
    inputType = android.text.InputType.TYPE_CLASS_TEXT or android.text.InputType.TYPE_TEXT_FLAG_CAP_SENTENCES or
        (if (lines > 1) android.text.InputType.TYPE_TEXT_FLAG_MULTI_LINE else 0)
    if (lines > 1) { minLines = lines; gravity = Gravity.TOP or Gravity.START }
    minHeight = px(48)
    pad(14, 11)
}

fun Context.card(vararg children: View, gap: Int = 8) = column(*children, gap = gap).apply {
    background = Look.round(getColor(R.color.card), px(18).toFloat(), getColor(R.color.line), px(1).toFloat())
    pad(20, 18)
}

fun Context.toggle(title: String, about: String?, on: Boolean, change: (Boolean) -> Unit): View {
    val switch = Switch(this).apply {
        isChecked = on
        contentDescription = title
        thumbDrawable = GradientDrawable().apply { setSize(px(28), px(28)); setColor(0); shape = GradientDrawable.OVAL }.let { back ->
            // a white dot with room around it
            val dot = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(-1) }
            android.graphics.drawable.LayerDrawable(arrayOf(back, android.graphics.drawable.InsetDrawable(dot, px(4))))
        }
        fun track(color: Int) = Look.round(getColor(color), px(14).toFloat(), getColor(R.color.on_amber), 0f).apply { setSize(px(48), px(28)) }
        trackDrawable = android.graphics.drawable.StateListDrawable().apply {
            addState(intArrayOf(android.R.attr.state_checked), track(R.color.switch_on))
            addState(intArrayOf(), track(R.color.outline))
        }
        showText = false
        setOnCheckedChangeListener { _, now -> change(now) }
    }
    val words = if (about == null) column(label(title)) else column(label(title), soft(about), gap = 2)
    return row(words.fill(), switch, gap = 12).apply {
        minimumHeight = px(56)
        setOnClickListener { switch.toggle() }
        importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO // the switch itself says it all
    }
}

/** One row's share of a card that is drawn row by row, as in a list. */
class RowShape(c: Context, private val first: Boolean, private val last: Boolean) : Drawable() {
    private val r = c.px(18).toFloat()
    private val line = c.px(1).toFloat()
    private val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = c.getColor(R.color.raised) }
    private val edge = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = c.getColor(R.color.line); style = Paint.Style.STROKE; strokeWidth = line }
    private val path = Path()

    override fun draw(canvas: Canvas) {
        val b = RectF(bounds).apply { inset(line / 2, 0f); if (first) top += line / 2; if (last) bottom -= line / 2 }
        val (t, l) = (if (first) r else 0f) to (if (last) r else 0f)
        path.reset()
        path.addRoundRect(b, floatArrayOf(t, t, t, t, l, l, l, l), Path.Direction.CW)
        canvas.drawPath(path, fill)
        canvas.drawPath(path, edge)
    }

    override fun setAlpha(alpha: Int) {}
    override fun setColorFilter(filter: ColorFilter?) {}
    @Deprecated("Deprecated in Java") override fun getOpacity() = PixelFormat.TRANSLUCENT
}

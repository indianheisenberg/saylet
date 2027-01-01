package app.saylet

import android.Manifest
import android.app.Activity
import android.app.Dialog
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.ColorStateList
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings.ACTION_ACCESSIBILITY_SETTINGS
import android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS
import android.provider.Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS
import android.provider.Settings.Secure
import android.text.Editable
import android.text.SpannableString
import android.text.TextWatcher
import android.text.format.DateFormat
import android.text.style.TypefaceSpan
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.view.WindowInsets
import android.widget.BaseAdapter
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ListView
import android.widget.PopupMenu
import android.widget.ProgressBar
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.util.Date

class MainActivity : Activity() {
    private enum class Page(val title: String, val icon: Int) {
        HOME("Home", R.drawable.ic_home),
        DICTIONARY("Dictionary", R.drawable.ic_dictionary),
        SNIPPETS("Snippets", R.drawable.ic_snippets),
        LANGUAGES("Languages", R.drawable.ic_languages),
        SETTINGS("Settings", R.drawable.ic_settings),
    }

    private val app get() = application as App
    private val settings get() = app.settings
    private var page = Page.HOME
    private lateinit var panel: FrameLayout
    private lateinit var tabs: Map<Page, View>
    private var bar: View? = null // on phones
    /** Brings the page in front up to date after something changed. */
    private var refresh: () -> Unit = {}
    private val changed: () -> Unit = { refresh() }
    private var fillLists: () -> Unit = {} // of the languages page
    private val wide get() = resources.configuration.screenWidthDp >= 720

    override fun onCreate(saved: Bundle?) {
        super.onCreate(saved)
        page = Page.entries[saved?.getInt("page") ?: 0]
        build()
        app.models.listeners += changed
        app.updater.listeners += changed
        app.history.onChange = changed
        app.updater.checkSometimes()
    }

    override fun onSaveInstanceState(out: Bundle) {
        super.onSaveInstanceState(out)
        out.putInt("page", page.ordinal)
    }

    override fun onResume() {
        super.onResume()
        refresh() // a permission may have been given meanwhile
    }

    override fun onDestroy() {
        app.models.listeners -= changed
        app.updater.listeners -= changed
        if (app.history.onChange === changed) app.history.onChange = null
        super.onDestroy()
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        // Android stops asking after two refusals
        if (results.firstOrNull() == PackageManager.PERMISSION_DENIED && !shouldShowRequestPermissionRationale(Manifest.permission.RECORD_AUDIO)) openAppInfo()
        refresh()
    }

    // MARK: frame

    private fun build() {
        panel = FrameLayout(this).apply {
            background = Look.round(getColor(R.color.panel), px(24).toFloat(), getColor(R.color.line), px(1).toFloat())
            clipToOutline = true
        }
        tabs = Page.entries.associateWith(::tab)
        val name = row(logo(), label("Saylet", 21f, 700), gap = 8)
        val root = if (wide) {
            val side = column(name.pad(12, 14), *tabs.values.toTypedArray(), gap = 4).pad(12, 8)
            row(side.apply { layoutParams = LinearLayout.LayoutParams(px(216), MATCH_PARENT) },
                panel.apply { layoutParams = LinearLayout.LayoutParams(0, MATCH_PARENT, 1f).apply { setMargins(0, px(8), px(8), px(8)) } })
        } else {
            val bar = row(*tabs.values.map { it.fill() }.toTypedArray()).pad(4, 4)
            this.bar = bar
            column(name.pad(20, 10), panel.apply { layoutParams = LinearLayout.LayoutParams(MATCH_PARENT, 0, 1f).apply { setMargins(px(6), 0, px(6), 0) } }, bar)
        }
        root.setBackgroundColor(getColor(R.color.window))
        root.setOnApplyWindowInsetsListener { v, insets ->
            if (Build.VERSION.SDK_INT >= 30) {
                val i = insets.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout() or WindowInsets.Type.ime())
                v.setPadding(i.left, i.top, i.right, i.bottom)
                bar?.visibility = if (insets.isVisible(WindowInsets.Type.ime())) View.GONE else View.VISIBLE
                WindowInsets.CONSUMED
            } else @Suppress("DEPRECATION") {
                v.setPadding(insets.systemWindowInsetLeft, insets.systemWindowInsetTop, insets.systemWindowInsetRight, insets.systemWindowInsetBottom)
                insets.consumeSystemWindowInsets()
            }
        }
        setContentView(root)
        open(page)
    }

    /** The bars of the icon, without its square. */
    private fun logo() = object : View(this) {
        private val p = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG)
        override fun onDraw(c: android.graphics.Canvas) {
            val w = width / 8f
            floatArrayOf(0.28f, 0.67f, 1f, 0.52f, 1f).forEachIndexed { i, h ->
                p.color = getColor(if (i == 4) R.color.amber else R.color.ink)
                val x = i * w * 1.75f
                c.drawRoundRect(x, height * (1 - h) / 2, x + w, height * (1 + h) / 2, w / 2, w / 2, p)
            }
        }
    }.apply { layoutParams = LinearLayout.LayoutParams(px(26), px(24)) }

    private fun tab(p: Page): View {
        val icon = icon(p.icon)
        val text = label(p.title, if (wide) 16f else 11.5f, 500).apply { maxLines = 1 }
        val view = if (wide) row(icon, text, gap = 12).pad(12, 12) else column(icon, text, gap = 3).apply {
            gravity = Gravity.CENTER_HORIZONTAL
            text.gravity = Gravity.CENTER
            pad(2, 8)
        }
        view.isFocusable = true
        view.minimumHeight = px(48)
        view.setOnClickListener { open(p) }
        return view
    }

    private fun open(p: Page) {
        page = p
        for ((which, view) in tabs) {
            view.isSelected = which == p
            view.background = Look.round(if (which == p) getColor(R.color.selected) else 0, px(10).toFloat())
        }
        refresh = {}
        panel.removeAllViews()
        panel.addView(when (p) {
            Page.HOME -> home()
            Page.DICTIONARY -> dictionary()
            Page.SNIPPETS -> snippets()
            Page.LANGUAGES -> languages()
            Page.SETTINGS -> settings()
        })
    }

    private fun page(vararg children: View, gap: Int = 16): View {
        val c = column(*children, gap = gap)
        c.setPadding(px(side), px(24), px(side), px(32))
        return ScrollView(this).apply { addView(c); isVerticalScrollBarEnabled = false }
    }

    private val side get() = if (wide) 40 else 18

    // MARK: home

    private fun home(): View {
        val top = column().apply { setPadding(0, px(24), 0, px(8)) }
        val trial = input("Tap here, then hold the button and speak", 2)
        val search = input("Search your dictations")
        val rows = Rows()
        val list = ListView(this).apply {
            divider = null
            selector = android.graphics.drawable.ColorDrawable(0)
            isVerticalScrollBarEnabled = false
            clipToPadding = false
            setPadding(px(side), 0, px(side), px(32))
            descendantFocusability = ViewGroup.FOCUS_AFTER_DESCENDANTS
            itemsCanFocus = true
            addHeaderView(top, null, false)
            adapter = rows
        }
        val head = FrameLayout(this)
        val stats = FrameLayout(this)
        val none = soft("")
        for (v in listOf(head, stats, search, none)) top.addView(v, LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT).apply { bottomMargin = px(16) })
        var shown = ""
        refresh = {
            // rebuilt only when it would look different, so that a text field in it keeps the keyboard
            val now = "${micAllowed()} ${buttonOn()} ${app.models.state.describe()} ${app.updater.available?.version}"
            if (now != shown) {
                shown = now
                (trial.parent as? ViewGroup)?.removeView(trial)
                head.removeAllViews()
                head.addView(column(*listOfNotNull(heading(if (ready()) "Ready when you are" else "Set up Saylet"), updateCard(), if (ready()) banner(trial) else setup()).toTypedArray(), gap = 16))
            }
            val query = search.text.toString().trim()
            val entries = app.history.list(query)
            rows.show(entries)
            val s = app.history.stats()
            stats.removeAllViews()
            val any = s.words > 0
            if (any) stats.addView(statsCard(s))
            stats.visibility = if (any) View.VISIBLE else View.GONE
            search.visibility = if (any) View.VISIBLE else View.GONE
            none.visibility = if (entries.isEmpty()) View.VISIBLE else View.GONE
            none.text = if (query.isNotEmpty()) "Nothing found" else if (!settings.keepHistory) "History is off. You can turn it on in Settings." else "What you dictate will be listed here, on this device only."
        }
        search.addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
            override fun onTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
            override fun afterTextChanged(s: Editable?) = refresh()
        })
        refresh()
        return list
    }

    private fun banner(trial: EditText): View {
        val title = "Don't type, just speak"
        val text = label(SpannableString(title).apply {
            setSpan(TypefaceSpan(Look.serif(this@MainActivity, italic = true)), title.indexOf("speak"), title.length, 0)
        }, 30f, 400, R.color.on_banner).apply { typeface = Look.serif(context) }
        val how = label("In any app, tap a text field. Then hold the round button while you talk, or double-tap it to keep it listening.", 15f, 400, R.color.on_banner)
        return column(text, how, trial, gap = 10).apply {
            (trial.layoutParams as LinearLayout.LayoutParams).topMargin = px(14)
            background = Look.round(getColor(R.color.banner), px(20).toFloat())
            pad(22, 20)
        }
    }

    private fun statsCard(s: Stats): View {
        fun number(n: String, what: String) = column(
            label(n, 30f).apply { typeface = Look.serif(context); setLineSpacing(0f, 1f) }, soft(what)).fill()
        val words = if (s.words >= 10_000) "%.1fK".format(s.words / 1000f) else "${s.words}"
        return card(row(number(words, "total words"), number("${s.wpm}", "wpm"), number("${s.streak}", "day streak"), gap = 8))
    }

    private fun micAllowed() = checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED

    private fun buttonOn(): Boolean {
        val me = ComponentName(this, BubbleService::class.java)
        return (Secure.getString(contentResolver, Secure.ENABLED_ACCESSIBILITY_SERVICES) ?: "").split(":").any { ComponentName.unflattenFromString(it) == me }
    }

    private fun ready() = micAllowed() && buttonOn() && app.models.state == Models.State.Ready

    private fun setup(): View {
        val mic = step(micAllowed(), "Microphone", "To hear you. Your voice is turned into text on this device and never leaves it.") {
            listOf(button("Allow", main = true) { requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 1) })
        }
        val access = step(buttonOn(), "Floating button", "The microphone button over other apps. It needs Android's Accessibility permission.") {
            val open = button("Continue", main = micAllowed()) { askAccess() }
            // apps that don't come from a store are held back from this setting at first
            if (BuildConfig.PLAY || Build.VERSION.SDK_INT < 33) listOf(open) else listOf(open,
                soft("If Android says “Restricted setting”: open App info, tap ⋮ at the top right, choose “Allow restricted settings”, then try again."),
                button("App info") { openAppInfo() })
        }
        return card(mic, line(), access, line(), modelStep(), gap = 16)
    }

    /** Google Play wants this said before the permission, by itself, with a clear yes or no. */
    private fun askAccess() {
        val about = column(
            soft("Saylet uses the AccessibilityService API to show its microphone button over other apps and to type what you say."),
            column(soft("With it, Saylet sees:"),
                point("when a text field is active, and whether it is a password field"),
                point("the text in that field, to put your words in the right place"),
                point("which app the field is in, to show it in your history"), gap = 4),
            soft("Your history is kept on this device, and you can turn it off. Nothing Saylet sees this way is sent to us or anyone else. Password fields are left alone."),
            soft("If you agree, turn on Saylet on the next screen. You can turn it off there at any time."), gap = 12)
        dialog("Let Saylet use Accessibility?", about, "Agree", "Not now") { go(Intent(ACTION_ACCESSIBILITY_SETTINGS)); true }
    }

    private fun point(text: String) = row(soft("•"), soft(text).fill(), gap = 8).apply { gravity = Gravity.TOP }

    private fun step(done: Boolean, title: String, about: String, actions: () -> List<View>): View {
        val mark = icon(if (done) R.drawable.ic_check else R.drawable.ic_next, if (done) R.color.on_purple else R.color.soft, 20)
        val head = row(mark, label(title, 17f, 600).fill(), gap = 10)
        if (done) head.contentDescription = "$title, done"
        return column(head, *(if (done) emptyArray() else arrayOf(soft(about), *actions().map { if (it is TextView && it.isClickable) it.hug() else it }.toTypedArray())), gap = 10)
    }

    private fun modelStep(): View {
        val names = settings.languages.joinToString(", ") { Core.name(it) }
        return when (val s = app.models.state) {
            Models.State.Ready -> step(true, names, "") { emptyList() }
            Models.State.Loading -> step(false, names, "Getting ready…") { emptyList() }
            is Models.State.Downloading -> step(false, names, "Downloading…") { listOf(progress(s.part)) }
            is Models.State.Failed -> step(false, names, s.why) { listOf(button("Try again") { app.models.load() }) }
        }
    }

    private fun progress(part: Float) = ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal).apply {
        max = 1000
        progress = (part * 1000).toInt()
        progressTintList = ColorStateList.valueOf(getColor(R.color.amber))
    }

    private fun line() = View(this).apply {
        setBackgroundColor(getColor(R.color.line))
        layoutParams = LinearLayout.LayoutParams(MATCH_PARENT, px(1))
    }

    private fun updateCard(): View? {
        val update = app.updater.available ?: return null
        val download = button("Download") {
            toast("When it's downloaded, open it to install")
            go(Intent(Intent.ACTION_VIEW, Uri.parse(update.url)))
        }
        return row(label("Saylet ${update.version} is available", 16f, 600, R.color.on_purple).fill(), download, gap = 12).apply {
            background = Look.round(getColor(R.color.purple), px(16).toFloat())
            pad(18, 12)
        }
    }

    /** The history: a heading for each day, and the dictations of a day in one card. */
    private inner class Rows : BaseAdapter() {
        private var items = listOf<Any>()
        private var entries = listOf<Long>()

        fun show(list: List<Entry>) {
            val ids = list.map { it.id }
            if (ids == entries) return
            entries = ids
            items = list.groupBy { it.day }.flatMap { (day, of) -> listOf<Any>(day) + of }
            notifyDataSetChanged()
        }

        override fun getCount() = items.size
        override fun getItem(i: Int) = items[i]
        override fun getItemId(i: Int) = i.toLong()
        override fun getViewTypeCount() = 2
        override fun getItemViewType(i: Int) = if (items[i] is Entry) 1 else 0
        override fun areAllItemsEnabled() = false
        override fun isEnabled(i: Int) = false

        override fun getView(i: Int, old: View?, parent: ViewGroup): View {
            val item = items[i]
            if (item !is Entry) return section(dayName(item as LocalDate)).apply { setPadding(0, px(18), 0, px(10)) }
            val time = soft(DateFormat.getTimeFormat(this@MainActivity).format(Date(item.at))).apply { width = px(if (wide) 110 else 68); textSize = 13.5f }
            val text = label(item.text, 15.5f).fill().apply { setTextIsSelectable(true) }
            val copy = iconButton(R.drawable.ic_copy, "Copy") { copy(item) }
            val more = iconButton(R.drawable.ic_more, "More") { menu(it, item) }
            val views = if (wide) arrayOf(time, text, copy, more) else arrayOf(time, text, more)
            return row(*views).apply {
                background = RowShape(this@MainActivity, items.getOrNull(i - 1) !is Entry, items.getOrNull(i + 1) !is Entry)
                setPaddingRelative(px(16), px(12), px(6), px(12))
            }
        }
    }

    private fun dayName(d: LocalDate) = when (d) {
        LocalDate.now() -> "Today"
        LocalDate.now().minusDays(1) -> "Yesterday"
        else -> d.format(DateTimeFormatter.ofLocalizedDate(FormatStyle.LONG))
    }

    private fun copy(e: Entry) {
        app.copy(e.text)
        if (Build.VERSION.SDK_INT < 33) toast("Copied") // later versions show it themselves
    }

    private fun menu(at: View, e: Entry) = PopupMenu(this, at).apply {
        menu.add("Copy").setOnMenuItemClickListener { copy(e); true }
        menu.add("Share").setOnMenuItemClickListener {
            go(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, e.text), null)); true
        }
        menu.add("Delete").setOnMenuItemClickListener { app.history.delete(e.id); true }
    }.show()

    // MARK: dictionary and snippets

    private fun dictionary() = pairs(
        "Dictionary", "Names and special words that Saylet should know. If it keeps hearing one wrongly, add what it writes and what it should write.",
        "Add a word", "Word or name", "Write it as (optional)", 1, optional = true,
        read = { settings.dictionary.lines().filter { it.isNotBlank() }.map { l -> l.split("=>", limit = 2).let { it[0].trim() to it.getOrElse(1) { "" }.trim() } } },
        write = { all -> settings.dictionary = all.joinToString("\n") { (a, b) -> if (b.isEmpty()) a else "$a => $b" } })

    private fun snippets() = pairs(
        "Snippets", "Say a few words, get a longer text: “my address” can write your whole address.",
        "Add a snippet", "When I say", "Write this", 4, optional = false,
        read = { settings.snippets.map { it.trigger to it.text } },
        write = { all -> settings.snippets = all.map { (a, b) -> Snippet(a, b) } })

    private fun pairs(title: String, about: String, add: String, first: String, second: String, lines: Int, optional: Boolean,
                      read: () -> List<Pair<String, String>>, write: (List<Pair<String, String>>) -> Unit): View {
        val list = column()
        fun edit(at: Int?) {
            val old = at?.let { read()[it] }
            val a = input(first, 1, old?.first ?: "")
            val b = input(second, lines, old?.second ?: "")
            dialog(if (at == null) add else "Change", column(a, b, gap = 12), "Save") {
                // "=>" and "#" have a meaning in the core's list
                val from = a.text.toString().replace("=>", " ").trim().trimStart('#').trim()
                val to = b.text.toString().trim().let { if (optional) it.replace("\n", " ") else it }
                if (from.isEmpty() || (to.isEmpty() && !optional)) return@dialog false
                val all = read().toMutableList()
                if (at == null) all.add(0, from to to) else all[at] = from to to
                write(all)
                refresh()
                true
            }
        }
        refresh = {
            list.removeAllViews()
            val all = read()
            all.forEachIndexed { i, (a, b) ->
                val words = column(*listOfNotNull(label(a, 16f, 500), if (b.isEmpty()) null else soft(b).apply { maxLines = 3; ellipsize = android.text.TextUtils.TruncateAt.END }).toTypedArray(), gap = 2)
                list.addView(row(words.fill(), iconButton(R.drawable.ic_delete, "Delete $a") { write(read().filterIndexed { j, _ -> j != i }); refresh() }).apply {
                    background = RowShape(this@MainActivity, i == 0, i == all.lastIndex)
                    setPaddingRelative(px(18), px(8), px(6), px(8))
                    minimumHeight = px(60)
                    isFocusable = true
                    setOnClickListener { edit(i) }
                })
            }
        }
        refresh()
        return page(heading(title), soft(about), button(add, main = true) { edit(null) }.hug(), list)
    }

    /** `save` answers whether the dialog may close. */
    private fun dialog(title: String, body: View, ok: String, no: String = "Cancel", save: () -> Boolean) {
        val d = Dialog(this)
        d.requestWindowFeature(android.view.Window.FEATURE_NO_TITLE)
        d.setTitle(title) // for screen readers
        val buttons = row(button(no) { d.dismiss() }, button(ok, main = true) { if (save()) d.dismiss() }, gap = 10).apply { gravity = Gravity.END }
        val all = column(label(title, 20f, 600), body, buttons, gap = 18).pad(22)
        d.setContentView(ScrollView(this).apply { addView(all) })
        d.window?.run {
            setBackgroundDrawable(Look.round(getColor(R.color.panel), px(22).toFloat(), getColor(R.color.line), px(1).toFloat()))
            setLayout(minOf(px(460), resources.displayMetrics.widthPixels - px(32)), WRAP_CONTENT)
            @Suppress("DEPRECATION") setSoftInputMode(android.view.WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
        }
        d.show()
    }

    // MARK: languages

    /** Some languages share a file, which may be here already. */
    private fun size(l: Language): String {
        val bytes = app.models.core.missing(listOf(l.code)).sumOf { it.bytes }
        return if (bytes == 0L) "No download needed" else "${(bytes + 500_000) / 1_000_000} MB, downloaded once"
    }

    private fun languages(): View {
        val status = FrameLayout(this)
        val own = column()
        val others = column()
        val search = input("Search languages")
        fun fill(list: LinearLayout, languages: List<Language>) {
            list.removeAllViews()
            val mine = settings.languages
            languages.forEachIndexed { i, l ->
                val on = l.code in mine
                val about = soft(if (l.builtIn) (if (on) "Built in" else "Built in, turned off") else if (on) "Added" else size(l))
                val act = button(if (on) (if (l.builtIn) "Turn off" else "Remove") else if (l.builtIn) "Turn on" else "Add") {
                    settings.languages = if (on) mine - l.code else mine + l.code
                    app.models.load()
                    fillLists()
                }
                act.contentDescription = "${act.text} ${l.name}"
                val name = column(label(l.name, 16f, 500), about).fill()
                // the last one stays
                list.addView(row(*(if (on && mine.size == 1) arrayOf(name) else arrayOf(name, act))).apply {
                    background = RowShape(this@MainActivity, i == 0, i == languages.lastIndex)
                    setPaddingRelative(px(18), px(8), px(12), px(8))
                    minimumHeight = px(64)
                })
            }
        }
        fillLists = {
            val (theirs, rest) = Core.languages.partition { it.builtIn || it.code in settings.languages }
            fill(own, theirs)
            fill(others, rest.filter { it.name.contains(search.text.toString().trim(), ignoreCase = true) })
        }
        search.addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
            override fun onTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
            override fun afterTextChanged(s: Editable?) = fillLists()
        })
        refresh = {
            status.removeAllViews()
            if (app.models.state != Models.State.Ready) status.addView(card(modelStep()))
            status.visibility = if (status.childCount > 0) View.VISIBLE else View.GONE
        }
        refresh()
        fillLists()
        return page(heading("Languages"), soft("Keep only the languages you speak. With several, Saylet notices which one you are speaking each time. One alone is the most reliable."),
            status, toggle("Write Hindi in English letters", "“main theek hoon” instead of “मैं ठीक हूँ”", settings.latin) { settings.latin = it },
            own, section("Add a language"), search, others)
    }

    // MARK: settings

    private fun settings(): View {
        val version = FrameLayout(this)
        refresh = {
            version.removeAllViews()
            version.addView(updateCard() ?: button("Look for a new version") { app.updater.check { toast(it) } }.apply { layoutParams = FrameLayout.LayoutParams(WRAP_CONTENT, WRAP_CONTENT) })
        }
        refresh()
        return page(
            heading("Settings"),
            section("Text"),
            toggle("Remove “um” and “uh”", null, settings.removeFillers) { settings.removeFillers = it },
            soft("You can also say “new line”, “new paragraph” and “scratch that”, in English."),
            section("Button"),
            soft("Drag it to where it's out of your way. While you hold it, slide your finger away to cancel."),
            soft("If the button disappears after a while, your phone is closing Saylet to save battery. Allow it to run in the background."),
            button("Battery settings") { go(Intent(ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)) }.hug(),
            section("History"),
            toggle("Keep a history", "Text only, on this device only. Never from password fields.", settings.keepHistory) { settings.keepHistory = it },
            button("Delete all history") {
                dialog("Delete all history?", soft("This can't be undone."), "Delete") { app.history.clear(); true }
            }.hug(),
            *(if (BuildConfig.PLAY) emptyArray() else arrayOf(
                section("Updates"),
                toggle("Look for new versions", "Once a day. Nothing is installed without asking you.", settings.checkForUpdates) { settings.checkForUpdates = it },
                version)),
            section("Privacy"),
            soft("Your voice is turned into text on this device. Recordings are never saved, and your words, dictionary and snippets are never sent anywhere. " +
                if (BuildConfig.PLAY) "Saylet goes online only to download a language you asked for." else "Saylet goes online only to look for a new version, and to download a language you asked for. New versions are downloaded by your browser."),
            button("Privacy policy") { go(Intent(Intent.ACTION_VIEW, Uri.parse("https://indianheisenberg.github.io/saylet/privacy.html"))) }.hug(),
            section("About"),
            soft("Saylet ${BuildConfig.VERSION_NAME}. Free and open source, under the Apache License 2.0. Speech recognition by TinyASR; voice detection by Silero VAD; fonts Figtree and EB Garamond; icons by Lucide."),
            button("Source code") { go(Intent(Intent.ACTION_VIEW, Uri.parse("https://github.com/indianheisenberg/saylet"))) }.hug(),
        )
    }

    private fun openAppInfo() = go(Intent(ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", packageName, null)))
    /** Some makers leave out settings pages. */
    private fun go(i: Intent) { try { startActivity(i) } catch (_: android.content.ActivityNotFoundException) { toast("This isn't available on your device") } }
    private fun toast(s: String) = Toast.makeText(this, s, Toast.LENGTH_LONG).show()

    private fun Models.State.describe() = if (this is Models.State.Downloading) "d${(part * 100).toInt()}" else javaClass.name
}

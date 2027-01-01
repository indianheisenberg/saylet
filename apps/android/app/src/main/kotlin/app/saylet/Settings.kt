package app.saylet

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject

class Snippet(val trigger: String, val text: String)

class Settings(context: Context) {
    private val p = context.getSharedPreferences("settings", Context.MODE_PRIVATE)

    /** Only what the user speaks: with several, the spoken one is detected each time. */
    var languages: List<String>
        get() {
            // an update may have dropped a language
            val known = (p.getString("languages", null) ?: "").split(",").filter { c -> Core.languages.any { it.code == c } }
            return known.ifEmpty { Core.languages.filter { it.builtIn }.map { it.code } }
        }
        set(v) = p.edit().putString("languages", v.joinToString(",")).apply()

    var dictionary: String
        get() = p.getString("dictionary", "")!!
        set(v) = p.edit().putString("dictionary", v).apply()

    var snippets: List<Snippet>
        get() = JSONArray(p.getString("snippets", "[]")).let { a ->
            List(a.length()) { a.getJSONObject(it).run { Snippet(getString("trigger"), getString("text")) } }
        }
        set(v) {
            val a = JSONArray()
            v.forEach { a.put(JSONObject().put("trigger", it.trigger).put("text", it.text)) }
            p.edit().putString("snippets", a.toString()).apply()
        }

    /** Hindi as "main theek hoon". Off: in its own script. */
    var latin by flag("latin", true)
    var removeFillers by flag("removeFillers", true)
    var keepHistory by flag("keepHistory", true)
    var checkForUpdates by flag("checkForUpdates", true)

    var lastUpdateCheck: Long
        get() = p.getLong("lastUpdateCheck", 0)
        set(v) = p.edit().putLong("lastUpdateCheck", v).apply()

    /** Where the button was dragged to: which side, and how far down the free part of the screen (0 to 1). */
    var bubbleOnLeft by flag("bubbleOnLeft", false)
    var bubbleHeight: Float
        get() = p.getFloat("bubbleHeight", 1f)
        set(v) = p.edit().putFloat("bubbleHeight", v).apply()

    val flags get() = Core.SPOKEN_COMMANDS or (if (removeFillers) Core.REMOVE_FILLERS else 0) or (if (latin) Core.LATIN else 0)

    /** What the core gets: the dictionary, and the snippets as its replacements (heard => written). */
    fun words(): String = (listOf(dictionary) + snippets.map { "${it.trigger} => ${it.text.replace("\n", "\\n")}" }).joinToString("\n")

    private fun flag(name: String, default: Boolean) = object : kotlin.properties.ReadWriteProperty<Settings, Boolean> {
        override fun getValue(thisRef: Settings, property: kotlin.reflect.KProperty<*>) = p.getBoolean(name, default)
        override fun setValue(thisRef: Settings, property: kotlin.reflect.KProperty<*>, value: Boolean) = p.edit().putBoolean(name, value).apply()
    }
}

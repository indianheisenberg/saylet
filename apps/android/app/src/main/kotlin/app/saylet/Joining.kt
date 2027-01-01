package app.saylet

/** Whether `text` needs a space so that it doesn't stick to `before`, the character in front of the cursor. */
fun needsSpace(before: Char?, text: String): Boolean {
    val first = text.firstOrNull() ?: return false
    if (before == null || !(first.isLetterOrDigit() || first in "\"'(“‘")) return false
    // languages written without spaces between words
    if (spaceless(before) || spaceless(first)) return false
    return before.isLetterOrDigit() || before.category == CharCategory.NON_SPACING_MARK ||
        before.category == CharCategory.COMBINING_SPACING_MARK || before in ".,!?;:)\"'”’…%।"
}

private fun spaceless(c: Char) = when (Character.UnicodeScript.of(c.code)) {
    Character.UnicodeScript.HAN, Character.UnicodeScript.HIRAGANA, Character.UnicodeScript.KATAKANA,
    Character.UnicodeScript.THAI, Character.UnicodeScript.LAO, Character.UnicodeScript.KHMER, Character.UnicodeScript.MYANMAR -> true
    else -> false
}

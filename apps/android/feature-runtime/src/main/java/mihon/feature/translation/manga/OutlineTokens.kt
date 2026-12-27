package mihon.feature.translation.manga

/** Text recognition reads a balloon's outline crossing the letters as "/", "|", "\" or a stray "1" or "l". */
object OutlineTokens {
    private const val STROKES = "/|\\"
    private const val LONE = "1lI"

    /**
     * [text] without the outline marks at an end that touches the outline ([touchesStart], [touchesEnd]): the
     * stroke characters, and then a lone "1", "l" or "I" word.
     */
    fun clean(text: String, touchesStart: Boolean, touchesEnd: Boolean): String {
        var out = text.trim()
        if (touchesStart) {
            out = out.trimStart { it in STROKES }.trimStart()
            // A stroke read as "1" in front of a word ("1TOLD").
            if (out.length > 1 && out[0] == '1' && out[1].isLetter()) out = out.substring(1)
            out = dropLone(out, first = true)
        }
        if (touchesEnd) {
            out = out.trimEnd { it in STROKES }.trimEnd()
            out = dropLone(out, first = false)
        }
        return out.trim()
    }

    private fun dropLone(text: String, first: Boolean): String {
        val parts = text.split(' ')
        if (parts.size < 2) return text
        val token = if (first) parts.first() else parts.last()
        if (token.length != 1 || token[0] !in LONE) return text
        return (if (first) parts.drop(1) else parts.dropLast(1)).joinToString(" ")
    }
}

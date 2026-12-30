package mihon.feature.jssources

/** Orders the versions of shim sources (`1.2.0`, `0.4`, `1.3`): numbers by part, text as it is. */
internal object ShimVersions {
    fun isNewer(candidate: String, installed: String): Boolean = compare(candidate, installed) > 0

    private fun compare(a: String, b: String): Int {
        val x = parts(a)
        val y = parts(b)
        for (i in 0 until maxOf(x.size, y.size)) {
            val l = x.getOrNull(i) ?: "0"
            val r = y.getOrNull(i) ?: "0"
            val ln = l.toLongOrNull()
            val rn = r.toLongOrNull()
            val c = if (ln != null && rn != null) ln.compareTo(rn) else l.compareTo(r)
            if (c != 0) return c
        }
        return 0
    }

    private fun parts(version: String) = version.trim().removePrefix("v").split('.', '-', '+')
}

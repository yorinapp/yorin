package mihon.feature.account.setup

import yorin.account.SetupResult

/** What a Sources page or the account screen reads of setup sync. */
data class SetupStatus(
    val enabled: Boolean = true,
    val running: Boolean = false,
    val result: SetupResult? = null,
    val sheetOpen: Boolean = false,
    /** Set once a sync changed something; the snackbar clears it. */
    val notice: SetupResult? = null,
    /** Install all is running: (done, total). */
    val installing: Pair<Int, Int>? = null,
) {
    val total: Int get() = result?.total ?: 0
    val ready: Int get() = result?.ready?.size ?: 0
    val needsYou: Int get() = result?.needsYou?.size ?: 0
    val failed: Int get() = result?.failed?.size ?: 0
    val unavailable: Int get() = result?.unavailable?.size ?: 0
}

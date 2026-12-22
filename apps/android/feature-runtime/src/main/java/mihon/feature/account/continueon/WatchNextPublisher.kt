package mihon.feature.account.continueon

import yorin.account.NowPlayingRecord

interface WatchNextPublisher {
    val active: Boolean
    fun publish(record: NowPlayingRecord)
    fun onProgramDismissed(programId: Long, onComplete: () -> Unit)
}

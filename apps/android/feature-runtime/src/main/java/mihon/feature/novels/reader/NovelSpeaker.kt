package mihon.feature.novels.reader

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.speech.tts.Voice

/**
 * Read aloud with the system's TextToSpeech (docs/NOVELS_PLAN.md, "Reader customisation"): speaks a chapter's
 * sentences from one of them and reports each as it starts. Only a few sentences are queued ahead, so a change of
 * speed, voice or position takes effect within a sentence or two.
 */
class NovelSpeaker(context: Context, private val listener: Listener) {

    interface Listener {
        fun onSentence(index: Int)

        /** The last queued sentence was spoken. */
        fun onFinished()
        fun onError()

        /** Another app took the audio for good (pause) or for a moment; [gained] when it is given back. */
        fun onFocus(gained: Boolean)
    }

    private val appContext = context.applicationContext
    private val main = Handler(Looper.getMainLooper())
    private val audio = appContext.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private var engine: TextToSpeech? = null
    private var ready = false
    private var queued: (() -> Unit)? = null
    private var generation = 0
    private var sentences: List<String> = emptyList()
    private var nextToQueue = 0
    private var focus: AudioFocusRequest? = null

    var failed = false
        private set

    init {
        engine = TextToSpeech(appContext) { status ->
            main.post {
                ready = status == TextToSpeech.SUCCESS
                failed = !ready
                if (ready) {
                    engine?.setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_MEDIA)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                            .build(),
                    )
                    engine?.setOnUtteranceProgressListener(progress)
                    queued?.invoke()
                } else {
                    listener.onError()
                }
                queued = null
            }
        }
    }

    /** The installed voices, by language then name. */
    fun voices(): List<Voice> =
        runCatching { engine?.voices.orEmpty().filter { !it.features.contains("notInstalled") } }
            .getOrDefault(emptyList())
            .sortedWith(compareBy({ it.locale.displayName }, { it.name }))

    /** Speaks [list] from [from]; [voiceId] blank is the system's default voice. */
    fun speak(list: List<String>, from: Int, rate: Double, voiceId: String) {
        val start = {
            val tts = engine
            if (tts != null && requestFocus()) {
                generation++
                tts.stop()
                tts.setSpeechRate(rate.toFloat())
                val voice = voices().firstOrNull { it.name == voiceId } ?: tts.defaultVoice
                if (voice != null) runCatching { tts.voice = voice }
                sentences = list
                nextToQueue = from.coerceIn(0, list.size)
                repeat(WINDOW) { queueNext() }
                if (list.isEmpty() || from >= list.size) listener.onFinished()
            } else {
                listener.onError()
            }
        }
        if (ready) start() else queued = start
    }

    /** Stops speaking but keeps the audio focus, so [speak] can go on. */
    fun pause() {
        generation++
        queued = null
        engine?.stop()
    }

    fun stop() {
        generation++
        queued = null
        engine?.stop()
        abandonFocus()
    }

    fun release() {
        stop()
        engine?.shutdown()
        engine = null
    }

    private fun queueNext() {
        val index = nextToQueue
        if (index >= sentences.size) return
        nextToQueue++
        engine?.speak(sentences[index], TextToSpeech.QUEUE_ADD, Bundle.EMPTY, "$generation:$index")
    }

    private val progress = object : UtteranceProgressListener() {
        override fun onStart(utteranceId: String) {
            val (gen, index) = parse(utteranceId) ?: return
            main.post {
                if (gen != generation) return@post
                listener.onSentence(index)
                queueNext()
            }
        }

        override fun onDone(utteranceId: String) {
            val (gen, index) = parse(utteranceId) ?: return
            main.post { if (gen == generation && index == sentences.lastIndex) listener.onFinished() }
        }

        @Deprecated("Deprecated in Java")
        override fun onError(utteranceId: String) {
            val (gen, _) = parse(utteranceId) ?: return
            main.post { if (gen == generation) listener.onError() }
        }

        private fun parse(id: String): Pair<Int, Int>? {
            val gen = id.substringBefore(':').toIntOrNull() ?: return null
            val index = id.substringAfter(':').toIntOrNull() ?: return null
            return gen to index
        }
    }

    private fun requestFocus(): Boolean {
        if (focus != null) return true
        val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build(),
            )
            .setOnAudioFocusChangeListener { change ->
                main.post { listener.onFocus(change == AudioManager.AUDIOFOCUS_GAIN) }
            }
            .build()
        val granted = audio.requestAudioFocus(request) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        if (granted) focus = request
        return granted
    }

    private fun abandonFocus() {
        focus?.let { audio.abandonAudioFocusRequest(it) }
        focus = null
    }

    private companion object {
        const val WINDOW = 2
    }
}

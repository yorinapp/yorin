package mihon.feature.translation

import com.google.android.gms.tasks.Task
import com.google.mlkit.common.model.DownloadConditions
import com.google.mlkit.common.model.RemoteModelManager
import com.google.mlkit.nl.languageid.LanguageIdentification
import com.google.mlkit.nl.translate.TranslateLanguage
import com.google.mlkit.nl.translate.TranslateRemoteModel
import com.google.mlkit.nl.translate.Translation
import com.google.mlkit.nl.translate.TranslatorOptions
import kotlinx.coroutines.suspendCancellableCoroutine
import yorin.core.translation.DeviceTranslator
import yorin.core.translation.TranslationFailure
import yorin.core.translation.TranslationLanguages
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

/** Google ML Kit on-device translation: a model of about 30 MB per language, downloaded on first use. */
class MlKitTranslator : DeviceTranslator {
    override val engineId = "mlkit"

    private val models = RemoteModelManager.getInstance()

    /** ML Kit's code for one of ours; null when ML Kit has no model for it. */
    fun mlKitCode(code: String): String? {
        val tag = when (code) {
            "zh-Hans", "zh-Hant" -> "zh"
            "pt-PT" -> "pt"
            "fil" -> "tl"
            "nb" -> "no"
            // ML Kit knows languages, not scripts: `sr-Latn` is Serbian, written in Latin by the engine afterwards.
            else -> TranslationLanguages.baseCode(code)
        }
        return TranslateLanguage.fromLanguageTag(tag)
    }

    fun supports(code: String) = mlKitCode(code) != null

    override suspend fun translate(texts: List<String>, source: String, target: String): List<String> {
        val to = mlKitCode(target) ?: throw unsupported(target)
        val from = if (source ==
            TranslationLanguages.AUTO
        ) {
            detect(texts)
        } else {
            mlKitCode(source) ?: throw unsupported(source)
        }
        if (from == to) return texts
        val translator = Translation.getClient(
            TranslatorOptions.Builder().setSourceLanguage(from).setTargetLanguage(to).build(),
        )
        try {
            translator.downloadModelIfNeeded(DownloadConditions.Builder().build()).await()
            return texts.map { translator.translate(it).await() }
        } finally {
            translator.close()
        }
    }

    private suspend fun detect(texts: List<String>): String {
        val sample = texts.joinToString("\n").take(600)
        val tag = LanguageIdentification.getClient().identifyLanguage(sample).await()
        if (tag == "und") {
            throw TranslationFailure(
                TranslationFailure.Kind.DEVICE,
                "The language could not be detected: choose it in From",
            )
        }
        return TranslateLanguage.fromLanguageTag(tag) ?: throw unsupported(tag)
    }

    private fun unsupported(code: String) =
        TranslationFailure(TranslationFailure.Kind.UNSUPPORTED, "On-device translation has no model for $code")

    /** The language tags whose models are on the device. */
    suspend fun downloaded(): List<String> =
        models.getDownloadedModels(TranslateRemoteModel::class.java).await().map { it.language }.sorted()

    /** Every language ML Kit has a model for. */
    fun available(): List<String> = TranslateLanguage.getAllLanguages().sorted()

    suspend fun download(languageTag: String) {
        models.download(TranslateRemoteModel.Builder(languageTag).build(), DownloadConditions.Builder().build()).await()
    }

    suspend fun delete(languageTag: String) {
        models.deleteDownloadedModel(TranslateRemoteModel.Builder(languageTag).build()).await()
    }

    private suspend fun <T> Task<T>.await(): T = suspendCancellableCoroutine { cont ->
        addOnSuccessListener { cont.resume(it) }
        addOnFailureListener { cont.resumeWithException(it) }
    }
}

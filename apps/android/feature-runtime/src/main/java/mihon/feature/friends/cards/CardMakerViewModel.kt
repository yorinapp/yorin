package mihon.feature.friends.cards

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream

/** "Make a card" from a capture: the image and the series it came from. */
class CardMakeRequest(val image: Bitmap, val series: CardSeriesContext)

/** Holds the capture being made into a card across configuration changes; the pull itself lives in the repository. */
class CardMakerViewModel(val repository: CardRepository) : ViewModel() {

    val request: StateFlow<CardMakeRequest?>
        field = MutableStateFlow<CardMakeRequest?>(null)

    private val _started = MutableStateFlow(false)
    val started = _started.asStateFlow()

    /** The optional character name for this card only: never prefilled, forgotten on close. */
    private val _name = MutableStateFlow("")
    val name = _name.asStateFlow()

    fun setName(value: String) {
        _name.value = CardRules.limitedNameInput(value)
    }

    fun open(image: Bitmap, series: CardSeriesContext) {
        repository.resetPull()
        _started.value = false
        _name.value = ""
        request.value = CardMakeRequest(image, series)
        viewModelScope.launch { repository.me?.let { repository.loadPulledToday(it) } }
    }

    fun close() {
        request.value = null
        _started.value = false
        _name.value = ""
        repository.resetPull()
    }

    /** Back to the crop after a failed pull. */
    fun retry() {
        repository.resetPull()
        _started.value = false
    }

    /** [frame]: the crop frame in the image's pixels (past the image when zoomed out). */
    fun summon(frame: CardBox) {
        val current = request.value ?: return
        val name = CardRules.normalizedName(_name.value)
        _started.value = true
        viewModelScope.launch {
            val export = CardCrop.export(current.image.width.toFloat(), current.image.height.toFloat(), frame)
            val jpeg = withContext(Dispatchers.Default) { cropJpeg(current.image, export) }
            repository.pullCard(jpeg, current.series, name, export.fill)
        }
    }

    companion object {
        /** The frame's pixels, at most 1428 × 2028, JPEG quality 85: #808080 where the image doesn't reach. */
        fun cropJpeg(image: Bitmap, export: CardCropExport): ByteArray {
            val output = Bitmap.createBitmap(export.width, export.height, Bitmap.Config.ARGB_8888)
            val rect = export.image
            Canvas(output).apply {
                drawColor(CardCrop.FILL_ARGB)
                drawBitmap(
                    image,
                    null,
                    RectF(rect.left, rect.top, rect.right, rect.bottom),
                    Paint(Paint.FILTER_BITMAP_FLAG),
                )
            }
            return ByteArrayOutputStream().use {
                output.compress(Bitmap.CompressFormat.JPEG, CardRules.JPEG_QUALITY, it)
                it.toByteArray()
            }
        }
    }
}

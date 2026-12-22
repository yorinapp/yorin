package yorin.designsystem.components

import android.graphics.Bitmap
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.unit.dp
import com.google.zxing.BarcodeFormat
import com.google.zxing.EncodeHintType
import com.google.zxing.WriterException
import com.google.zxing.common.BitMatrix
import com.google.zxing.qrcode.QRCodeWriter
import com.google.zxing.qrcode.decoder.ErrorCorrectionLevel
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.material.AlertDialog
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.tvFocusOnEnter

private fun qrBitmap(text: String): Bitmap {
    return QRCodeWriter().encode(
        text,
        BarcodeFormat.QR_CODE,
        0,
        0,
        mapOf(
            EncodeHintType.CHARACTER_SET to "UTF-8",
            EncodeHintType.ERROR_CORRECTION to ErrorCorrectionLevel.M,
            EncodeHintType.MARGIN to 0,
        ),
    ).toBitmap()
}

fun qrImageBitmap(text: String): ImageBitmap = qrBitmap(text).asImageBitmap()

private fun BitMatrix.toBitmap(): Bitmap {
    val data = IntArray(width * height) { index ->
        if (this[index % width, index / width]) {
            android.graphics.Color.BLACK
        } else {
            android.graphics.Color.WHITE
        }
    }
    return Bitmap.createBitmap(data, width, height, Bitmap.Config.ARGB_8888)
}

@Composable
fun YorinQrLinkFallback(
    url: String,
    onDismissRequest: () -> Unit,
) {
    val qr = remember(url) {
        try {
            qrImageBitmap(url)
        } catch (_: WriterException) {
            null
        }
    }
    AlertDialog(
        onDismissRequest = onDismissRequest,
        modifier = Modifier.tvFocusOnEnter(),
        title = { Text(stringResource(MR.strings.tv_link_title)) },
        text = {
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Text(stringResource(MR.strings.tv_link_message))
                if (qr != null) {
                    Box(
                        Modifier.size(220.dp).clip(RoundedCornerShape(16.dp)).background(Color.White).padding(12.dp),
                    ) {
                        Image(
                            qr,
                            contentDescription = null,
                            filterQuality = FilterQuality.None,
                            modifier = Modifier.fillMaxSize(),
                        )
                    }
                }
                Text(url, style = MaterialTheme.typography.bodySmall)
            }
        },
        confirmButton = {
            YorinButton(onDismissRequest) { Text(stringResource(MR.strings.action_ok)) }
        },
    )
}

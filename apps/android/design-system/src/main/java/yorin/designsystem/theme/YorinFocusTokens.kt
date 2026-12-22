package yorin.designsystem.theme

import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp

object YorinFocusTokens {
    val FocusFill = Color(0xFFF2F2F5)
    val FocusContent = Color(0xFF121216)
    val FocusContentVariant = Color(0xFF4A4A55)
    val FocusRingColor = Color.White
    val FocusRingHairline = Color.Black.copy(alpha = 0.5f)
    val FocusRingWidth = 3.dp
    val FocusCornerRadius = 12.dp
    val CardFocusScale = 1.1f
    val RowFocusScale = 1.05f
    val SidePanelWidth = 640.dp
    val SidePanelColor = Color(0xFF17171D)
    val SidePanelScrim = Brush.horizontalGradient(listOf(Color.Transparent, Color.Black.copy(alpha = 0.72f)))
    val DialogScrimColor = Color.Black.copy(alpha = 0.65f)
    val TvBackgroundColor = Color(0xFF0C0C10)
    val SafeHorizontal = 48.dp
    val SafeVertical = 27.dp
}

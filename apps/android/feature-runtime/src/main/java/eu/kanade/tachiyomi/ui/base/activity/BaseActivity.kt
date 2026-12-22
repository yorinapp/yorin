package eu.kanade.tachiyomi.ui.base.activity

import android.content.Context
import android.os.Bundle
import android.view.KeyEvent
import android.view.MotionEvent
import androidx.appcompat.app.AppCompatActivity
import eu.kanade.tachiyomi.ui.base.delegate.SecureActivityDelegate
import eu.kanade.tachiyomi.ui.base.delegate.SecureActivityDelegateImpl
import eu.kanade.tachiyomi.ui.base.delegate.ThemingDelegate
import eu.kanade.tachiyomi.ui.base.delegate.ThemingDelegateImpl
import eu.kanade.tachiyomi.util.system.prepareTabletUiContext
import eu.kanade.tachiyomi.util.system.prepareTvContext
import mihon.app.di.appGraph
import tachiyomi.presentation.core.util.GamepadInputHandler
import tachiyomi.presentation.core.util.GamepadMaps

open class BaseActivity :
    AppCompatActivity(),
    SecureActivityDelegate by SecureActivityDelegateImpl(),
    ThemingDelegate by ThemingDelegateImpl() {

    protected open val gamepadMap: Map<Int, Int>? = GamepadMaps.BROWSE
    private val gamepad = lazy(LazyThreadSafetyMode.NONE) { gamepadMap?.let(::GamepadInputHandler) }

    override fun attachBaseContext(newBase: Context) {
        val graph = newBase.appGraph
        super.attachBaseContext(
            newBase.prepareTvContext(graph.deviceCapabilities.isDpad).prepareTabletUiContext(graph.uiPreferences),
        )
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        applyAppTheme(this)
        super.onCreate(savedInstanceState)
    }

    protected open fun dispatchMappedKeyEvent(event: KeyEvent): Boolean = super.dispatchKeyEvent(event)

    override fun dispatchKeyEvent(event: KeyEvent): Boolean =
        gamepad.value?.dispatchKeyEvent(event, ::dispatchMappedKeyEvent) ?: dispatchMappedKeyEvent(event)

    override fun dispatchGenericMotionEvent(ev: MotionEvent): Boolean =
        gamepad.value?.dispatchGenericMotionEvent(ev, ::dispatchKeyEvent) == true ||
            super.dispatchGenericMotionEvent(ev)

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (!hasFocus && gamepad.isInitialized()) gamepad.value?.reset()
    }

    override fun onStop() {
        super.onStop()
        if (gamepad.isInitialized()) gamepad.value?.reset()
    }
}

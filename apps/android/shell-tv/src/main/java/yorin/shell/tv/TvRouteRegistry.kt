package yorin.shell.tv

import cafe.adriel.voyager.core.screen.Screen
import yorin.navigation.Route
import yorin.navigation.RouteRegistry

class TvRouteRegistry(private val factory: (Route) -> Screen) : RouteRegistry<Screen> {
    internal fun resolveUnwrapped(route: Route): Screen = factory(route)

    override fun resolve(route: Route): Screen {
        val screen = resolveUnwrapped(route)
        return if (route.isUtilityRoute) TvUtilityHostScreen(screen, showSideMenuOffset = false) else screen
    }
}

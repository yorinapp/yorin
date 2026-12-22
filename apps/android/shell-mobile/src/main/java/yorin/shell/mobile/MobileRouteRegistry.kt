package yorin.shell.mobile

import cafe.adriel.voyager.core.screen.Screen
import yorin.navigation.Route
import yorin.navigation.RouteRegistry

class MobileRouteRegistry(private val factory: (Route) -> Screen) : RouteRegistry<Screen> {
    override fun resolve(route: Route): Screen = factory(route)
}

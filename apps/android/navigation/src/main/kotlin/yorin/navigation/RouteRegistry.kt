package yorin.navigation

interface RouteRegistry<S : Any> {
    fun resolve(route: Route): S
}

interface AppNavigator {
    fun push(route: Route)
    fun replace(route: Route)
    fun pop(): Boolean
}

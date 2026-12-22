package mihon.app.di

import android.content.Context
import mihon.core.metro.metroGraph

val Context.appGraph: FeatureRuntimeGraph
    get() = metroGraph<FeatureRuntimeGraph>()

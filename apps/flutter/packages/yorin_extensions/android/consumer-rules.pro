# Extensions are loaded at runtime and link against these by name: R8 must keep them in a release build of the app
# (as apps/android/app/proguard-rules.pro and apps/android/source-api/consumer-proguard.pro do for Mihon).
-keepattributes Signature, *Annotation*, InnerClasses
-keep,allowshrinking class * extends uy.kohesive.injekt.api.FullTypeReference

# Every member, private ones too: Keiyoushi's extensions read HttpSource's `headers$delegate` (and the anime
# counterpart) by reflection to rebuild headers, so R8 must neither rename nor drop them. Native Android gets this
# from -dontobfuscate in apps/android/app/proguard-rules.pro.
-keep class eu.kanade.tachiyomi.source.** { *; }
-keep class eu.kanade.tachiyomi.animesource.** { *; }
-keep class eu.kanade.tachiyomi.torrentutils.** { public protected *; }
-keep class eu.kanade.tachiyomi.network.** { public protected *; }
-keep class eu.kanade.tachiyomi.util.** { public protected *; }
-keep class eu.kanade.tachiyomi.AppInfo { public protected *; }
-keep class tachiyomi.core.common.util.lang.** { public protected *; }
-keep class mihon.core.common.extensions.** { public protected *; }

-keep,allowoptimization class androidx.preference.** { public protected *; }
-keep,allowoptimization class kotlin.** { public protected *; }
-keep,allowoptimization class kotlinx.coroutines.** { public protected *; }
-keep,allowoptimization class kotlinx.serialization.** { public protected *; }
-keep,allowoptimization class okhttp3.** { public protected *; }
-keep,allowoptimization class okio.** { public protected *; }
-keep,allowoptimization class org.jsoup.** { public protected *; }
-keep,allowoptimization class rx.** { public protected *; }
-keep,allowoptimization class fi.iki.elonen.** { public protected *; }
-keep,allowoptimization class uy.kohesive.injekt.** { public protected *; }

-keep,includedescriptorclasses class eu.kanade.**$$serializer { *; }
-keepclassmembers class eu.kanade.** { *** Companion; }
-keepclasseswithmembers class eu.kanade.** { kotlinx.serialization.KSerializer serializer(...); }
-dontwarn sun.misc.**
-keep,allowoptimization class okhttp3.brotli.** { public protected *; }
-keep,allowoptimization class okhttp3.logging.** { public protected *; }
-keep,allowoptimization class okhttp3.dnsoverhttps.** { public protected *; }
-dontwarn org.brotli.**
-dontwarn com.github.luben.zstd.**

# Libraries with JNI parts look their classes, fields and methods up by name from C (FindClass, GetFieldID): R8 must
# keep them whole. zstd-kmp's JniZstd finds com.squareup.zstd.ZstdCompressor/ZstdDecompressor that way; without
# this a release build aborts (SIGABRT, ClassNotFoundException) on the first zstd-encoded response. QuickJs reaches
# its Java wrapper classes the same way.
-keep class com.squareup.zstd.** { *; }
-keep class okhttp3.zstd.** { *; }
-keep class app.cash.quickjs.** { *; }
-keep class org.brotli.** { *; }
-keepclasseswithmembernames,includedescriptorclasses class * { native <methods>; }

# The Aidoku engine (libyorin_aidoku_jni.so) calls the host's `fetch`, `get`, `set` and `log` by name over JNI.
-keep class app.yorin.yorin_extensions.aidoku.AidokuHost { public *; }
-keep class mihon.feature.aidoku.AidokuNative { *; }

# Step 4 source hosts: Kotatsu parser files, Shosetsu Lua extensions and IReader extensions link against the host's
# declarations of their APIs by name, and the Kotatsu bridge is defined again from its own dex.
-keep class app.yorin.sourcehosts.** { *; }
-keep class org.koitharu.kotatsu.parsers.** { *; }
-keep class ireader.core.** { *; }
-keep,allowoptimization class org.luaj.vm2.** { public protected *; }
-keep,allowoptimization class io.ktor.** { public protected *; }
-keep,allowoptimization class com.fleeksoft.ksoup.** { public protected *; }
-dontwarn javax.script.**
-dontwarn org.apache.bcel.**
-dontwarn org.slf4j.**
-dontwarn java.lang.management.**

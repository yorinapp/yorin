-dontobfuscate

# Injekt reads the injected type from the generic superclass of its type tokens
-keepattributes Signature
-keep,allowshrinking class * extends uy.kohesive.injekt.api.FullTypeReference

# Keep common dependencies used in extensions
-keep,allowoptimization class androidx.preference.** { public protected *; }
-keep,allowoptimization class kotlin.** { public protected *; }
-keep,allowoptimization class kotlinx.coroutines.** { public protected *; }
-keep,allowoptimization class kotlinx.serialization.** { public protected *; }
-keep,allowoptimization class kotlin.time.** { public protected *; }
-keep,allowoptimization class okhttp3.** { public protected *; }
-keep,allowoptimization class okio.** { public protected *; }
-keep,allowoptimization class org.jsoup.** { public protected *; }
-keep,allowoptimization class rx.** { public protected *; }
-keep,allowoptimization class app.cash.quickjs.** { public protected *; }
-keep,allowoptimization class uy.kohesive.injekt.** { public protected *; }
-keep,allowoptimization class com.squareup.zstd.** { public protected *; }

-keepclassmembers class * implements java.io.Serializable {
    java.lang.Object writeReplace();
    java.lang.Object readResolve();
}

# Provided by the OEM at runtime when supported
-dontwarn androidx.window.extensions.**
-dontwarn androidx.window.sidecar.**

##---------------Begin: proguard configuration for RxJava 1.x  ----------
-dontwarn sun.misc.**

-keepclassmembers class rx.internal.util.unsafe.*ArrayQueue*Field* {
   long producerIndex;
   long consumerIndex;
}

-keepclassmembers class rx.internal.util.unsafe.BaseLinkedQueueProducerNodeRef {
    rx.internal.util.atomic.LinkedQueueNode producerNode;
}

-keepclassmembers class rx.internal.util.unsafe.BaseLinkedQueueConsumerNodeRef {
    rx.internal.util.atomic.LinkedQueueNode consumerNode;
}

-dontnote rx.internal.util.PlatformDependent
##---------------End: proguard configuration for RxJava 1.x  ----------

##---------------Begin: proguard configuration for okhttp  ----------
-keepclasseswithmembers class okhttp3.MultipartBody$Builder { *; }
##---------------End: proguard configuration for okhttp  ----------

##---------------Begin: proguard configuration for kotlinx.serialization  ----------
-keepattributes *Annotation*, InnerClasses
-dontnote kotlinx.serialization.** # core serialization annotations

# kotlinx-serialization-json specific. Add this if you have java.lang.NoClassDefFoundError kotlinx.serialization.json.JsonObjectSerializer
-keepclassmembers class kotlinx.serialization.json.** {
    *** Companion;
}
-keepclasseswithmembers class kotlinx.serialization.json.** {
    kotlinx.serialization.KSerializer serializer(...);
}

-keep,includedescriptorclasses class eu.kanade.**$$serializer { *; }
-keepclassmembers class eu.kanade.** {
    *** Companion;
}
-keepclasseswithmembers class eu.kanade.** {
    kotlinx.serialization.KSerializer serializer(...);
}

# Shiori's models (Friends/Supabase, Cards, habits, updater) live outside eu.kanade
-keep,includedescriptorclasses class mihon.**$$serializer { *; }
-keepclassmembers class mihon.** {
    *** Companion;
}
-keepclasseswithmembers class mihon.** {
    kotlinx.serialization.KSerializer serializer(...);
}
-keep,includedescriptorclasses class tachiyomi.**$$serializer { *; }
-keepclassmembers class tachiyomi.** {
    *** Companion;
}
-keepclasseswithmembers class tachiyomi.** {
    kotlinx.serialization.KSerializer serializer(...);
}

-keep,includedescriptorclasses class yorin.account.**$$serializer { *; }
-keepclassmembers class yorin.account.** {
    *** Companion;
}
-keepclasseswithmembers class yorin.account.** {
    kotlinx.serialization.KSerializer serializer(...);
}

-keep class kotlinx.serialization.**
-keepclassmembers class kotlinx.serialization.** {
    <methods>;
}
##---------------End: proguard configuration for kotlinx.serialization  ----------

# XmlUtil
-keep public enum nl.adaptivity.xmlutil.EventType { *; }

# KotlinX Datetime
-keep,allowoptimization class kotlinx.datetime.** { public protected *; }

# Methods called by Shizuku only
-keepclassmembers class mihon.app.shizuku.ShellInterface {
    public <init>();
    public void destroy();
}

# JNI: the Rust library (torrent-core) looks these up by name
-keep class mihon.feature.media.torrent.TorrentNative {
    native <methods>;
}

# JNI: the Rust library (aidoku-core) looks these up by name
-keep class mihon.feature.aidoku.AidokuNative {
    native <methods>;
}
-keep class mihon.feature.aidoku.AidokuHost {
    public *;
}

# smbj (SMB shared folders): its event bus (mbassador) finds handlers by annotation; Kerberos and javax.el are unused
-keep class com.hierynomus.** { *; }
-keepclassmembers class * {
    @net.engio.mbassy.listener.Handler *;
}
-dontwarn javax.el.**
-dontwarn org.ietf.jgss.**
-dontwarn org.slf4j.impl.**

# Web views call these from JavaScript; nothing in Kotlin does, so R8 would remove or merge them (the novel reader
# then never reports "ready" and shows a blank page).
-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}
-keep class mihon.feature.novels.reader.NovelHostBridge { *; }

# Google ML Kit (on-device translation, language ID, text recognition). Its components are found through manifest
# meta-data and created by reflection; R8 full mode removed their constructors, so RemoteModelManager.getInstance()
# crashed the reader in minified builds.
-keep class * implements com.google.firebase.components.ComponentRegistrar { <init>(); }
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_** { *; }
-dontwarn com.google.mlkit.**

# llama.cpp on-device translation: libyorin_llama.so binds these by name (JNI), so R8 must not rename or strip them.
-keep class mihon.llama.LlamaNative { *; }
-keepclasseswithmembernames class * { native <methods>; }

# Source hosts: user-added Kotatsu parsers and IReader extensions are linked against these at run time, by name
-keep,allowoptimization class org.koitharu.kotatsu.parsers.** { public protected *; }
-keep,allowoptimization class ireader.core.** { public protected *; }
-keep,allowoptimization class app.yorin.sourcehosts.** { public protected *; }
-keep,allowoptimization class io.ktor.** { public protected *; }
-keep,allowoptimization class com.fleeksoft.ksoup.** { public protected *; }
-dontwarn javax.script.**
-dontwarn org.apache.bcel.**
-dontwarn org.luaj.vm2.**

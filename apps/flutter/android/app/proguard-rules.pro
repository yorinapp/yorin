# As native Android (apps/android/app/proguard-rules.pro): no renaming. Mihon and Aniyomi extensions are loaded at
# runtime and reach the app's classes and members by name and by reflection (Keiyoushi's lib checks for
# `CloudflareInterceptor` by class name and reads `HttpSource.headers$delegate`), so every name must stay as written.
# Shrinking still runs; packages/yorin_extensions/android/consumer-rules.pro keeps what extensions link against.
-dontobfuscate

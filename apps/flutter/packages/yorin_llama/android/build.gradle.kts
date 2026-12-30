// The Android side of yorin_llama: no Kotlin, only libyorin_llama.so (src/CMakeLists.txt: llama.cpp from the pinned
// official source plus the C API), arm64-v8a only. Dart loads it with dart:ffi; other ABIs have no library and the app
// shows the AI models as not supported there.

group = "app.yorin.yorin_llama"
version = "1.0-SNAPSHOT"

buildscript {
    repositories {
        google()
        mavenCentral()
    }
    dependencies {
        classpath("com.android.tools.build:gradle:9.3.1")
    }
}

rootProject.allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

plugins {
    id("com.android.library")
}

android {
    namespace = "app.yorin.yorin_llama"
    compileSdk = 36

    defaultConfig {
        minSdk = 24
        ndk {
            abiFilters += listOf("arm64-v8a")
        }
        externalNativeBuild {
            cmake {
                arguments += listOf("-DCMAKE_BUILD_TYPE=Release", "-DANDROID_STL=c++_static")
                // Release flags in debug builds too: an unoptimised llama.cpp is too slow to try a model with.
                cppFlags += listOf("-O3")
                cFlags += listOf("-O3")
            }
        }
    }

    externalNativeBuild {
        cmake {
            path = file("../src/CMakeLists.txt")
        }
    }
}

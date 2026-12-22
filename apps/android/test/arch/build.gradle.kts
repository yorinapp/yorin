import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    alias(libs.plugins.kotlin.jvm)
    alias(mihonx.plugins.spotless)
}

java {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
}

kotlin {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_17)
    }
}

tasks.withType<Test> {
    useJUnitPlatform()
    maxHeapSize = "2g"
    systemProperty("yorin.androidRoot", rootProject.projectDir.absolutePath)
    inputs.files(
        fileTree(rootProject.projectDir) {
            include(
                "**/src/main/**/*.kt",
                "app/build.gradle.kts",
                "feature-runtime/build.gradle.kts",
                "shell-mobile/build.gradle.kts",
                "shell-tv/build.gradle.kts",
            )
            exclude("**/build/**", "**/.*/**")
        },
    ).withPathSensitivity(PathSensitivity.RELATIVE)
}

dependencies {
    testImplementation(libs.konsist)
    testImplementation(libs.bundles.test)
    testRuntimeOnly(libs.junit.platform.launcher)
}

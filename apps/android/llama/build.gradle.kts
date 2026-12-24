import java.net.URI
import java.security.MessageDigest

plugins {
    alias(mihonx.plugins.android.library)
    alias(mihonx.plugins.spotless)
}

// llama.cpp, from the official ggml-org source archive of one pinned release tag (never a fork or a prebuilt binary).
// Same tag as iOS and desktop should use; to update: change both lines, `shasum -a 256` the new archive.
val llamaTag = "b13649"
val llamaSha256 = "f57ceea33ba0587eacf749fb525ddc46dc87bed6763ea2849e9d9c406bc3163c"

abstract class FetchLlamaCpp : DefaultTask() {
    @get:Input abstract val tag: Property<String>

    @get:Input abstract val sha256: Property<String>

    @get:Internal abstract val cacheDir: DirectoryProperty

    @get:OutputDirectory abstract val source: DirectoryProperty

    @get:Inject abstract val archives: ArchiveOperations

    @get:Inject abstract val fs: FileSystemOperations

    @TaskAction
    fun fetch() {
        val dir = cacheDir.get().asFile.apply { mkdirs() }
        val archive = File(dir, "llama.cpp-${tag.get()}.tar.gz")
        fun ok() = archive.exists() && sha(archive) == sha256.get()
        if (!ok()) {
            URI("https://github.com/ggml-org/llama.cpp/archive/refs/tags/${tag.get()}.tar.gz").toURL().openStream()
                .use { input -> archive.outputStream().use { input.copyTo(it) } }
            check(ok()) { "llama.cpp ${tag.get()} does not match the pinned sha256" }
        }
        fs.delete { delete(source) }
        fs.copy {
            from(archives.tarTree(archives.gzip(archive)))
            into(source)
            eachFile { relativePath = RelativePath(true, *relativePath.segments.drop(1).toTypedArray()) }
            includeEmptyDirs = false
        }
    }

    private fun sha(f: File) = MessageDigest.getInstance("SHA-256").digest(f.readBytes())
        .joinToString("") { "%02x".format(it) }
}

val fetchLlamaCpp = tasks.register<FetchLlamaCpp>("fetchLlamaCpp") {
    tag.set(llamaTag)
    sha256.set(llamaSha256)
    cacheDir.set(gradle.gradleUserHomeDir.resolve("yorin-llama"))
    source.set(layout.buildDirectory.dir("llama.cpp"))
}

android {
    namespace = "mihon.llama"

    defaultConfig {
        // The model needs 6 GB of RAM, so it is for 64-bit phones only; every other ABI loads nothing and reports
        // the feature as unavailable.
        ndk { abiFilters += "arm64-v8a" }
        externalNativeBuild {
            cmake {
                arguments += "-DLLAMA_SRC=${layout.buildDirectory.dir("llama.cpp").get().asFile.absolutePath}"
            }
        }
    }
    externalNativeBuild {
        cmake {
            path("src/main/cpp/CMakeLists.txt")
            version = "3.22.1"
        }
    }
}

tasks.matching { it.name.startsWith("configureCMake") || it.name.startsWith("generateJsonModel") }.configureEach {
    dependsOn(fetchLlamaCpp)
}
tasks.named("preBuild") { dependsOn(fetchLlamaCpp) }

dependencies {
    implementation(libs.kotlinx.coroutines.core)
}

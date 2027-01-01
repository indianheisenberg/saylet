import org.gradle.process.ExecOperations
import javax.inject.Inject

plugins { id("com.android.application") }

val repo = rootDir.resolve("../..").canonicalFile
// 64-bit only: the speech engine doesn't build for 32-bit ARM. x86_64 is for emulators and Chromebooks.
val targets = mapOf("arm64-v8a" to "aarch64-linux-android", "x86_64" to "x86_64-linux-android")
// The languages inside the app. Others are downloaded when the user adds them.
val bundled = "en,hi"
val version = providers.gradleProperty("appVersion").getOrElse("0.1.0")

android {
    namespace = "app.saylet"
    compileSdk = 36
    ndkVersion = "28.2.13676358"

    defaultConfig {
        applicationId = "app.saylet"
        minSdk = 29
        targetSdk = 36
        versionName = version
        versionCode = version.split(".").map(String::toInt).let { (a, b, c) -> a * 1_000_000 + b * 1_000 + c }.coerceAtLeast(1)
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        ndk { abiFilters += targets.keys }
        // -Pplay: the copy for Google Play, which updates only through Play
        buildConfigField("boolean", "PLAY", "${providers.gradleProperty("play").isPresent}")
        externalNativeBuild {
            cmake { arguments += "-DCORE_TARGET_DIR=$repo/target"; arguments += "-DANDROID_STL=none" }
        }
    }
    externalNativeBuild { cmake { path = file("src/main/cpp/CMakeLists.txt") } }

    // Every update must be signed with the same key, or Android refuses it: see README.md.
    val keystore = providers.environmentVariable("SAYLET_KEYSTORE").orNull
    signingConfigs {
        if (keystore != null) create("release") {
            storeFile = file(keystore)
            storePassword = System.getenv("SAYLET_KEYSTORE_PASSWORD")
            keyAlias = "saylet"
            keyPassword = System.getenv("SAYLET_KEYSTORE_PASSWORD")
        }
    }
    buildTypes {
        release { signingConfig = signingConfigs.getByName(if (keystore != null) "release" else "debug") }
    }
    buildFeatures { buildConfig = true }
    sourceSets.getByName("main").assets.directories += "$repo/assets/fonts"
    sourceSets.getByName("androidTest").assets.directories += "$repo/core/tests/data"
    // old aapt habit: files named .gz are unpacked while packaging, so the models are named .bin
    androidResources { noCompress += "bin" }
    lint { warningsAsErrors = false; abortOnError = true }
}

dependencies {
    androidTestImplementation("androidx.test:runner:1.7.0")
    androidTestImplementation("androidx.test.ext:junit:1.3.0")
    androidTestImplementation("androidx.test.uiautomator:uiautomator:2.3.0")
}

abstract class CargoBuild @Inject constructor(private val exec: ExecOperations) : DefaultTask() {
    @get:Input abstract val triple: Property<String>
    @get:Internal abstract val dir: DirectoryProperty

    @TaskAction fun run() {
        exec.exec {
            workingDir = dir.get().asFile
            // a static library needs no Android linker: CMake links it
            commandLine("cargo", "rustc", "--release", "-p", "saylet-core", "--lib", "--crate-type", "staticlib", "--target", triple.get())
        }
    }
}

abstract class BundleModels @Inject constructor(private val exec: ExecOperations) : DefaultTask() {
    @get:Input abstract val langs: Property<String>
    @get:InputFile abstract val catalog: RegularFileProperty
    @get:Internal abstract val dir: DirectoryProperty
    @get:OutputDirectory abstract val out: DirectoryProperty

    @TaskAction fun run() {
        val to = out.get().asFile.resolve("models").apply { deleteRecursively(); mkdirs() }
        val root = dir.get().asFile
        exec.exec { workingDir = root; commandLine("sh", "scripts/fetch_models.sh", langs.get()) }
        val text = catalog.get().asFile.readText()
        val packs = langs.get().split(",").map { l -> Regex("""\("$l", "[^"]*", "([^"]*)"\)""").find(text)!!.groupValues[1] }
        for (f in listOf("silero_vad.onnx.gz", "tinypar.tpar.gz", "tinylid.bin.gz") + packs.distinct()) {
            root.resolve("models/$f").copyTo(to.resolve("$f.bin"))
        }
    }
}

val cargo = targets.map { (abi, target) ->
    tasks.register<CargoBuild>("cargo_$abi") { triple = target; dir = repo }
}
tasks.configureEach { if (name.startsWith("buildCMake") || name.startsWith("configureCMake")) dependsOn(cargo) }

val models = tasks.register<BundleModels>("bundleModels") {
    langs = bundled
    catalog = repo.resolve("core/src/catalog.rs")
    dir = repo
}
androidComponents { onVariants { it.sources.assets?.addGeneratedSourceDirectory(models, BundleModels::out) } }

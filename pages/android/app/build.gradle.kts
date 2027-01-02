// The pages in Packages/PoopalzPages, drawn by Ouro UI for Android. For trying them: nothing here goes to people.
import com.android.ide.common.vectordrawable.Svg2Vector

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
}
/** Where a crash is told. CrashTest builds with -PreportsTo, and hears it itself. */
val reportsTo = providers.gradleProperty("reportsTo")
// What a page needs in AndroidManifest.xml is a file of its own in src/main/manifests.
androidComponents {
    onVariants { variant ->
        fileTree("src/main/manifests").files.sorted().forEach { variant.sources.manifests.addStaticManifestFile(it.path) }
        if (reportsTo.isPresent) variant.sources.manifests.addStaticManifestFile("src/press/reports.xml")
    }
}
android {
    namespace = "com.poopalz.pages"
    compileSdk = 37
    defaultConfig {
        applicationId = "com.poopalz.pages"
        minSdk = 28
        targetSdk = 36
        versionCode = 1
        versionName = "1"
        resValue("string", "reports_to", reportsTo.getOrElse("https://api.poopalz.com/v1/diagnostics"))
    }
    buildTypes { release { signingConfig = signingConfigs.getByName("debug") } }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    buildFeatures { compose = true; resValues = true }
    packaging { jniLibs { useLegacyPackaging = true; keepDebugSymbols += "**/*.so" } }
    sourceSets { getByName("main") { assets.directories.add("../../parts") } }
    lint { checkReleaseBuilds = false }
}
// A page's own build step goes above this line: the last line changes with every version of Ouro UI, and would clash with it.

/** Android can't draw an SVG, so this makes drawables of the iPhone app's pals with the converter Android Studio uses. */
abstract class PalDrawables : DefaultTask() {
    @get:InputFiles @get:PathSensitive(PathSensitivity.NAME_ONLY) abstract val art: ConfigurableFileCollection
    @get:OutputDirectory abstract val made: DirectoryProperty

    @TaskAction fun make() {
        val root = made.get().asFile.apply { deleteRecursively() }
        for (svg in art.files) {
            val name = svg.nameWithoutExtension
            val folder = root.resolve(if (name.endsWith("-night")) "drawable-night" else "drawable").apply { mkdirs() }
            val file = folder.resolve(name.removeSuffix("-night").replace(Regex("(?<!^)[A-Z]"), "_$0").lowercase() + ".xml")
            val trouble = file.outputStream().use { Svg2Vector.parseSvgToXml(svg.toPath(), it) }
            check(file.length() > 0) { "${svg.name}: $trouble" }
        }
    }
}
val palDrawables = tasks.register<PalDrawables>("palDrawables") {
    art.from(fileTree("../../../Poopalz/Resources/Assets.xcassets") { include("Pose*.imageset/*.svg") })
}
androidComponents {
    onVariants { it.sources.res?.addGeneratedSourceDirectory(palDrawables, PalDrawables::made) }
}
dependencies { implementation("bot.ouro.ui:ouro-app:0.39.0") }

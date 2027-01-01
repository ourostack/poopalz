// The pages in Packages/PoopalzPages, drawn by Ouro UI for Android. For trying them: nothing here goes to people.
plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
}
// What a page needs in AndroidManifest.xml is a file of its own in src/main/manifests.
androidComponents {
    onVariants { variant ->
        fileTree("src/main/manifests").files.sorted().forEach { variant.sources.manifests.addStaticManifestFile(it.path) }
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
    }
    buildTypes { release { signingConfig = signingConfigs.getByName("debug") } }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    buildFeatures { compose = true }
    packaging { jniLibs { useLegacyPackaging = true; keepDebugSymbols += "**/*.so" } }
    sourceSets { getByName("main") { assets.directories.add("../../parts") } }
    lint { checkReleaseBuilds = false }
}
dependencies { implementation("bot.ouro.ui:ouro-app:0.29.0") }

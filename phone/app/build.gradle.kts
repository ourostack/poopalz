// 50 drops drawn by Ouro HX and run by OuroApp, whose brain is Swift. Built as a shipped app is, not as a debug one.
plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
}
android {
    namespace = "com.poopalz.speed"
    compileSdk = 37
    defaultConfig {
        applicationId = "com.poopalz.speed"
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
    lint { checkReleaseBuilds = false }
}
dependencies { implementation("bot.ouro.ui:ouro-app:0.20.1") }

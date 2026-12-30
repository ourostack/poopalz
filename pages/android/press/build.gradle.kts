// Presses the app from outside it, as a finger does.
plugins { id("com.android.test") }
android {
    namespace = "com.poopalz.pages.test"
    compileSdk = 37
    defaultConfig {
        minSdk = 28
        targetSdk = 36
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }
    targetProjectPath = ":app"
    experimentalProperties["android.experimental.self-instrumenting"] = true
    buildTypes { create("press") { isDebuggable = true; signingConfig = signingConfigs.getByName("debug"); matchingFallbacks += "release" } }
}
dependencies {
    implementation("androidx.test:runner:1.7.0")
    implementation("androidx.test.ext:junit:1.3.0")
    implementation("androidx.test.uiautomator:uiautomator:2.4.1")
}

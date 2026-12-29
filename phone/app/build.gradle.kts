plugins { id("com.android.application") version "9.5.1" }
android {
    namespace = "com.poopalz.speed"
    compileSdk = 36
    defaultConfig {
        applicationId = "com.poopalz.speed"
        minSdk = 28
        targetSdk = 36
        versionCode = 1
        versionName = "1"
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }
    // The phone unpacks these files, so the test can start the two programs among them.
    packaging { jniLibs { useLegacyPackaging = true; keepDebugSymbols += "**/*.so" } }
}
dependencies {
    androidTestImplementation("androidx.test:runner:1.7.0")
    androidTestImplementation("androidx.test.ext:junit:1.3.0")
}

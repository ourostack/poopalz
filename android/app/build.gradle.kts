// Google's ids are public, so they live here. Blank turns that part off: no Google button, no pushes.
val googleClientId = ""
val firebaseProject = ""
val firebaseApp = ""
val firebaseKey = ""

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.compose.compiler)
}

android {
    namespace = "com.poopalz.app"
    compileSdk = 37
    defaultConfig {
        applicationId = "com.poopalz.app"
        minSdk = 26
        targetSdk = 36
        // CI passes its run number, so each upload to Google Play is newer than the last.
        versionCode = providers.gradleProperty("poopalz.build").getOrElse("1").toInt()
        versionName = "1.0"
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        buildConfigField("String", "GOOGLE_CLIENT_ID", "\"$googleClientId\"")
        buildConfigField("String", "FIREBASE_PROJECT", "\"$firebaseProject\"")
        buildConfigField("String", "FIREBASE_APP", "\"$firebaseApp\"")
        buildConfigField("String", "FIREBASE_KEY", "\"$firebaseKey\"")
    }
    signingConfigs {
        create("upload") {
            storeFile = System.getenv("POOPALZ_KEYSTORE")?.let(::file)
            storePassword = System.getenv("POOPALZ_KEYSTORE_PASSWORD")
            keyAlias = "upload"
            keyPassword = System.getenv("POOPALZ_KEYSTORE_PASSWORD")
        }
    }
    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"))
            if (System.getenv("POOPALZ_KEYSTORE") != null) signingConfig = signingConfigs.getByName("upload")
        }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    buildFeatures {
        compose = true
        buildConfig = true
    }
}

dependencies {
    implementation(project(":core"))
    implementation(libs.ouro.hx)
    implementation(libs.kotlinx.coroutines.android)
    implementation(libs.kotlinx.coroutines.play.services)
    implementation(libs.androidx.activity.compose)
    implementation(libs.androidx.core.ktx)
    implementation(libs.androidx.core.splashscreen)
    implementation(libs.androidx.lifecycle.runtime.compose)
    implementation(libs.androidx.window)
    implementation(libs.androidx.credentials)
    implementation(libs.androidx.credentials.play)
    implementation(libs.googleid)
    implementation(libs.play.blockstore)
    implementation(libs.play.installreferrer)
    implementation(libs.firebase.messaging)
    androidTestImplementation(platform(libs.compose.bom))
    androidTestImplementation(libs.compose.ui.test.junit4)
    androidTestImplementation(libs.androidx.test.core)
    androidTestImplementation(libs.androidx.test.runner)
    androidTestImplementation(libs.androidx.test.ext.junit)
    androidTestImplementation(libs.androidx.test.espresso.core)
    debugImplementation(libs.compose.ui.test.manifest)
}

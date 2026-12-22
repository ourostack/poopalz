import org.jetbrains.kotlin.gradle.dsl.JvmTarget

// Everything that isn't Android: the log and its merge, the encryption, the outbox and the API client.
plugins {
    alias(libs.plugins.kotlin.jvm)
    alias(libs.plugins.kotlin.serialization)
}

java {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
}

kotlin {
    compilerOptions { jvmTarget = JvmTarget.JVM_17 }
}

dependencies {
    api(libs.kotlinx.coroutines.core)
    api(libs.kotlinx.serialization.json)
    testImplementation(libs.junit)
}

tasks.test {
    testLogging { exceptionFormat = org.gradle.api.tasks.testing.logging.TestExceptionFormat.FULL }
    // The examples the API and the iPhone app test against too.
    val vectors = rootDir.resolve("../api/test/log-vectors.json")
    inputs.file(vectors)
    systemProperty("poopalz.vectors", vectors.path)
}

pluginManagement { repositories { google(); mavenCentral(); gradlePluginPortal() } }
dependencyResolutionManagement { repositories { google(); mavenCentral() } }
rootProject.name = "speed"
include(":app", ":tap")
// Ouro UI for Android with kit.patch on it, which build.sh fetches.
includeBuild("kit") { dependencySubstitution { substitute(module("bot.ouro.ui:ouro-app")).using(project(":ouro-app")) } }

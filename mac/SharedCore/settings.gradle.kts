// A standalone build, so the Android app's Gradle files stay exactly as upstream has them.
pluginManagement {
    repositories {
        maven("https://maven-central.storage-download.googleapis.com/maven2/")
        gradlePluginPortal()
        mavenCentral()
    }
}

dependencyResolutionManagement {
    repositories {
        // Room and SQLite, which Android's sync storage is written against.
        google {
            content { includeGroupByRegex("androidx\\..*") }
        }
        maven("https://maven-central.storage-download.googleapis.com/maven2/")
        mavenCentral()
    }
}

rootProject.name = "FlowSharedCore"

plugins {
    id("com.android.application") version "8.11.1"
    id("org.jetbrains.kotlin.android") version "2.1.21"
}
android {
    namespace = "dev.musicrumble"
    compileSdk = 36
    defaultConfig {
        applicationId = "dev.musicrumble"
        minSdk = 26
        targetSdk = 36
        versionCode = 2
        versionName = "0.2"
    }
    sourceSets.getByName("main") {
        java.setSrcDirs(listOf("src"))
        manifest.srcFile("AndroidManifest.xml")
        res.setSrcDirs(listOf("res"))
    }
}

plugins { id("com.android.application") }

// Klingon Honor Guard on OldUnreal 227 for Android: the glibc engine inside the app (docs/ANDROID.md; forked from
// android).
// Release signing: a keystore outside the repository (default ~/.config/khg-android/release.jks, its password in release.pass next
// to it; or KHG_RELEASE_KEYSTORE / KHG_RELEASE_PASSFILE). Without it, assembleRelease builds an unsigned APK.
val releaseKeystore = file(System.getenv("KHG_RELEASE_KEYSTORE") ?: "${System.getProperty("user.home")}/.config/khg-android/release.jks")
val releasePassFile = file(System.getenv("KHG_RELEASE_PASSFILE") ?: "${releaseKeystore.parent}/release.pass")

android {
    namespace = "org.realgamers.khg"
    compileSdk = 35
    buildToolsVersion = "35.0.0"
    ndkVersion = "27.2.12479018"
    defaultConfig {
        applicationId = "org.realgamers.khg"
        minSdk = 29
        targetSdk = 34
        versionCode = (project.findProperty("ueVersionCode") as String? ?: "1").toInt()
        versionName = project.findProperty("ueVersionName") as String? ?: "0.0.0-dev"
    }
    signingConfigs {
        if (releaseKeystore.isFile && releasePassFile.isFile) create("release") {
            storeFile = releaseKeystore; storePassword = releasePassFile.readText().trim()
            keyAlias = "khg"; keyPassword = releasePassFile.readText().trim()
        }
    }
    // the glibc loader, libraries and engine modules ship as lib*.so files, extracted to the (executable) native library folder, never stripped
    packaging { jniLibs { useLegacyPackaging = true; keepDebugSymbols += setOf("**/*.so") } }
    buildTypes {
        debug { isMinifyEnabled = false; applicationIdSuffix = ".test" }   // installs beside the player's app, with its own settings
        release { isMinifyEnabled = false; signingConfig = signingConfigs.findByName("release") }
    }
    // src/khg-res: the launcher icon, made from the game's icon by tools/android_payload.py (game artwork: never committed)
    sourceSets["main"].res.srcDirs("src/main/res", "src/khg-res")
}

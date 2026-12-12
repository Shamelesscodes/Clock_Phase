plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "org.openclock.openclock"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_11.toString()
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "org.openclock.openclock"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }

    // Two builds that differ by one manifest entry.
    //
    // The Now Playing tile reads Android's media session, and that API is
    // gated on a declared NotificationListenerService. Play Protect blocks
    // internet-sideloaded installs of anything declaring that permission —
    // it is one of four it treats as high-risk, because reading notifications
    // is how fraud apps lift one-time passwords. The scanner sees only the
    // declaration, not what the app does with it, so a clock app trips it just
    // as readily as malware would.
    //
    //   full      everything, including Now Playing. Installs fine over ADB,
    //             which is not an internet-sideload source. This is the one
    //             to put on your own phone.
    //   share     identical minus the media service, so it has none of the
    //             flagged permissions and installs from anywhere.
    //
    // Same applicationId on purpose: these are the same app, and one replaces
    // the other on install rather than sitting beside it.
    flavorDimensions += "media"

    productFlavors {
        create("full") {
            dimension = "media"
            isDefault = true
        }
        create("share") {
            dimension = "media"
        }
    }
}

flutter {
    source = "../.."
}

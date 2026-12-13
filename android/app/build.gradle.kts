// Configures the Android app build, SDK versions, Java target, and Firebase plugin.
plugins {
    id("com.android.application")
    // Loads google-services.json for Firebase on Android.
    id("com.google.gms.google-services")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.example.trailgear_project"
    compileSdk = flutter.compileSdkVersion
    // Pins the Android NDK version used to compile native plugins.
    ndkVersion = "30.0.16248370"

    compileOptions {
        // Enables Java 8+ API desugaring needed by local notifications.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Sets the unique package ID registered in Firebase and Google Play.
        applicationId = "ph.trailgear.app"
        // Inherits minimum and target Android SDK versions from Flutter.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // Uses the debug signing key for local release builds until a release keystore is configured.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

// Targets Java 17 bytecode for Kotlin compilation.
kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    // Provides backported Java time and stream APIs for older Android versions.
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

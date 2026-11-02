// android/app/build.gradle.kts
plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.jm.notes"
    compileSdk = flutter.compileSdkVersion
    // This machine already has stable NDK r28 installed. NDK r28+ produces
    // 16 KB-aligned native libraries, including the local whisper.cpp build.
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlin {
        compilerOptions {
            jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
        }
    }

    // ── Shared debug keystore (so all teammates use the same SHA-1) ──────────
    signingConfigs {
        create("sharedDebug") {
            storeFile = file("../../debug.keystore")   // project root
            storePassword = "android"
            keyAlias = "androiddebugkey"
            keyPassword = "android"
        }
    }

    defaultConfig {
        applicationId = "com.jm.notes"
        manifestPlaceholders["appLabel"] = "fyp"
        // Meta DAT requires Android 10, including its mock-device runtime.
        minSdk = 29
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        getByName("debug") {
            // Isolate the manual smoke check from the user's real notes.
            if (providers.gradleProperty("GLASSESCAPTUREHARNESS").orNull == "true") {
                // Keep the installed sample app's identifier stable across renames.
                applicationIdSuffix = ".glassesdemo"
                manifestPlaceholders["appLabel"] = "J&M Glasses Capture"
            }
            signingConfig = signingConfigs.getByName("sharedDebug")
            isMinifyEnabled = false
            isShrinkResources = false
        }
        getByName("release") {
            signingConfig = signingConfigs.getByName("sharedDebug")
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }
}

dependencies {
    debugImplementation("com.meta.wearable:mwdat-core:1.0.1")
    debugImplementation("com.meta.wearable:mwdat-camera:1.0.1")
    debugImplementation("com.meta.wearable:mwdat-mockdevice:1.0.1")
    // Bundled model: available offline immediately, including first use.
    implementation("com.google.mlkit:text-recognition-chinese:16.0.1")
    implementation("com.google.android.gms:play-services-auth:21.6.0")
}

flutter {
    source = "../.."
}

// android/app/build.gradle.kts
import java.util.Properties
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
        // Meta DAT requires Android 10 or newer.
        minSdk = 29
        // Developer Mode uses 0/0. Deployment credentials belong in untracked
        // android/local.properties, never hard-coded into the repository.
        val metaProperties = Properties().apply {
            rootProject.file("local.properties").inputStream().use { load(it) }
        }
        manifestPlaceholders["mwdat_application_id"] = metaProperties.getProperty("mwdat_application_id", "0")
        manifestPlaceholders["mwdat_client_token"] = metaProperties.getProperty("mwdat_client_token", "0")
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        getByName("debug") {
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
    implementation("com.meta.wearable:mwdat-core:1.0.1")
    implementation("com.meta.wearable:mwdat-camera:1.0.1")
    implementation("com.meta.wearable:mwdat-inputs:1.0.1")
    implementation("androidx.exifinterface:exifinterface:1.4.2")
    testImplementation("junit:junit:4.13.2")
    // Bundled model: available offline immediately, including first use.
    implementation("com.google.mlkit:text-recognition-chinese:16.0.1")
    implementation("com.google.android.gms:play-services-auth:21.6.0")
}

flutter {
    source = "../.."
}

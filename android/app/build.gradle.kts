// android/app/build.gradle.kts
import groovy.json.JsonOutput
import groovy.json.JsonSlurper
import java.net.URI
import java.nio.file.Files
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

if (file("google-services.json").isFile) {
    apply(plugin = "com.google.gms.google-services")
} else {
    logger.warn("JM Notes background alerts are disabled in this build. Add android/app/google-services.json and rebuild to enable them.")
}

val releaseSigningFile = rootProject.file("key.properties")
val releaseSigning = Properties().apply {
    if (releaseSigningFile.isFile) {
        releaseSigningFile.inputStream().use { load(it) }
    }
}
val sharedDebugStore = rootProject.file("../debug.keystore")
val releaseStore = releaseSigning.getProperty("storeFile")?.takeIf { it.isNotBlank() }
    ?.let { rootProject.file(it) }
val releaseSigningReady = releaseStore?.isFile == true &&
    releaseStore.canonicalFile != sharedDebugStore.canonicalFile &&
    listOf("storePassword", "keyAlias", "keyPassword").all {
        !releaseSigning.getProperty(it).isNullOrBlank()
    }
val verifyReleaseSigning = tasks.register("verifyReleaseSigning") {
    doLast {
        check(releaseSigningReady) {
            "Set up a private release keystore in android/key.properties. Use a debug build for team testing."
        }
    }
}
tasks.matching { it.name == "preReleaseBuild" }.configureEach {
    dependsOn(verifyReleaseSigning)
}

// Package only the developer's AI host list. Keeping it in the Android assets
// also makes it available to Flutter runs that omit --dart-define-from-file.
val aiRoutingFile = rootProject.file("../config/ai-notes.json")
val aiRoutingAssets = layout.buildDirectory.dir("generated/aiNotes/assets")
val prepareAiRouting = tasks.register("prepareAiRouting") {
    inputs.files(aiRoutingFile)
    outputs.dir(aiRoutingAssets)
    doLast {
        val output = aiRoutingAssets.get().file("flutter_assets/config/ai-notes.json").asFile
        if (!aiRoutingFile.isFile) {
            Files.deleteIfExists(output.toPath())
            return@doLast
        }
        require(aiRoutingFile.length() <= 16384) { "The AI endpoint configuration is too large" }
        val config = JsonSlurper().parse(aiRoutingFile) as? Map<*, *>
            ?: error("config/ai-notes.json must be a JSON object")
        val requiredKey = "AI_NOTES_API_URLS"
        val allowedKeys = listOf(requiredKey, "BART_API_URL", "WHISPER_API_URLS")
        require(config.containsKey(requiredKey)) { "config/ai-notes.json must contain $requiredKey" }
        require(config.keys.all { it in allowedKeys }) {
            "config/ai-notes.json accepts AI_NOTES_API_URLS, BART_API_URL and WHISPER_API_URLS"
        }
        fun isPrivateHost(address: String): Boolean {
            val uri = runCatching { URI(address) }.getOrNull()
            return uri != null && uri.scheme == "https" && uri.host?.endsWith(".ts.net", ignoreCase = true) == true &&
                uri.port in listOf(-1, 443) && uri.userInfo == null && uri.query == null &&
                uri.fragment == null && uri.path in listOf("", "/")
        }
        val packaged = allowedKeys.filter { config.containsKey(it) }.associateWith { key ->
            val value = (config[key] as? String)?.trim()
                ?: error("$key must be a string in config/ai-notes.json")
            val hosts = value.split(',').map(String::trim).distinct()
            val blankAllowed = key != requiredKey && value.isEmpty()
            require(blankAllowed || (hosts.size in 1..3 && hosts.all(::isPrivateHost))) {
                "$key must contain up to three Tailscale HTTPS addresses in config/ai-notes.json"
            }
            hosts.joinToString(",")
        }
        output.parentFile.mkdirs()
        output.writeText(JsonOutput.toJson(packaged))
    }
}
tasks.named("preBuild") { dependsOn(prepareAiRouting) }

android {
    namespace = "com.jm.notes"
    compileSdk = flutter.compileSdkVersion
    // Pin the NDK so native libraries use the same build tools on each machine.
    ndkVersion = "28.2.13676358"
    sourceSets.getByName("main").assets.srcDir(aiRoutingAssets)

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
            storeFile = sharedDebugStore
            storePassword = "android"
            keyAlias = "androiddebugkey"
            keyPassword = "android"
        }
        if (releaseSigningReady) {
            create("privateRelease") {
                storeFile = releaseStore
                storePassword = releaseSigning.getProperty("storePassword")
                keyAlias = releaseSigning.getProperty("keyAlias")
                keyPassword = releaseSigning.getProperty("keyPassword")
            }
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
            signingConfig = signingConfigs.findByName("privateRelease")
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }
}

dependencies {
    constraints {
        implementation("com.google.guava:guava:33.7.2-android") {
            because("Fixes CVE-2026-102554 in the Android runtime")
        }
    }
    implementation("com.meta.wearable:mwdat-core:1.0.1")
    implementation("com.meta.wearable:mwdat-camera:1.0.1")
    implementation("com.meta.wearable:mwdat-inputs:1.0.1")
    implementation("androidx.exifinterface:exifinterface:1.4.2")
    testImplementation("junit:junit:4.13.2")
    // Bundled model: available offline immediately, including first use.
    implementation("com.google.mlkit:text-recognition-chinese:16.0.1")
    implementation("com.google.android.gms:play-services-auth:21.6.0")
    implementation("com.google.firebase:firebase-messaging:26.0.2")
}

flutter {
    source = "../.."
}

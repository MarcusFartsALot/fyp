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
        val urls = config["AI_NOTES_API_URLS"] as? String
            ?: error("config/ai-notes.json must contain AI_NOTES_API_URLS")
        require(config.keys.all { it in listOf("AI_NOTES_API_URLS", "BART_API_URL", "WHISPER_API_URLS") }) {
            "config/ai-notes.json accepts AI_NOTES_API_URLS, BART_API_URL and WHISPER_API_URLS"
        }
        fun isPrivateHost(address: String): Boolean {
            val uri = runCatching { URI(address) }.getOrNull()
            return uri != null && uri.scheme == "https" && uri.host?.endsWith(".ts.net", ignoreCase = true) == true &&
                uri.port in listOf(-1, 443) && uri.userInfo == null && uri.query == null &&
                uri.fragment == null && uri.path in listOf("", "/")
        }
        val addresses = urls.split(',').map(String::trim).distinct()
        require(addresses.size in 1..3 && addresses.all(::isPrivateHost)) {
            "Configure up to three private Tailscale HTTPS addresses in config/ai-notes.json"
        }
        val packaged = mutableMapOf("AI_NOTES_API_URLS" to addresses.joinToString(","))
        if (config.containsKey("BART_API_URL")) {
            val bart = (config["BART_API_URL"] as? String)?.trim()
                ?: error("BART_API_URL must be a string")
            val hosts = bart.split(',').map(String::trim).distinct()
            require(bart.isEmpty() || hosts.size in 1..3 && hosts.all(::isPrivateHost)) {
                "BART_API_URL must be blank for team routing or contain up to three private Tailscale HTTPS addresses"
            }
            packaged["BART_API_URL"] = if (bart.isEmpty()) "" else hosts.joinToString(",")
        }
        if (config.containsKey("WHISPER_API_URLS")) {
            val whisper = (config["WHISPER_API_URLS"] as? String)?.trim()
            require(whisper != null) { "WHISPER_API_URLS must be a string" }
            val hosts = whisper.split(',').map(String::trim).distinct()
            require(whisper.isEmpty() || hosts.size in 1..3 && hosts.all(::isPrivateHost)) {
                "WHISPER_API_URLS must be blank or contain up to three private HTTPS hosts"
            }
            packaged["WHISPER_API_URLS"] = if (whisper.isEmpty()) "" else hosts.joinToString(",")
        }
        output.parentFile.mkdirs()
        output.writeText(JsonOutput.toJson(packaged))
    }
}
tasks.named("preBuild") { dependsOn(prepareAiRouting) }

android {
    namespace = "com.jm.notes"
    compileSdk = flutter.compileSdkVersion
    // This machine already has stable NDK r28 installed. NDK r28+ produces
    // 16 KB-aligned native libraries, including the local whisper.cpp build.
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
    implementation("com.google.firebase:firebase-messaging:26.0.2")
}

flutter {
    source = "../.."
}

import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// CI writes android/key.properties + the keystore from repo secrets.
// Release builds require the CoinNaut signing configuration.
val keystoreProperties = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}

android {
    namespace = "com.noobclaw.echojot"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.coinnaut.echojot"
        // API 31 (Android 12) is where SpeechRecognizer gained
        // createOnDeviceSpeechRecognizer / isOnDeviceRecognitionAvailable — the
        // only recognition path this app uses. On older devices the alternative
        // would be a cloud recognizer, which breaks the product promise, so the
        // app is simply not offered there (see PLAN.md §4).
        minSdk = 31
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            storeType = "PKCS12"
            if (keystoreProperties.isNotEmpty()) {
                storeFile = rootProject.file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    // The bundled FFmpeg armeabi-v7a build has 4 KiB LOAD alignment.
    // Ship complete 64-bit ABI sets only, including Whisper and its codecs.
    packaging {
        jniLibs.excludes += setOf("**/armeabi-v7a/*.so", "**/x86/*.so")
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

// Verify the library selected by Gradle, including transitive overrides.
tasks.matching { it.name == "preReleaseBuild" }.configureEach {
    doFirst {
        val billing = configurations.getByName("releaseRuntimeClasspath")
            .incoming.resolutionResult.allComponents.mapNotNull { it.moduleVersion }
            .single { it.group == "com.android.billingclient" && it.name == "billing" }
        check(billing.version == "8.0.0") { "Expected Play Billing 8.0.0, got $billing" }
        println("Verified $billing")
    }
}

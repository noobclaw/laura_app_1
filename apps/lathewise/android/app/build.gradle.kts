import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}

val signingPath = providers.environmentVariable("COINNAUT_KEY_PROPERTIES").orElse("key.properties")
val signing = Properties().apply {
    rootProject.file(signingPath.get()).takeIf { it.isFile }?.inputStream()?.use { load(it) }
}
android {
    namespace = "com.laura.lathewise"
    compileSdk = 36
    defaultConfig {
        applicationId = "com.coinnaut.lathewise"
        minSdk = 26
        targetSdk = 36
        versionCode = providers.gradleProperty("versionCode").orElse("1").get().toInt()
        versionName = "1.0"
    }
    if (signing.isNotEmpty()) signingConfigs.create("play") {
        storeFile = rootProject.file(signing.getProperty("storeFile"))
        storeType = "PKCS12"
        storePassword = signing.getProperty("storePassword")
        keyAlias = signing.getProperty("keyAlias")
        keyPassword = signing.getProperty("keyPassword")
    }
    buildTypes.getByName("release") {
        signingConfig = signingConfigs.findByName("play")
    }
    buildFeatures { compose = true }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
}
dependencies {
    implementation(platform("androidx.compose:compose-bom:2024.10.01"))
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-core")
    implementation("androidx.activity:activity-compose:1.9.3")
    implementation("androidx.core:core-ktx:1.15.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")
    implementation("com.android.billingclient:billing-ktx:8.0.0")
    implementation("com.google.android.play:review-ktx:2.0.2")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.9.0")
}

tasks.matching { it.name == "preReleaseBuild" }.configureEach {
    doFirst {
        check(signing.isNotEmpty()) { "CoinNaut release requires PKCS12 signing via key.properties" }
    }
}

tasks.register("verifyPlayBilling") {
    doLast {
        val modules = configurations.getByName("releaseRuntimeClasspath")
            .incoming.resolutionResult.allComponents.mapNotNull { it.moduleVersion }
        for (name in listOf("billing", "billing-ktx")) {
            val lib = modules.single { it.group == "com.android.billingclient" && it.name == name }
            check(lib.version == "8.0.0") { "Expected Play Billing 8.0.0, got $lib" }
            println("Verified $lib")
        }
    }
}

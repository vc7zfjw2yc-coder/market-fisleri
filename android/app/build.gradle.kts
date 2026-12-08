plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}
android {
    namespace = "com.alikiyak.marketfis"
    compileSdk = 34
    defaultConfig {
        applicationId = "com.alikiyak.marketfis"
        minSdk = 26
        targetSdk = 34
        versionCode = 2
        versionName = "1.1"
    }
    signingConfigs {
        create("sabit") {
            storeFile = file("marketfis.jks"); storePassword = "marketfis123"
            keyAlias = "marketfis"; keyPassword = "marketfis123"
        }
    }
    buildTypes {
        getByName("release") { isMinifyEnabled = false; signingConfig = signingConfigs.getByName("sabit") }
        getByName("debug") { signingConfig = signingConfigs.getByName("sabit") }
    }
    compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
    kotlinOptions { jvmTarget = "17" }
    lint { checkReleaseBuilds = false; abortOnError = false }
}
dependencies {
    implementation("com.google.mlkit:text-recognition:16.0.1")
}

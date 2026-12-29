// Milestone 1 of docs/android_plan.md: a bare app around the Swift engine, to check its
// text and measure it on a phone. The real screens come from milestone 3.
plugins {
    id("com.android.application")
}

android {
    namespace = "com.epavone.breviarium"
    compileSdk = 36

    defaultConfig {
        // Not the app's final identifier: this build is signed with a throwaway debug key,
        // and Android ties an identifier to the key that first signed it on a phone.
        applicationId = "com.epavone.breviarium.proof"
        minSdk = 29
        targetSdk = 36
        versionCode = 1
        versionName = "0.1"
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        // The phones' processor and the emulator's, or only the one given with -Pabi=…, for
        // a file half the size.
        val abi = providers.gradleProperty("abi").orNull
        ndk { abiFilters += if (abi == null) listOf("arm64-v8a", "x86_64") else listOf(abi) }
    }

    buildTypes {
        release { isMinifyEnabled = false }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

dependencies {
    // Tests only: nothing here goes into the app.
    androidTestImplementation("androidx.test:runner:1.7.0")
    androidTestImplementation("androidx.test.ext:junit:1.3.0")
}

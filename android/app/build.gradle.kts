plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.example.crows_nest"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildFeatures {
        resValues = true
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.crows_nest"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    flavorDimensions += "environment"

    productFlavors {
        create("personal") {
            dimension = "environment"
            applicationId = "com.example.crows_nest"
            resValue("string", "app_name", "Crows Nest")
        }
        create("lab") {
            dimension = "environment"
            applicationId = "com.example.crows_nest.lab"
            resValue("string", "app_name", "Crows Nest Lab")
        }
        // Keep the original Lab installation and its local data intact.
        create("voice") {
            dimension = "environment"
            applicationId = "com.example.crows_nest.voicelab"
            resValue("string", "app_name", "Crows Nest Voice Lab")
        }
        create("gemma") {
            dimension = "environment"
            applicationId = "com.example.crows_nest.gemmalab"
            resValue("string", "app_name", "Crows Nest Gemma Lab")
        }
        create("commands") {
            dimension = "environment"
            applicationId = "com.example.crows_nest.commands"
            resValue("string", "app_name", "Crew Commands Lab")
        }
        create("greetings") {
            dimension = "environment"
            applicationId = "com.example.crows_nest.greetings"
            resValue("string", "app_name", "Crew Greetings Lab")
        }
        create("goals") {
            dimension = "environment"
            applicationId = "com.example.crows_nest.goals"
            resValue("string", "app_name", "Crew Goals Lab")
        }
        create("schedules") {
            dimension = "environment"
            applicationId = "com.example.crows_nest.schedules"
            resValue("string", "app_name", "Crew Schedules Lab")
        }
        create("kids") {
            dimension = "environment"
            applicationId = "com.example.crows_nest.kids"
            resValue("string", "app_name", "Crows Nest Kids")
        }
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

dependencies {
    implementation("com.google.ai.edge.litertlm:litertlm-android:0.16.1")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

import java.io.FileInputStream
import java.util.Properties

val uploadSigningProperties = Properties()
val uploadSigningPropertiesFile = rootProject.file("key.properties")
if (uploadSigningPropertiesFile.exists()) {
    FileInputStream(uploadSigningPropertiesFile).use(uploadSigningProperties::load)
}

val requiredUploadSigningProperties =
    listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
val uploadSigningConfigured =
    uploadSigningPropertiesFile.exists() &&
        requiredUploadSigningProperties.all {
            !uploadSigningProperties.getProperty(it).isNullOrBlank()
        }
val releaseTaskRequested =
    gradle.startParameter.taskNames.any { it.contains("release", ignoreCase = true) }

if (releaseTaskRequested && !uploadSigningConfigured) {
    throw GradleException(
        "Release signing is not configured. Add all required values to " +
            "the ignored android/key.properties file.",
    )
}

plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    id("com.google.firebase.crashlytics")
    // END: FlutterFire Configuration
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.sunehalibrary.app"

    // Required for latest Android plugins like printing, google_sign_in, image_picker, url_launcher.
    compileSdk = 36

    lint {
        checkReleaseBuilds = false
        abortOnError = false
    }

    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = "com.sunehalibrary.app"

        minSdk = flutter.minSdkVersion
        targetSdk = 36

        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (uploadSigningConfigured) {
            create("upload") {
                storeFile = file(uploadSigningProperties.getProperty("storeFile"))
                storePassword = uploadSigningProperties.getProperty("storePassword")
                keyAlias = uploadSigningProperties.getProperty("keyAlias")
                keyPassword = uploadSigningProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("upload")
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.0.4")
}

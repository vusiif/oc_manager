import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing comes from android/key.properties or, on CI, from environment
// variables. Neither is ever committed. See docs/开发指南.md.
val signingProperties = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.reader(Charsets.UTF_8).use { load(it) }
}

fun signingValue(property: String, variable: String): String? =
    (System.getenv(variable) ?: signingProperties.getProperty(property))
        ?.takeIf { it.isNotBlank() }

val releaseStoreFile = signingValue("storeFile", "OC_KEYSTORE_FILE")
val releaseStorePassword = signingValue("storePassword", "OC_KEYSTORE_PASSWORD")
val releaseKeyAlias = signingValue("keyAlias", "OC_KEY_ALIAS")
val releaseKeyPassword =
    signingValue("keyPassword", "OC_KEY_PASSWORD") ?: releaseStorePassword
val hasReleaseSigning =
    releaseStoreFile != null && releaseStorePassword != null && releaseKeyAlias != null

android {
    namespace = "io.github.vusiif.ocmanager"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Never change this again: Android would treat it as another app and
        // leave the user's data behind.
        applicationId = "io.github.vusiif.ocmanager"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                storeFile = rootProject.file(releaseStoreFile!!)
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release")
        }
    }
}

// Never fall back to the debug key: users could not update from such a build.
gradle.taskGraph.whenReady {
    val buildsRelease = allTasks.any {
        it.project == project &&
            it.name in setOf("assembleRelease", "packageRelease", "bundleRelease")
    }
    if (buildsRelease && !hasReleaseSigning) {
        throw GradleException(
            "Release signing is not configured. Create android/key.properties " +
                "or use a debug or profile build.",
        )
    }
    if (buildsRelease && releaseKeyAlias.equals("androiddebugkey", ignoreCase = true)) {
        throw GradleException("Release builds must not be signed with the debug key.")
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

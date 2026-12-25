import org.gradle.api.GradleException

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("com.google.gms.google-services")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val releaseStoreFile = providers.gradleProperty("RDESK_UPLOAD_STORE_FILE")
    .orElse(providers.environmentVariable("RDESK_UPLOAD_STORE_FILE"))
    .orNull
val releaseStorePassword = providers.gradleProperty("RDESK_UPLOAD_STORE_PASSWORD")
    .orElse(providers.environmentVariable("RDESK_UPLOAD_STORE_PASSWORD"))
    .orNull
val releaseKeyAlias = providers.gradleProperty("RDESK_UPLOAD_KEY_ALIAS")
    .orElse(providers.environmentVariable("RDESK_UPLOAD_KEY_ALIAS"))
    .orNull
val releaseKeyPassword = providers.gradleProperty("RDESK_UPLOAD_KEY_PASSWORD")
    .orElse(providers.environmentVariable("RDESK_UPLOAD_KEY_PASSWORD"))
    .orNull

android {
    namespace = "com.rdesk.rdesk_app"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.rdesk.rdesk_app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            if (!releaseStoreFile.isNullOrBlank()) {
                storeFile = file(releaseStoreFile)
            }
            storePassword = releaseStorePassword
            keyAlias = releaseKeyAlias
            keyPassword = releaseKeyPassword
        }
    }

    buildTypes {
        release {
            // Never publish an APK signed with the publicly shared debug key.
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

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

tasks.register("verifyReleaseSigning") {
    doLast {
        val missing = listOf(
            "RDESK_UPLOAD_STORE_FILE" to releaseStoreFile,
            "RDESK_UPLOAD_STORE_PASSWORD" to releaseStorePassword,
            "RDESK_UPLOAD_KEY_ALIAS" to releaseKeyAlias,
            "RDESK_UPLOAD_KEY_PASSWORD" to releaseKeyPassword,
        ).filter { it.second.isNullOrBlank() }.map { it.first }

        if (missing.isNotEmpty()) {
            throw GradleException(
                "Release signing is not configured. Set these Gradle properties or environment variables: ${missing.joinToString()}. Do not use the debug signing key for production."
            )
        }
        val keystore = file(releaseStoreFile!!)
        if (!keystore.isFile) {
            throw GradleException("Release keystore does not exist: ${keystore.absolutePath}")
        }
    }
}

tasks.matching { it.name == "preReleaseBuild" }.configureEach {
    dependsOn("verifyReleaseSigning")
}

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.shivohamlabs.jugni"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.shivohamlabs.jugni"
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

    packaging.jniLibs.useLegacyPackaging = true
    // Embedded Python and FFmpeg archives are extracted by the Android bridge.
    packaging.jniLibs.keepDebugSymbols.add("**/*.zip.so")
    val publishingKey = System.getenv("JUGNI_KEYSTORE")?.takeIf { it.isNotBlank() }
    if (publishingKey != null) {
        signingConfigs.create("jugniRelease") {
            storeFile = file(publishingKey)
            storePassword = System.getenv("JUGNI_STORE_PASSWORD")
            keyAlias = System.getenv("JUGNI_KEY_ALIAS")
            keyPassword = System.getenv("JUGNI_KEY_PASSWORD")
        }
    }
    buildTypes {
        release {
            proguardFiles("proguard-rules.pro")
            signingConfig = signingConfigs.getByName(if (publishingKey == null) "debug" else "jugniRelease")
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
    implementation("io.github.junkfood02.youtubedl-android:library:0.18.1")
    implementation("io.github.junkfood02.youtubedl-android:ffmpeg:0.18.1")
}


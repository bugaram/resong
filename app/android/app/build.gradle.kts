plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Supply the official Android AAR. Its Prefab package normally includes the headers.
val discordAar = providers.environmentVariable("RESONG_DISCORD_ANDROID_AAR")
    .orNull?.takeIf { it.isNotBlank() }?.let { file(it) }
val discordHeaders = providers.environmentVariable("RESONG_DISCORD_ANDROID_INCLUDE_DIR")
    .orNull?.takeIf { it.isNotBlank() }?.let { file(it) }

if (discordAar != null) {
    require(discordAar.isFile && discordAar.extension.equals("aar", ignoreCase = true)) {
        "RESONG_DISCORD_ANDROID_AAR must point to the official discord_partner_sdk.aar."
    }
}
if (discordHeaders != null) {
    require(discordAar != null && discordHeaders.resolve("discordpp.h").isFile &&
        discordHeaders.resolve("cdiscord.h").isFile) {
        "RESONG_DISCORD_ANDROID_INCLUDE_DIR must contain discordpp.h and cdiscord.h from the Android AAR's release."
    }
}

android {
    namespace = "dev.resong.resong"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "dev.resong.resong"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        if (discordAar != null) {
            minSdk = maxOf(flutter.minSdkVersion, 24)
            proguardFiles("src/discord/discord-proguard.pro")
            externalNativeBuild {
                cmake {
                    arguments += "-DANDROID_STL=c++_shared"
                    val headers = discordHeaders?.invariantSeparatorsPath.orEmpty()
                    arguments += "-DRESONG_DISCORD_ANDROID_INCLUDE_DIR=$headers"
                }
            }
        }
    }

    if (discordAar != null) {
        buildFeatures.prefab = true
        externalNativeBuild {
            cmake {
                path = file("src/discord/cpp/CMakeLists.txt")
            }
        }
    }

    sourceSets.named("main") {
        java.srcDir(if (discordAar != null) "src/discord/kotlin" else "src/noDiscord/kotlin")
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

if (discordAar != null) {
    androidComponents.onVariants { variant ->
        variant.sources.manifests?.addStaticManifestFile("src/discord/AndroidManifest.xml")
    }
    dependencies {
        implementation(files(discordAar))
        implementation("androidx.browser:browser:1.8.0")
    }
}

flutter {
    source = "../.."
}

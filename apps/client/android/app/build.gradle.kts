plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android Gradle plugin (AGP 9 has built-in Kotlin).
    id("dev.flutter.flutter-gradle-plugin")
}

// An ordinary local build stays installable with the development key.
// Distribution builds leave Gradle unsigned. The isolated signing step
// verifies the pinned certificate without sharing keys with build plugins.
val androidPackageMode = providers.environmentVariable("ONAGENTS_ANDROID_PACKAGE")
    .orElse("preview").get()
require(androidPackageMode == "preview" || androidPackageMode == "unsigned") {
    "ONAGENTS_ANDROID_PACKAGE must be preview or unsigned"
}

android {
    namespace = "dev.looopmax.onagents"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    buildFeatures {
        aidl = true
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "dev.looopmax.onagents"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            signingConfig = if (androidPackageMode == "preview") {
                signingConfigs.getByName("debug")
            } else {
                null
            }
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

// Keep generated native libraries out of src/ and separate each Flutter ABI
// selection, so a previous emulator build cannot leak into a release APK.
val harnessPlatforms = providers.gradleProperty("target-platform")
    .orElse("android-arm,android-arm64,android-x64").get().split(",").distinct().sorted()
require(harnessPlatforms.all { it in setOf("android-arm", "android-arm64", "android-x64") })
val harnessOutput = layout.buildDirectory.dir("generated/harness/${harnessPlatforms.joinToString("_")}")
val harnessRoot = project.file("../../../..")
val ndkPath = androidComponents.sdkComponents.ndkDirectory

val buildHarness by tasks.registering(Exec::class) {
    workingDir(harnessRoot)
    inputs.files(fileTree(harnessRoot) {
        include("Cargo.toml", "Cargo.lock", "crates/**/Cargo.toml", "crates/**/*.rs",
            "crates/mobile/include/*.h", "protocols/*.proto", "tool/build_android.py",
            "apps/client/android/app/src/main/c/*.c")
        exclude("**/target/**")
    })
    inputs.property("platforms", harnessPlatforms)
    inputs.property("ndk", flutter.ndkVersion)
    inputs.property("api", flutter.minSdkVersion)
    outputs.dir(harnessOutput)
    commandLine(
        if (System.getProperty("os.name").startsWith("Windows")) "python" else "python3",
        "tool/build_android.py",
        "--ndk", ndkPath.get().asFile.absolutePath,
        "--api", flutter.minSdkVersion.toString(),
        "--platforms", harnessPlatforms.joinToString(","),
        "--out", harnessOutput.get().asFile.absolutePath,
    )
}

android.sourceSets.getByName("main").jniLibs.srcDir(harnessOutput.get().asFile)
tasks.named("preBuild") { dependsOn(buildHarness) }
tasks.configureEach {
    if (name.startsWith("merge") && name.contains("JniLib")) {
        dependsOn(buildHarness)
    }
}

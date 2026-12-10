import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

val keyProperties = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.isFile) {
        FileInputStream(f).use { load(it) }
    }
}

val hasReleaseKey = keyProperties.containsKey("storeFile")
val allowDebugSigning = System.getenv("QUIREWISE_ALLOW_DEBUG_SIGNING") == "1" ||
    project.findProperty("quirewise.allowDebugSigning") == "true"

// Fail fast, with the fix, when a release package would be built without a release key.
gradle.taskGraph.whenReady {
    val packagesRelease = allTasks.any {
        it.project == project && (it.name == "packageRelease" || it.name == "packageReleaseBundle" ||
            it.name == "signReleaseBundle" || it.name == "validateSigningRelease")
    }
    if (packagesRelease && !hasReleaseKey && !allowDebugSigning) {
        throw GradleException(
            "Release signing is not configured. Create apps/mobile/android/key.properties " +
                "(storeFile, storePassword, keyAlias, keyPassword) with the production or upload key. " +
                "For an explicitly internal build only, set QUIREWISE_ALLOW_DEBUG_SIGNING=1."
        )
    }
}

android {
    namespace = "com.quirewise.mobile"
    compileSdk = 36
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildFeatures {
        aidl = true
    }

    defaultConfig {
        applicationId = "in.struzon.quirewise"
        minSdk = 26
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    packaging {
        jniLibs {
            useLegacyPackaging = false
            excludes += listOf("**/armeabi-v7a/**", "**/x86/**")
            // Follow --target-platform (Flutter passes it as a property) so an arm64 build does not
            // carry x86_64 copies of the bridge, PDFium and ML Kit libraries.
            val requested = (project.findProperty("target-platform") as String?).orEmpty()
            if (requested.isNotEmpty()) {
                if (!requested.contains("android-x64")) excludes += "**/x86_64/**"
                if (!requested.contains("android-arm64")) excludes += "**/arm64-v8a/**"
            }
        }
    }

    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                storeFile = rootProject.file(keyProperties.getProperty("storeFile"))
                storePassword = keyProperties.getProperty("storePassword")
                keyAlias = keyProperties.getProperty("keyAlias")
                keyPassword = keyProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            // Production signing only. Debug signing is an explicit, opt-in internal-build choice;
            // it is never a silent fallback (see the task-graph check below).
            signingConfig = if (hasReleaseKey) {
                signingConfigs.getByName("release")
            } else if (allowDebugSigning) {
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

dependencies {
    implementation("androidx.core:core-ktx:1.15.0")
    implementation("androidx.fragment:fragment-ktx:1.8.6")
    implementation("com.google.mlkit:text-recognition:16.0.1")
}

flutter {
    source = "../.."
}

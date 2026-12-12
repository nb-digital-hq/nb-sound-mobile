import java.util.Base64
import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Firma de release: credenciales en android/key.properties (fuera de control de
// versiones, junto a la keystore android/nb-sound-release.jks). Si el archivo no
// existe (p. ej. otra máquina sin la keystore), la build de release recae en la
// firma debug para no bloquear el desarrollo.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasReleaseKeystore = keystorePropertiesFile.exists()

// Edición de tienda: `flutter build appbundle --dart-define=NB_STORE=true`. Flutter
// pasa las definiciones a Gradle en base64; con NB_STORE=true el release fusiona
// src/tienda/AndroidManifest.xml, que retira los permisos del actualizador directo.
val edicionTienda: Boolean = (project.findProperty("dart-defines") as String?)
    ?.split(",")
    ?.any { String(Base64.getDecoder().decode(it)) == "NB_STORE=true" } == true
if (hasReleaseKeystore) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.nbsound.nb_sound_mobile"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.nbsound.nb_sound_mobile"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    sourceSets {
        getByName("release") {
            if (edicionTienda) manifest.srcFile("src/tienda/AndroidManifest.xml")
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            // R8 reduce y ofusca el código de release; las clases que Android
            // instancia por reflexión se conservan en proguard-rules.pro.
            isMinifyEnabled = true
            isShrinkResources = false
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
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

// El APK universal es el que se publica. `flutter build apk --split-per-abi`
// numera cada APK por ABI como abi * 1000 + versionCode (arm64-v8a = 2000 + n,
// x86_64 = 4000 + n). Sin este ajuste el universal quedaria por debajo y Android
// rechazaria actualizar a el desde un APK por ABI (INSTALL_FAILED_VERSION_DOWNGRADE).
// Con 10000 + n el universal siempre gana y sigue creciendo con cada version.
androidComponents {
    onVariants { variant ->
        variant.outputs
            .filter { it.filters.isEmpty() }
            .forEach { it.versionCode.set(10000 + flutter.versionCode) }
    }
}

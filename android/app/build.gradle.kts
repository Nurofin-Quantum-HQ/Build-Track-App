import java.util.Base64
import java.util.Properties

plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    // END: FlutterFire Configuration
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.nurofin.buildtrack"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = "29.0.13599879"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = "com.nurofin.buildtrack"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    lint {
        checkReleaseBuilds = false
        abortOnError = false
    }

    // [BT-SEC-VAPT WBC-1/WBL-2] The upload keystore and its passwords are NOT in the repo.
    // Signing material comes from android/key.properties (gitignored) or environment variables:
    //   key.properties keys: storeFile (path relative to android/app), storePassword, keyAlias, keyPassword
    //   env vars (CI):       BT_KEYSTORE_FILE, BT_KEYSTORE_PASSWORD, BT_KEY_ALIAS, BT_KEY_PASSWORD
    // A release build without them FAILS (see the taskGraph check below); it is never debug-signed.
    val keyProps = Properties().apply {
        val f = rootProject.file("key.properties")
        if (f.exists()) f.inputStream().use { load(it) }
    }
    fun signingValue(prop: String, env: String): String? =
        keyProps.getProperty(prop)?.takeIf { it.isNotBlank() }
            ?: System.getenv(env)?.takeIf { it.isNotBlank() }

    val releaseStoreFile = signingValue("storeFile", "BT_KEYSTORE_FILE")
    val releaseStorePassword = signingValue("storePassword", "BT_KEYSTORE_PASSWORD")
    val releaseKeyAlias = signingValue("keyAlias", "BT_KEY_ALIAS")
    val releaseKeyPassword = signingValue("keyPassword", "BT_KEY_PASSWORD")
    val releaseSigningReady = releaseStoreFile != null &&
        releaseStorePassword != null && releaseKeyAlias != null && releaseKeyPassword != null &&
        file(releaseStoreFile).exists()

    // [BT-SEC-VAPT WBC-2] One switch for Play-Store builds: flutter build appbundle --release
    // --dart-define=PLAY_STORE=true. Flutter forwards --dart-define values to Gradle in the
    // "dart-defines" property (comma separated, base64). PLAY_STORE=true (or env PLAY_STORE=true)
    // strips REQUEST_INSTALL_PACKAGES from the release manifest (see src/play/AndroidManifest.xml);
    // lib/services/app_update_service.dart reads the same define and disables the self-updater.
    val dartDefines: Map<String, String> =
        ((project.findProperty("dart-defines") as String?) ?: "")
            .split(",")
            .filter { it.isNotBlank() }
            .mapNotNull {
                runCatching { String(Base64.getDecoder().decode(it)) }.getOrNull()
            }
            .associate { kv -> kv.substringBefore("=") to kv.substringAfter("=", "") }
    val playStoreBuild = dartDefines["PLAY_STORE"] == "true" || System.getenv("PLAY_STORE") == "true"
    if (playStoreBuild) {
        sourceSets.getByName("release").manifest.srcFile("src/play/AndroidManifest.xml")
    }

    signingConfigs {
        if (releaseSigningReady) {
            create("release") {
                storeFile = file(releaseStoreFile!!)
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release")
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
    }

    gradle.taskGraph.whenReady {
        val buildsRelease = allTasks.any {
            it.project == project &&
                (it.name == "assembleRelease" || it.name == "bundleRelease" || it.name == "packageRelease")
        }
        if (buildsRelease && !releaseSigningReady) {
            throw GradleException(
                "Release signing is not configured. Provide android/key.properties " +
                    "(storeFile, storePassword, keyAlias, keyPassword) or the environment variables " +
                    "BT_KEYSTORE_FILE, BT_KEYSTORE_PASSWORD, BT_KEY_ALIAS, BT_KEY_PASSWORD " +
                    "(and make sure the keystore file exists). Refusing to build an unsigned or debug-signed release."
            )
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.0.4")
}

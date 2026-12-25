import java.net.URI
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Room server and shared secret come from sapoche.properties, which is not committed. Not
// local.properties: the Flutter tool rewrites that file on every build and drops unknown keys.
val localProperties = Properties().apply {
    rootProject.file("sapoche.properties").takeIf { it.exists() }?.inputStream()?.use { load(it) }
}

val serverUrl = localProperties.getProperty("sapoche.serverUrl", "https://your-worker.example.workers.dev")

// SAPOCHE_NO_KEY=1 builds the app for the public (a GitHub release): no key inside, it is given one by a setup link
val noKey = System.getenv("SAPOCHE_NO_KEY") == "1"

android {
    namespace = "app.sapoche"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // NewPipeExtractor uses java.time and other APIs missing on older Android
        isCoreLibraryDesugaringEnabled = true
    }

    buildFeatures {
        buildConfig = true
    }

    // Only keep English and Vietnamese resources from AndroidX/Media3/Google libraries (the app only speaks en and vi)
    androidResources {
        localeFilters += listOf("en", "vi")
    }

    // minSdk is below what some calls need (`readNBytes`, `getLongVersionCode`): a crash only older phones show
    lint {
        checkOnly += "NewApi"
        abortOnError = true
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "app.sapoche"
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
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"

        buildConfigField("String", "SERVER_URL", "\"$serverUrl\"")
        // Invitation links (https://<server>/join/CODE) open the app directly once Android has verified the server
        manifestPlaceholders["serverHost"] = URI(serverUrl).host
        buildConfigField("String", "ROOM_KEY", "\"${if (noKey) "" else localProperties.getProperty("sapoche.roomKey", "")}\"")
        buildConfigField("boolean", "NEEDS_SETUP", noKey.toString())
        // One APK per kind of phone (release.sh builds the 64-bit and the 32-bit one): a library that ships the code of every
        // ABI would let a 32-bit phone install the 64-bit APK, and the app would crash at launch (libflutter.so is not there)
        // instead of the installer saying it does not fit. Without a --target-platform (an IDE build) nothing is left out.
        (findProperty("target-platform") as String?)?.split(",")?.singleOrNull()?.let { platform ->
            mapOf("android-arm" to "armeabi-v7a", "android-arm64" to "arm64-v8a", "android-x64" to "x86_64")[platform]?.let {
                // Flutter's plugin has put every ABI it knows in the list: it is replaced, not added to
                ndk { abiFilters.clear(); abiFilters += it }
            }
        }
    }

    packaging {
        // An APK that people fetch by hand (the public one, or one built with SAPOCHE_COMPACT=1) has its native code packed:
        // half the size, for some 10 MB more on the phone once it is unpacked there. The next update inside the app, which
        // travels as a .gz and gains nothing from this, brings the usual kind back.
        jniLibs.useLegacyPackaging = noKey || System.getenv("SAPOCHE_COMPACT") == "1"
        // What the libraries carry along for a computer or for whoever builds with them, and nothing in the app reads
        resources.excludes += listOf(
            "google/protobuf/**", "kotlin/**", "org/apache/commons/imaging/**", "META-INF/*.version", "META-INF/**/LICENSE*",
            "META-INF/LICENSE*", "META-INF/NOTICE*", "META-INF/*.kotlin_module", "META-INF/maven/**",
            "META-INF/com.android.tools/**", "DebugProbesKt.bin", "kotlin-tooling-metadata.json",
            "org/mozilla/javascript/resources/Messages_*.properties",
        )
    }

    // The release key lives next to sapoche.properties and is not committed. Without it the release
    // build falls back to the debug key, which still installs but cannot update an app signed for real.
    val releaseKey = localProperties.getProperty("sapoche.keystore")?.let { rootProject.file(it) }?.takeIf { it.exists() }
    signingConfigs {
        if (releaseKey != null) {
            create("release") {
                storeFile = releaseKey
                storePassword = localProperties.getProperty("sapoche.keystorePassword")
                keyAlias = localProperties.getProperty("sapoche.keyAlias")
                keyPassword = localProperties.getProperty("sapoche.keystorePassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
            // Some libraries reach parts of themselves by name: proguard-rules.pro keeps those, and the rest is shrunk
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

// Libraries the plugins ask for and the app never reaches: the settings screens of Android and the fingerprint prompt (each
// with the whole of AppCompat behind it), and two kinds of streams YouTube does not have. A plugin that begins to need one
// is found by tool/dex_missing.py, which tool/release.sh asks about every APK.
configurations.configureEach {
    if (name.endsWith("untimeClasspath")) {
        for (group in listOf("appcompat", "biometric", "preference", "recyclerview", "slidingpanelayout")) exclude(group = "androidx.$group")
        for (module in listOf("rtsp", "smoothstreaming")) exclude(group = "androidx.media3", module = "media3-exoplayer-$module")
    }
}

dependencies {
    implementation(project(":core"))
    implementation(project(":sync"))
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs_nio:2.1.5")

    implementation("androidx.media3:media3-exoplayer:1.11.1")
    implementation("androidx.media3:media3-exoplayer-dash:1.11.1")
    implementation("androidx.media3:media3-session:1.11.1")
    // Streams are fetched with the same OkHttp as the resolver, so both reach YouTube from the same address
    implementation("androidx.media3:media3-datasource-okhttp:1.11.1")
    // Squeezes the videos sent in the chat, on the phone's own encoders
    implementation("androidx.media3:media3-transformer:1.11.1")
    implementation("androidx.media3:media3-effect:1.11.1")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.11.0")
    // Runs the script that opens the locked addresses of YouTube's televisions (SystemScripts)
    implementation("androidx.javascriptengine:javascriptengine:1.1.1")
    // Downloads run as jobs so that they go on, with the network, while the app is in the background
    implementation("androidx.work:work-runtime-ktx:2.10.1")

    // Database tests need the phone's own SQLite; they run with `./gradlew connectedDebugAndroidTest`
    androidTestImplementation("androidx.test.ext:junit:1.3.0")
    androidTestImplementation("androidx.test:runner:1.7.0")
    androidTestImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.11.0")
    androidTestImplementation("com.squareup.okhttp3:mockwebserver3:5.5.0")
    androidTestImplementation("com.squareup.okhttp3:okhttp-tls:5.5.0")
}

flutter {
    source = "../.."
}

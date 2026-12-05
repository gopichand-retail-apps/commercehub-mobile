import java.net.URI
import java.util.Base64

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val signingVariables = listOf(
    "SUPPORTFLOW_KEYSTORE_FILE",
    "SUPPORTFLOW_KEYSTORE_PASSWORD",
    "SUPPORTFLOW_KEY_ALIAS",
    "SUPPORTFLOW_KEY_PASSWORD",
)
val releaseSigning = signingVariables.associateWith { providers.environmentVariable(it).orNull }
val releaseKeystore = releaseSigning["SUPPORTFLOW_KEYSTORE_FILE"]?.let(::file)

val dartDefines = providers.gradleProperty("dart-defines").orElse("")
val verifyReleaseConfiguration = tasks.register("verifyReleaseConfiguration") {
    doLast {
        val origins = dartDefines.get().split(',').filter(String::isNotEmpty).map {
            String(Base64.getDecoder().decode(it), Charsets.UTF_8)
        }.filter { it.startsWith("SUPPORTFLOW_API_ORIGIN=") }
        val origin = origins.singleOrNull()?.substringAfter('=') ?: ""
        // Keep this origin format in sync with ApiClient in the Flutter client.
        val originPattern = Regex(
            "https://(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\\.)+" +
                "[a-z](?:[a-z0-9-]{0,61}[a-z0-9])?(?::[1-9][0-9]{0,4})?",
        )
        require(originPattern.matches(origin)) {
            "Supply exactly one SUPPORTFLOW_API_ORIGIN as a DNS-based HTTPS origin."
        }
        val uri = URI(origin)
        require(uri.host != null && uri.host.length <= 253 && uri.port <= 65535) {
            "SUPPORTFLOW_API_ORIGIN has an invalid host or port."
        }
        require(releaseSigning.values.none { it.isNullOrBlank() } && releaseKeystore?.isFile == true) {
            "Configure the protected SupportFlow release keystore and all signing environment variables."
        }
    }
}

android {
    namespace = "local.supportflow.supportflow"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "local.supportflow.supportflow"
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
    }

    signingConfigs {
        create("upload") {
            storeFile = releaseKeystore
            storePassword = releaseSigning["SUPPORTFLOW_KEYSTORE_PASSWORD"]
            keyAlias = releaseSigning["SUPPORTFLOW_KEY_ALIAS"]
            keyPassword = releaseSigning["SUPPORTFLOW_KEY_PASSWORD"]
        }
    }

    buildTypes {
        debug {
            applicationIdSuffix = ".dev"
        }
        release {
            signingConfig = signingConfigs.getByName("upload")
        }
    }
}

androidComponents.onVariants(androidComponents.selector().withBuildType("release")) { variant ->
    // Flutter's app bundle can otherwise retain a plugin library for a 32-bit ABI.
    variant.packaging.jniLibs.excludes.addAll("**/armeabi-v7a/**", "**/x86/**")
}

tasks.matching {
    it.name in setOf("preReleaseBuild", "validateSigningRelease", "compileFlutterBuildRelease")
}.configureEach {
    dependsOn(verifyReleaseConfiguration)
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

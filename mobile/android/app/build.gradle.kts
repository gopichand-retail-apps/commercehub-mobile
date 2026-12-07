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

val dartDefines = providers.gradleProperty("dart-defines").orElse("").map { encoded ->
    encoded.split(',').filter(String::isNotEmpty).map {
        String(Base64.getDecoder().decode(it), Charsets.UTF_8)
    }
}
fun define(name: String) = dartDefines.get().filter { it.startsWith("$name=") }
    .singleOrNull()?.substringAfter('=') ?: ""

val callback = define("SUPPORTFLOW_AUTH_CALLBACK")
val callbackScheme = callback.removeSuffix("://callback/oauth")
val callbackSchemes = setOf("local.supportflow.supportflow.workforce", "local.supportflow.supportflow.staging.workforce",
    "local.supportflow.supportflow.dev.workforce")
val callbackConfigured = callbackScheme in callbackSchemes && callback == "$callbackScheme://callback/oauth"

val verifyReleaseConfiguration = tasks.register("verifyReleaseConfiguration") {
    doLast {
        val origin = define("SUPPORTFLOW_API_ORIGIN")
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
        when (define("SUPPORTFLOW_AUTH_MODE")) {
            "workforce" -> {
                require(callbackConfigured && callbackScheme != "local.supportflow.supportflow.dev.workforce") {
                    "Supply the exact staging or production SupportFlow callback."
                }
                val issuer = define("SUPPORTFLOW_AUTH_ISSUER")
                require(issuer.endsWith("/auth/v1") && originPattern.matches(issuer.removeSuffix("/auth/v1"))) {
                    "Supply the DNS HTTPS Supabase issuer ending in /auth/v1."
                }
                require(Regex("sb_publishable_[A-Za-z0-9_-]+").matches(define("SUPPORTFLOW_AUTH_PUBLISHABLE_KEY"))) {
                    "Supply a Supabase publishable key."
                }
                require(define("SUPPORTFLOW_AUTH_PROVIDERS").split(',').all { it in setOf("google", "azure", "apple", "facebook") }) {
                    "Supply the enabled workforce provider IDs."
                }
            }
            "local-rehearsal" -> require(uri.host == "api.supportflow.test") {
                "Local rehearsal release builds are restricted to api.supportflow.test."
            }
            else -> error("Select the workforce release or local TLS rehearsal profile explicitly.")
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
        manifestPlaceholders["supportFlowCallbackScheme"] = if (callbackConfigured) callbackScheme else "local.supportflow.supportflow.disabled"
        manifestPlaceholders["supportFlowCallbackEnabled"] = (callbackConfigured && define("SUPPORTFLOW_AUTH_MODE") == "workforce").toString()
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

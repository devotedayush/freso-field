import groovy.json.JsonSlurper
import java.util.Properties

plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

// Supply a Firebase Android client file from outside the source tree to enable native cloud requests.
val firebaseFile = providers.environmentVariable("FRESO_ANDROID_GOOGLE_SERVICES").orNull
val firebaseClient = firebaseFile?.let { path ->
    val config = JsonSlurper().parse(file(path)) as Map<*, *>
    val project = config["project_info"] as Map<*, *>
    val clients = config["client"] as List<*>
    val client = clients.map { it as Map<*, *> }.firstOrNull {
        val info = it["client_info"] as Map<*, *>
        (info["android_client_info"] as? Map<*, *>)?.get("package_name") == "app.freso.field"
    } ?: error("Supply a Firebase Android app registered for app.freso.field")
    val appId = (client["client_info"] as Map<*, *>)["mobilesdk_app_id"] as String
    val apiKey = ((client["api_key"] as List<*>).first() as Map<*, *>)["current_key"] as String
    listOf(project["project_id"] as String, appId, apiKey)
}
val signingFile = providers.environmentVariable("FRESO_ANDROID_SIGNING_PROPERTIES").orNull

android {
    namespace = "app.freso.field"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    buildFeatures { buildConfig = true }
    defaultConfig {
        applicationId = "app.freso.field"
        minSdk = maxOf(26, flutter.minSdkVersion)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        listOf("PROJECT_ID", "APP_ID", "API_KEY").forEachIndexed { i, name ->
            val value = firebaseClient?.get(i).orEmpty()
            require(value.all { it.isLetterOrDigit() || it in "-_:" })
            buildConfigField("String", "FIREBASE_$name", "\"$value\"")
        }
    }

    signingConfigs {
        if (signingFile != null) {
            val props = Properties().apply { file(signingFile).inputStream().use { load(it) } }
            create("fieldRelease") {
                storeFile = file(props.getProperty("storeFile"))
                storePassword = props.getProperty("storePassword")
                keyAlias = props.getProperty("keyAlias")
                keyPassword = props.getProperty("keyPassword")
            }
        }
    }
    buildTypes {
        release { signingConfig = signingConfigs.findByName("fieldRelease") }
    }
}

kotlin { compilerOptions { jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17 } }
flutter { source = "../.." }

dependencies {
    implementation(platform("com.google.firebase:firebase-bom:35.2.0"))
    implementation("com.google.firebase:firebase-ai")
    implementation("com.google.firebase:firebase-ai-ondevice:16.0.0-beta08")
    implementation("com.google.firebase:firebase-appcheck-playintegrity")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.2")
}

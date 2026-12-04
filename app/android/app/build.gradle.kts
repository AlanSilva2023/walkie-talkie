import java.util.Properties

plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

def keystoreFile = rootProject.file("key.properties")
def properties = new Properties()
if (keystoreFile.exists()) {
    properties.load(FileInputStream(keystoreFile))
}

android {
    namespace = "com.tiopatinhas.walkie_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.tiopatinhas.walkie_app"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            if (properties.containsKey("storeFile")) {
                storeFile = file(properties["storeFile"])
                storePassword = properties["storePassword"]
                keyAlias = properties["keyAlias"]
                keyPassword = properties["keyPassword"]
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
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

import com.android.build.api.variant.LibraryAndroidComponentsExtension
import org.jetbrains.kotlin.gradle.dsl.JvmTarget
import org.jetbrains.kotlin.gradle.tasks.KotlinCompile

group = "ai.xnotify.flutter"
version = "1.0-SNAPSHOT"

// Written by release/set-environment.sh from config/environments.yaml.
val nativeEnvironment = "staging"
val nativePackage = "ai.xnotify:push-staging"
val nativeVersion = "4.3.10"

buildscript {
    repositories {
        google()
        mavenCentral()
    }

    dependencies {
        // Flutter 3.41's versions. An app with newer ones uses its own.
        classpath("com.android.tools.build:gradle:8.11.1")
        classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:2.2.20")
    }
}

// The app has to find the native SDK too. Settings with PREFER_SETTINGS ignore this.
rootProject.allprojects {
    repositories {
        google()
        mavenCentral()
        maven("https://maven.xnotify.ai") { content { includeGroup("ai.xnotify") } }
    }
}

plugins {
    id("com.android.library")
}

// From Android Gradle plugin 9 (Flutter 3.44), Kotlin is already set up here.
if (extensions.getByType<LibraryAndroidComponentsExtension>().pluginVersion.major < 9) {
    apply(plugin = "org.jetbrains.kotlin.android")
}

android {
    namespace = "ai.xnotify.flutter.push"
    compileSdk = 36

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    sourceSets {
        getByName("main") { java.srcDirs("src/main/kotlin") }
        getByName("test") { java.srcDirs("src/test/kotlin") }
    }

    defaultConfig {
        minSdk = 23
        consumerProguardFiles("consumer-rules.pro")
        manifestPlaceholders["xnotifyEnvironment"] = nativeEnvironment
    }

    testOptions {
        unitTests.isIncludeAndroidResources = true
    }
}

tasks.withType<KotlinCompile>().configureEach {
    compilerOptions.jvmTarget = JvmTarget.JVM_17
}

dependencies {
    // Strict, because a plain version is only a minimum that another library could raise.
    implementation(nativePackage) { version { strictly(nativeVersion) } }
    // The native SDK's own dependency, for XNotifyPushMessaging.
    implementation("com.google.firebase:firebase-messaging:23.3.1")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.robolectric:robolectric:4.16")
    testImplementation("androidx.test:core:1.7.0")
}

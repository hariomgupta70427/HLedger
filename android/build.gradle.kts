allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

// home_widget asks for "1.+" of Glance and coroutines and "2.+" of WorkManager, so
// a release upstream can break this build with no change here. It already has:
// Glance 1.3 needs compileSdk 37, and coroutines 1.12 brings a Kotlin 2.3 stdlib
// that the 2.1 compiler cannot read. Pinned for every module, since the plugin
// is compiled as its own.
allprojects {
    configurations.all {
        resolutionStrategy {
            force("androidx.glance:glance:1.1.1")
            force("androidx.glance:glance-appwidget:1.1.1")
            force("androidx.glance:glance-material3:1.1.1")
            force("androidx.work:work-runtime:2.10.5")
            force("androidx.work:work-runtime-ktx:2.10.5")
            force("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.2")
            force("org.jetbrains.kotlinx:kotlinx-coroutines-core:1.10.2")
            force("org.jetbrains.kotlinx:kotlinx-coroutines-core-jvm:1.10.2")
        }
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

// firebase_auth compiles its Java at 17, and home_widget 0.9.0 ships Kotlin
// dependencies whose bytecode can't inline into a lower target. Pin Kotlin to 17
// for every subproject. Plugins whose Java compile stays on AGP's default are a
// target mismatch that kotlin.jvm.target.validation.mode=warning downgrades from
// error; mixing is safe here because core-library desugaring is enabled.
subprojects {
    tasks.withType<org.jetbrains.kotlin.gradle.tasks.KotlinCompile>().configureEach {
        kotlinOptions {
            jvmTarget = JavaVersion.VERSION_17.toString()
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
plugins {
    id("com.android.application") version "8.9.2"
    id("org.jetbrains.kotlin.android") version "2.1.20"
}

android {
    namespace = "com.matthewdailytools.seareader"
    compileSdk = 35
    testBuildType = providers.gradleProperty("seaReaderTestBuildType").orElse("debug").get()
    sourceSets.getByName("main").assets.srcDir("../../SeaReader.Native/Assets")
    androidResources.ignoreAssetsPatterns.add("SeaReader.ico")
    defaultConfig {
        applicationId = "com.matthewdailytools.seareader"
        minSdk = 26
        targetSdk = 35
        versionCode = 1
        versionName = "0.1.0"
        testInstrumentationRunner = "com.matthewdailytools.seareader.LibraryTestRunner"
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    bundle {
        language { enableSplit = false }
    }
}
kotlin { compilerOptions { jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17) } }

val releaseZipAlign = androidComponents.sdkComponents.sdkDirectory.map { sdk ->
    val executable = if (System.getProperty("os.name").startsWith("Windows")) "zipalign.exe" else "zipalign"
    sdk.file("build-tools/${android.buildToolsVersion}/$executable")
}
tasks.register<Exec>("verifyReleaseApkAlignment") {
    dependsOn("assembleRelease")
    val apk = layout.buildDirectory.file("outputs/apk/release/app-release-unsigned.apk")
    doFirst {
        commandLine(releaseZipAlign.get().asFile, "-c", "-P", "16", "4", apk.get().asFile)
    }
}


dependencies {
    testImplementation("junit:junit:4.13.2")
    implementation("androidx.annotation:annotation:1.9.1")
    implementation("androidx.customview:customview:1.0.0")
    implementation("com.tom-roush:pdfbox-android:2.0.27.0")
    implementation("com.google.mlkit:text-recognition:16.0.1")
    implementation("com.google.mlkit:text-recognition-chinese:16.0.1")
    implementation("com.google.mlkit:text-recognition-japanese:16.0.1")
    implementation("com.google.mlkit:translate:17.0.3")
}

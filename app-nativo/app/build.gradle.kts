plugins { id("com.android.application"); id("org.jetbrains.kotlin.android") }
android {
    namespace = "com.katsumi.app"
    compileSdk = 35
    defaultConfig {
        applicationId = "com.katsumi.app"
        minSdk = 26
        targetSdk = 33
        versionCode = 1
        versionName = "0.1"
    }
    compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
    kotlinOptions { jvmTarget = "17" }
}
dependencies { implementation("androidx.webkit:webkit:1.12.1") }

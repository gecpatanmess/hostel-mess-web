plugins {
    id("com.android.application")
}

android {
    namespace = "com.gecpatan.mess.superadmin"
    compileSdk = 35

    defaultConfig {
        applicationId = "com.gecpatan.mess.superadmin"
        minSdk = 24
        targetSdk = 35
        versionCode = 2
        versionName = "2.0.9"
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            signingConfig = signingConfigs.getByName("debug")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

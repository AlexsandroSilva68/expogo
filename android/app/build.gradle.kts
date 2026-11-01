plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.expogo.expogo"
    // Fixado em 37 (em vez de flutter.compileSdkVersion, que resolve para
    // 36 nesta versão do Flutter) porque o plugin permission_handler
    // (Módulo 4) exige compileSdk 37+; a platform 37.0 já estava instalada
    // localmente, então não depende de novo download via sdkmanager.bat
    // (ver risco conhecido em docs/log_desenvolvimento.md, Módulo 1).
    compileSdk = 37
    // Fixado na versão já instalada localmente (30.0.16138531) em vez de
    // flutter.ndkVersion (28.2.13676358). O projeto não usa código nativo/NDK;
    // deixar no padrão do Flutter faria o Gradle tentar baixar a versão exata
    // via sdkmanager.bat, que trava nesta máquina (ver docs/log_desenvolvimento.md).
    ndkVersion = "30.0.16138531"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.expogo.expogo"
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

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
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

dependencies {
    // FileProvider do relatório Excel ("Abrir", F5.5). A mesma versão que
    // o share_plus já traz para o APK (androidx.core:core-ktx:1.16.0):
    // declarada aqui só para o código do app compilar contra ela, sem
    // biblioteca nova no APK.
    implementation("androidx.core:core:1.16.0")
}

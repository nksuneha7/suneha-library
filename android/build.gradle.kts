import com.android.build.gradle.BaseExtension

allprojects {
    repositories {
        google()
        mavenCentral()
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

/*
 * Fix for Android plugin SDK configuration.
 * IMPORTANT: configure plugins before evaluationDependsOn(":app"),
 * otherwise Gradle can throw "It is too late to set compileSdk".
 */
subprojects {
    plugins.withId("com.android.application") {
        extensions.configure<BaseExtension>("android") {
            compileSdkVersion(36)

            defaultConfig {
                minSdk = 23
                targetSdk = 36
            }
        }
    }

    plugins.withId("com.android.library") {
        extensions.configure<BaseExtension>("android") {
            compileSdkVersion(36)

            defaultConfig {
                minSdk = 23
                targetSdk = 36
            }
        }
    }
}

subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}

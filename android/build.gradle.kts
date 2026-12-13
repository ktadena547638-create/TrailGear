// Configures repositories, shared build output folders, and plugin workarounds for Android.
allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

// Moves the Android build output into the shared Flutter build folder.
val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
// Adds the concurrent-futures library required by camera_android_camerax.
subprojects {
    if (name == "camera_android_camerax") {
        plugins.withId("com.android.library") {
            dependencies.add("implementation", "androidx.concurrent:concurrent-futures:1.2.0")
        }
    }
}
subprojects {
    project.evaluationDependsOn(":app")
}

// Registers the clean task to remove generated Android build files.
tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}

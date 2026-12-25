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
// AGP 9.3.1's lint CommentDetector calls List.removeLast(), which only exists on JDK 21+, and
// crashes release builds on JDK 17. Disable just its two checks; drop this once Gradle runs on
// JDK 21+ or AGP fixes the detector.
subprojects {
    listOf("com.android.application", "com.android.library").forEach { pluginId ->
        plugins.withId(pluginId) {
            extensions.configure<com.android.build.api.dsl.CommonExtension>("android") {
                lint.disable += setOf("EasterEgg", "StopShip")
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

allprojects {
    repositories {
        // 优先从 GitHub 解析 Xray 内核 AAR，避免 Flutter 镜像 5xx 导致构建失败
        ivy {
            name = "AndroidLibXrayLite"
            url = uri("https://github.com/2dust/AndroidLibXrayLite/releases/download")
            patternLayout {
                artifact("[revision]/libv2ray.aar")
            }
            metadataSources {
                artifact()
            }
            content {
                includeGroup("com.github.2dust")
            }
        }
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
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}

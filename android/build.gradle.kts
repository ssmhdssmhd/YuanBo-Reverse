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

// Flutter 国内镜像返回 5xx 时会拖垮 Xray AAR 的依赖解析，
// 这里让镜像仓库不再处理 com.github.2dust 分组，交给上面的 GitHub ivy 仓库。
gradle.projectsEvaluated {
    allprojects {
        repositories
            .withType(org.gradle.api.artifacts.repositories.MavenArtifactRepository::class.java)
            .configureEach {
                if (url.toString().contains("storage.flutter-io.cn")) {
                    content {
                        excludeGroup("com.github.2dust")
                    }
                }
            }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}

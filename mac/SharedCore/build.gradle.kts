import org.jetbrains.kotlin.gradle.plugin.mpp.apple.XCFramework

// Flow's shared core for the Mac app.
//
// Instead of copying the Android app's Kotlin, this build reads the Android
// files where they live (app/src/main/java) at build time. A YouTube fix merged
// from upstream reaches the Mac on the next build, with no porting.
//
// On the way in, each file goes through a portability step (the
// `portableAndroidSources` task):
//   1. Per-file text patches from patches/<path>.patch swap Java-only calls the
//      compat layer can't cover, or cut code the Mac can't build yet. They're written
//      against upstream's text.
//   2. Java imports are pointed at small stand-ins in io.github.aedev.flow.shared.compat
//      (Base64, URLDecoder, Log, Locale, IOException...), see `compatImports`.
// Files that are mostly Java- or Android-only get a hand-written twin instead.

plugins {
    kotlin("multiplatform") version "2.4.10"
    kotlin("plugin.serialization") version "2.4.10"
}

val androidSources = rootDir.resolve("../../app/src/main/java")

/** Android files the Mac builds, relative to app/src/main/java. */
val sharedFiles = listOf(
    "io/github/aedev/flow/innertube/**",
    "io/github/aedev/flow/data/model/Models.kt",
    "io/github/aedev/flow/data/model/RichText.kt",
    "io/github/aedev/flow/data/model/PlaylistInfo.kt",
    "io/github/aedev/flow/data/model/WatchRelatedPage.kt",
    "io/github/aedev/flow/data/images/ThumbnailTierPolicy.kt",
    "io/github/aedev/flow/data/images/YouTubeThumbnail.kt",
    "io/github/aedev/flow/data/images/DrawnSizeImage.kt",
    "io/github/aedev/flow/data/local/ThumbnailQuality.kt",
    "io/github/aedev/flow/utils/ThumbnailUrlResolver.kt",
    "io/github/aedev/flow/utils/YouTubeLink.kt",
    "io/github/aedev/flow/utils/relativedate/**",
    "io/github/aedev/flow/utils/protobuf/**",
    "io/github/aedev/flow/player/sabr/proto/ProtobufReader.kt",
)

/**
 * Files inside `sharedFiles` that don't build for the Mac yet: they use Android or
 * Java-only APIs, or depend on a file that does. Making these portable is the
 * next step; remove each one from this list as it is fixed.
 */
val notYetPortable = listOf<String>(
    "io/github/aedev/flow/innertube/ChannelBrowseCache.kt",
    "io/github/aedev/flow/innertube/InnerTube.kt",
    "io/github/aedev/flow/innertube/InnerTubeRetry.kt",
    "io/github/aedev/flow/innertube/YouTube.kt",
    "io/github/aedev/flow/innertube/YouTubeSearchParams.kt",
    "io/github/aedev/flow/innertube/models/response/WatchMetadataResponse.kt",
    "io/github/aedev/flow/innertube/models/response/WatchVideoActions.kt",
    "io/github/aedev/flow/innertube/pages/ArtistDiscographyParams.kt",
    "io/github/aedev/flow/innertube/pages/ArtistPage.kt",
    "io/github/aedev/flow/innertube/pages/CommentsParsing.kt",
    "io/github/aedev/flow/innertube/pages/JsonParsing.kt",
    "io/github/aedev/flow/innertube/pages/LiveMetadataUpdate.kt",
    "io/github/aedev/flow/innertube/pages/MixPlaylistPage.kt",
    "io/github/aedev/flow/innertube/pages/ServerAlert.kt",
    "io/github/aedev/flow/innertube/pages/TimedCommentsPage.kt",
    "io/github/aedev/flow/innertube/pages/VideoCommentsPage.kt",
    "io/github/aedev/flow/innertube/pages/VideoDescriptionPage.kt",
    "io/github/aedev/flow/innertube/pages/VideoDescriptionSections.kt",
    "io/github/aedev/flow/innertube/pages/VideoPlaylistPage.kt",
    "io/github/aedev/flow/innertube/pages/WatchPageHeader.kt",
    "io/github/aedev/flow/innertube/pages/WatchPlaylistPanel.kt",
    "io/github/aedev/flow/innertube/pages/WatchRelatedResults.kt",
    "io/github/aedev/flow/innertube/pages/channel/ChannelAbout.kt",
    "io/github/aedev/flow/innertube/pages/channel/ChannelFilter.kt",
    "io/github/aedev/flow/innertube/pages/channel/ChannelGridParser.kt",
    "io/github/aedev/flow/innertube/pages/channel/ChannelHeaderParser.kt",
    "io/github/aedev/flow/innertube/pages/channel/ChannelPage.kt",
    "io/github/aedev/flow/innertube/pages/channel/ChannelSearch.kt",
    "io/github/aedev/flow/innertube/pages/channel/ChannelShortsPage.kt",
    "io/github/aedev/flow/innertube/pages/channel/ChannelSortBar.kt",
    "io/github/aedev/flow/innertube/pages/channel/ChannelTabContent.kt",
    "io/github/aedev/flow/innertube/pages/channel/ChannelTabsParser.kt",
    "io/github/aedev/flow/innertube/pages/explore/ExploreDestinationPage.kt",
    "io/github/aedev/flow/innertube/pages/explore/ExploreDestinationParser.kt",
    "io/github/aedev/flow/innertube/pages/reel/ReelItemPage.kt",
    "io/github/aedev/flow/innertube/pages/reel/ReelLockupParser.kt",
    "io/github/aedev/flow/innertube/pages/reel/ReelOverlayPage.kt",
    "io/github/aedev/flow/innertube/pages/reel/ReelParams.kt",
    "io/github/aedev/flow/innertube/pages/reel/ReelSequencePage.kt",
    "io/github/aedev/flow/innertube/pages/renderer/CollaboratorDialog.kt",
    "io/github/aedev/flow/innertube/pages/renderer/CommunityPostsPage.kt",
    "io/github/aedev/flow/innertube/pages/renderer/ContentSignals.kt",
    "io/github/aedev/flow/innertube/pages/renderer/FeedItem.kt",
    "io/github/aedev/flow/innertube/pages/renderer/FeedItemParsers.kt",
    "io/github/aedev/flow/innertube/pages/renderer/LockupItemParser.kt",
    "io/github/aedev/flow/innertube/pages/renderer/PostAttachment.kt",
    "io/github/aedev/flow/innertube/pages/renderer/RendererJson.kt",
    "io/github/aedev/flow/innertube/pages/renderer/ShelfParser.kt",
    "io/github/aedev/flow/innertube/pages/search/SearchPageParser.kt",
    "io/github/aedev/flow/innertube/pages/search/SearchResultsPage.kt",
    "io/github/aedev/flow/utils/YouTubeLink.kt",
)

/**
 * Android files replaced on the Mac by a hand-written twin in src/commonMain/kotlin/twins,
 * because most of their code needs Java or Android APIs. When upstream changes one of
 * these, mirror the change in its twin.
 */
val twinned = listOf(
    "io/github/aedev/flow/innertube/models/YouTubeLocale.kt",
    "io/github/aedev/flow/innertube/pages/CompactNumberSuffixes.kt",
    "io/github/aedev/flow/data/localmedia/LocalMediaIds.kt",
)

/** Java and Android imports, and the Mac stand-ins they're pointed at. */
val compatImports = mapOf(
    "android.util.Log" to "io.github.aedev.flow.shared.compat.Log",
    "java.util.Base64" to "io.github.aedev.flow.shared.compat.Base64",
    "java.util.Locale" to "io.github.aedev.flow.shared.compat.Locale",
    "java.net.URLDecoder" to "io.github.aedev.flow.shared.compat.URLDecoder",
    "java.net.URLEncoder" to "io.github.aedev.flow.shared.compat.URLEncoder",
    "java.io.IOException" to "io.github.aedev.flow.shared.compat.IOException",
    "java.io.InterruptedIOException" to "io.github.aedev.flow.shared.compat.InterruptedIOException",
    "java.net.SocketTimeoutException" to "io.github.aedev.flow.shared.compat.SocketTimeoutException",
    "java.net.UnknownHostException" to "io.github.aedev.flow.shared.compat.UnknownHostException",
    "java.util.concurrent.ConcurrentHashMap" to "io.github.aedev.flow.shared.compat.ConcurrentHashMap",
    "java.util.concurrent.atomic.AtomicInteger" to "io.github.aedev.flow.shared.compat.AtomicInteger",
    "java.util.concurrent.atomic.AtomicLong" to "io.github.aedev.flow.shared.compat.AtomicLong",
    "java.util.concurrent.atomic.AtomicBoolean" to "io.github.aedev.flow.shared.compat.AtomicBoolean",
    "androidx.compose.runtime.Immutable" to "io.github.aedev.flow.shared.compat.Immutable",
    "androidx.compose.runtime.Stable" to "io.github.aedev.flow.shared.compat.Stable",
)

/** Names the JVM gives every file without an import, and where the Mac finds them. */
val implicitImports = listOf(
    Regex("""\bSystem(\.|::)(currentTimeMillis|nanoTime)\b""") to "io.github.aedev.flow.shared.compat.System",
    Regex("""\bCharsets\.""") to "io.github.aedev.flow.shared.compat.Charsets",
    Regex("""\.toByteArray\(Charsets""") to "io.github.aedev.flow.shared.compat.toByteArray",
    Regex("""\.toString\(Charsets""") to "io.github.aedev.flow.shared.compat.toString",
    Regex("""\bString\([^)]*Charsets""") to "io.github.aedev.flow.shared.compat.String",
    Regex("""(?<![.\w])synchronized\(""") to "io.github.aedev.flow.shared.compat.synchronized",
    Regex("""\.(lowercase|uppercase)\(Locale""") to "io.github.aedev.flow.shared.compat.lowercase",
    Regex("""\.(lowercase|uppercase)\(Locale""") to "io.github.aedev.flow.shared.compat.uppercase",
    Regex("""@Volatile\b""") to "kotlin.concurrent.Volatile",
    Regex("""@JvmName\b""") to "kotlin.jvm.JvmName",
    Regex("""@JvmStatic\b""") to "kotlin.jvm.JvmStatic",
    Regex("""@JvmField\b""") to "kotlin.jvm.JvmField",
    Regex("""@JvmOverloads\b""") to "kotlin.jvm.JvmOverloads",
    Regex("""@JvmInline\b""") to "kotlin.jvm.JvmInline",
    Regex("""\bDispatchers\.IO\b""") to "kotlinx.coroutines.IO",
)

val patchDir = projectDir.resolve("patches")
val portableOutput = layout.buildDirectory.dir("portable")

val portableAndroidSources by tasks.registering {
    val sourceRoot = androidSources
    val patchRoot = patchDir
    val includes = sharedFiles
    val skip = (notYetPortable + twinned).toSet()
    val imports = compatImports
    val implicit = implicitImports
    inputs.dir(sourceRoot)
    inputs.dir(patchRoot)
    inputs.property("files", includes + skip)
    outputs.dir(portableOutput)
    doLast {
        val out = portableOutput.get().asFile
        out.deleteRecursively()
        // "dir/**" matches everything under dir, "*" anything within one folder.
        val matchers = includes.map { pattern ->
            Regex(pattern.split("**").joinToString(".*") { part -> part.split("*").joinToString("[^/]*") { Regex.escape(it) } })
        }
        sourceRoot.walkTopDown().filter { it.isFile && it.extension == "kt" }.forEach { file ->
            val path = file.relativeTo(sourceRoot).invariantSeparatorsPath
            if (path in skip || matchers.none { it.matches(path) }) return@forEach
            var text = file.readText()

            val patch = patchRoot.resolve("$path.patch")
            if (patch.exists()) {
                val patchText = patch.readText()
                val finds = Regex("""<<<<<<< FIND\n(.*?)\n=======\n(.*?)\n?>>>>>>>""", RegexOption.DOT_MATCHES_ALL)
                for (block in finds.findAll(patchText)) {
                    val (find, replace) = block.destructured
                    check(find in text) { "patches/$path.patch no longer matches upstream: can't find\n$find" }
                    text = text.replace(find, replace)
                }
                // "<<<<<<< CUT FROM / ======= UP TO / >>>>>>>" drops code the Mac can't build yet.
                val cuts = Regex("""<<<<<<< CUT FROM\n(.*?)\n======= UP TO\n(.*?)\n>>>>>>>""", RegexOption.DOT_MATCHES_ALL)
                for (cut in cuts.findAll(patchText)) {
                    val (from, upTo) = cut.destructured
                    val start = text.indexOf(from)
                    val end = text.indexOf(upTo, startIndex = maxOf(start, 0))
                    check(start >= 0 && end > start) { "patches/$path.patch no longer matches upstream: can't cut from\n$from" }
                    text = text.removeRange(start, end)
                }
            }
            for ((from, to) in imports) text = text.replace(Regex("""(?m)^import ${Regex.escape(from)}$"""), "import $to")
            val added = implicit.filter { (pattern, name) ->
                pattern.containsMatchIn(text) && !Regex("""(?m)^import ${Regex.escape(name)}$""").containsMatchIn(text)
            }.map { it.second }.distinct()
            if (added.isNotEmpty()) {
                text = text.replaceFirst(Regex("""(?m)^(package [\w.]+)$"""), "$1\n\n" + added.joinToString("\n") { "import $it" })
            }

            out.resolve(path).apply { parentFile.mkdirs() }.writeText(text)
        }
    }
}

kotlin {
    jvm()
    val xcf = XCFramework("FlowShared")
    listOf(macosArm64(), macosX64()).forEach { target ->
        target.binaries.framework {
            baseName = "FlowShared"
            isStatic = true
            xcf.add(this)
        }
    }

    sourceSets {
        commonMain {
            kotlin.srcDir(portableAndroidSources)
            dependencies {
                implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.11.0")
                implementation("org.jetbrains.kotlinx:kotlinx-coroutines-core:1.11.0")
                implementation("io.ktor:ktor-client-core:3.5.2")
                implementation("io.ktor:ktor-client-content-negotiation:3.5.2")
                implementation("io.ktor:ktor-serialization-kotlinx-json:3.5.2")
                implementation("io.ktor:ktor-client-encoding:3.5.2")
            }
        }
        commonTest.dependencies {
            implementation(kotlin("test"))
        }
        jvmMain.dependencies {
            implementation("io.ktor:ktor-client-okhttp:3.5.2")
        }
        appleMain.dependencies {
            implementation("io.ktor:ktor-client-darwin:3.5.2")
        }
    }
}

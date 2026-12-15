import org.jetbrains.kotlin.gradle.plugin.mpp.apple.XCFramework

// Flow's shared core for the Mac app.
//
// Instead of copying the Android app's Kotlin, this build compiles the
// Android files where they already live (app/src/main/java). A YouTube fix
// merged from upstream reaches the Mac on the next build, with no porting.
// Only files listed in `sharedFiles` are compiled; anything that still needs
// Android or Java-only APIs stays out until it's made portable.

plugins {
    kotlin("multiplatform") version "2.4.10"
    kotlin("plugin.serialization") version "2.4.10"
}

val androidSources = rootDir.resolve("../../app/src/main/java")

/** Android files the Mac compiles as they are, relative to app/src/main/java. */
val sharedFiles = listOf(
    "io/github/aedev/flow/innertube/**",
    "io/github/aedev/flow/data/model/Models.kt",
    "io/github/aedev/flow/data/model/RichText.kt",
    "io/github/aedev/flow/data/model/PlaylistInfo.kt",
    "io/github/aedev/flow/data/model/WatchRelatedPage.kt",
    "io/github/aedev/flow/data/images/ThumbnailTierPolicy.kt",
    "io/github/aedev/flow/data/images/YouTubeThumbnail.kt",
    "io/github/aedev/flow/data/local/ThumbnailQuality.kt",
    "io/github/aedev/flow/utils/ThumbnailUrlResolver.kt",
    "io/github/aedev/flow/data/images/DrawnSizeImage.kt",
    "io/github/aedev/flow/utils/relativedate/RelativeDatePatterns.kt",
)

/**
 * Files inside `sharedFiles` that don't compile for the Mac yet: they use Android or
 * Java-only APIs, or depend on a file that does. Making these portable is the
 * next step; remove each one from this list as it is fixed.
 */
val notYetPortable = listOf<String>(
    "io/github/aedev/flow/innertube/ChannelBrowseCache.kt",
    "io/github/aedev/flow/innertube/InnerTube.kt",
    "io/github/aedev/flow/innertube/InnerTubeBodyGate.kt",
    "io/github/aedev/flow/innertube/InnerTubeRetry.kt",
    "io/github/aedev/flow/innertube/WebClientVersion.kt",
    "io/github/aedev/flow/innertube/WebClients.kt",
    "io/github/aedev/flow/innertube/YouTube.kt",
    "io/github/aedev/flow/innertube/YouTubeSearchParams.kt",
    "io/github/aedev/flow/innertube/models/YouTubeClient.kt",
    "io/github/aedev/flow/innertube/models/response/AudioXTags.kt",
    "io/github/aedev/flow/innertube/models/response/PaidPromotionResponse.kt",
    "io/github/aedev/flow/innertube/models/response/PlayerResponse.kt",
    "io/github/aedev/flow/innertube/models/response/WatchMetadataResponse.kt",
    "io/github/aedev/flow/innertube/models/response/WatchVideoActions.kt",
    "io/github/aedev/flow/innertube/pages/ArtistDiscographyParams.kt",
    "io/github/aedev/flow/innertube/pages/ArtistPage.kt",
    "io/github/aedev/flow/innertube/pages/ChartsPage.kt",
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
    "io/github/aedev/flow/innertube/pages/explore/MusicVideoChart.kt",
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
    "io/github/aedev/flow/innertube/pages/renderer/LockupDateAndViews.kt",
    "io/github/aedev/flow/innertube/pages/renderer/LockupItemParser.kt",
    "io/github/aedev/flow/innertube/pages/renderer/PostAttachment.kt",
    "io/github/aedev/flow/innertube/pages/renderer/RendererJson.kt",
    "io/github/aedev/flow/innertube/pages/renderer/ShelfParser.kt",
    "io/github/aedev/flow/innertube/pages/search/SearchPageParser.kt",
    "io/github/aedev/flow/innertube/pages/search/SearchResultsPage.kt",
)

/**
 * Android files replaced on the Mac by a twin in src/commonMain/kotlin/twins, because they
 * need Java or Android APIs. When upstream changes one of these, mirror the change in its twin.
 */
val twinned = listOf(
    "io/github/aedev/flow/innertube/utils/Utils.kt",
    "io/github/aedev/flow/innertube/models/YouTubeLocale.kt",
    "io/github/aedev/flow/innertube/pages/CompactNumberSuffixes.kt",
    "io/github/aedev/flow/innertube/pages/YouTubeCountParser.kt",
    "io/github/aedev/flow/utils/protobuf/ProtobufWriter.kt",
    "io/github/aedev/flow/utils/relativedate/RelativeUploadDateParser.kt",
    "io/github/aedev/flow/data/localmedia/LocalMediaIds.kt",
    "io/github/aedev/flow/player/sabr/proto/ProtobufReader.kt",
)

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
            kotlin.srcDir(androidSources)
            kotlin.include(sharedFiles + "io/github/aedev/flow/shared/**" + "twins/**")
            kotlin.exclude(notYetPortable + twinned)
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

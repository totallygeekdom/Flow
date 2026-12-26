import FlowCore

// The shared Kotlin framework exports Android's own models (Video, Comment, Playlist...),
// whose Swift names clash with FlowCore's. SharedEngine.swift imports both modules, so it
// names FlowCore's types through these aliases. This file imports only FlowCore, which
// makes each alias point at the right one.
typealias CoreVideo = Video
typealias CorePlayerInfo = PlayerInfo
typealias CoreStreamFormat = StreamFormat
typealias CoreCaptionTrack = CaptionTrack
typealias CoreComment = Comment
typealias CorePlaylist = Playlist
typealias CoreSearchResults = SearchResults
typealias CoreWatchNext = WatchNext
typealias CoreCommentsPage = CommentsPage
typealias CorePlaylistPage = PlaylistPage
typealias CoreChannel = Channel
typealias CoreChannelPage = ChannelPage
typealias CoreInteraction = Interaction
typealias CoreChapter = Chapter
typealias CoreSearchFilterGroup = SearchFilterGroup
typealias CoreSearchFilterOption = SearchFilterOption

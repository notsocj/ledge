import AppKit
import Testing
@testable import Ledge

private let chrome = #"{"type":"data","diff":false,"payload":{"bundleIdentifier":"com.google.Chrome","title":"A video","playing":true}}"#
private func reply(_ title: String, state: String = "playing") -> String {
    [state, title, "Northbound", "Long Way Home", "214000", "5250", "https://i.scdn.co/image/x"].joined(separator: "\u{1F}")
}

@Test func spotifyReplyAndBroadcastParse() throws {
    let track = try #require(Spotify.Track(script: reply("Afterglow")))
    #expect(track.title == "Afterglow" && track.isPlaying && track.duration == 214 && track.position == 5.25)
    #expect(track.artworkURL?.host() == "i.scdn.co")
    #expect(Spotify.Track(script: "") == nil) // stopped
    let paused = try #require(Spotify.Track(broadcast: ["Player State": "Paused", "Name": "Afterglow", "Duration": 214_000, "Playback Position": 12.5]))
    #expect(!paused.isPlaying && paused.duration == 214 && paused.position == 12.5)
    #expect(Spotify.Track(broadcast: ["Player State": "Stopped", "Name": "Afterglow"]) == nil)
}

/// With Spotify chosen, another app taking over the Mac's player changes nothing; switching back shows it.
@Test @MainActor func otherAppsNeverReplaceSpotify() {
    let player = NowPlaying()
    player.use(.spotify)
    var track = Spotify.Track(script: reply("Afterglow"))!
    track.artworkURL = nil // no download in tests
    player.show(track)
    player.apply(chrome)
    #expect(player.title == "Afterglow")
    player.use(.any)
    #expect(player.title == "A video" && player.artist.isEmpty)
}

/// The first song is silent, skipping announces only the last one, and pausing isn't a new song.
@Test @MainActor func onlyANewSongIsAnnounced() async throws {
    let player = NowPlaying()
    var announced: [String] = []
    player.onNewSong = { announced.append(player.title) }
    func play(_ title: String) {
        player.apply(#"{"type":"data","diff":false,"payload":{"bundleIdentifier":"x","title":"\#(title)","playing":true}}"#)
    }
    play("One")
    play("Two")
    play("Three")
    play("Three")
    try await Task.sleep(for: .milliseconds(1300))
    #expect(announced == ["Three"])
}

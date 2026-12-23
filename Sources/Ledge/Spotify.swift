import AppKit

/// Which app the island takes its music from.
enum MusicSource: String, CaseIterable {
    case any, spotify

    var title: String { self == .any ? "Any app" : "Spotify" }
    var emptyHint: String { self == .any ? "Play music in any app" : "Play something in Spotify" }
}

/// Reads and controls the Spotify app itself, so another app taking over the Mac's player changes nothing.
/// Song changes arrive as Spotify's own broadcast, which needs no permission; artwork, the exact position
/// and the controls go through AppleScript, which macOS asks about once.
enum Spotify {
    static let bundleID = "com.spotify.client"
    static let changed = Notification.Name("com.spotify.client.PlaybackStateChanged")

    static var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty }

    struct Track: Equatable {
        var title: String
        var artist: String
        var album: String
        var duration: TimeInterval
        var position: TimeInterval
        var isPlaying: Bool
        /// Only the script knows this; the broadcast leaves it out.
        var artworkURL: URL?

        /// Nil when the broadcast says playback stopped.
        init?(broadcast info: [AnyHashable: Any]) {
            guard let state = info["Player State"] as? String, state != "Stopped", let title = info["Name"] as? String else { return nil }
            self.title = title
            artist = info["Artist"] as? String ?? ""
            album = info["Album"] as? String ?? ""
            duration = ((info["Duration"] as? NSNumber)?.doubleValue ?? 0) / 1000
            position = (info["Playback Position"] as? NSNumber)?.doubleValue ?? 0
            isPlaying = state == "Playing"
        }

        /// The fields `query` returns, in its order.
        init?(script output: String) {
            let fields = output.components(separatedBy: "\u{1F}")
            guard fields.count == 7, !fields[1].isEmpty else { return nil }
            isPlaying = fields[0] == "playing"
            (title, artist, album) = (fields[1], fields[2], fields[3])
            duration = (Double(fields[4]) ?? 0) / 1000
            position = (Double(fields[5]) ?? 0) / 1000
            artworkURL = URL(string: fields[6]).flatMap { $0.scheme == "https" ? $0 : nil }
        }
    }

    enum Reply { case text(String), denied, failed }

    /// Whole milliseconds, because AppleScript writes decimals with the Mac's own decimal mark.
    static let query = """
        set s to character id 31
        if player state is stopped then return ""
        set t to current track
        return (player state as text) & s & (name of t) & s & (artist of t) & s & (album of t) & s & (duration of t) & s & (round (player position * 1000)) & s & (artwork url of t)
        """

    /// Runs lines inside `tell Spotify`, off the main thread. Never call it while Spotify is closed: it would open it.
    static func tell(_ body: String) async -> Reply {
        await Task.detached {
            let process = Process(), output = Pipe(), errors = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", "tell application id \"\(bundleID)\"\n\(body)\nend tell"]
            process.standardOutput = output
            process.standardError = errors
            do { try process.run() } catch { return .failed }
            let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            let error = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            process.waitUntilExit()
            if process.terminationStatus == 0 { return .text(text.trimmingCharacters(in: .newlines)) }
            return error.contains("-1743") ? .denied : .failed // -1743: the user said no to controlling Spotify
        }.value
    }

    static func openAutomationSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
    }
}

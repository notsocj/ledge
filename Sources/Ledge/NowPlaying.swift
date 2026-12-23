import AppKit
import CoreImage
import Observation

/// What's playing: in any app, streamed from mediaremote-adapter, or in Spotify alone (see `Spotify`). macOS 15.4+ blocks the private
/// MediaRemote API for third-party apps, so the adapter runs it inside Apple's own /usr/bin/perl.
@Observable @MainActor
final class NowPlaying {
    enum Command: Int {
        case togglePlayPause = 2, next = 4, previous = 5
    }

    private(set) var source = MusicSource.any
    /// macOS was told not to let Ledge control Spotify: songs still show, but artwork and controls can't work.
    private(set) var spotifyDenied = false
    /// A different song started. Not called for the first song Ledge sees.
    @ObservationIgnored var onNewSong: (() -> Void)?
    @ObservationIgnored private var announcedKey: String?
    @ObservationIgnored private var announcement: Task<Void, Never>?

    private(set) var title = ""
    private(set) var artist = ""
    private(set) var album = ""
    private(set) var artwork: NSImage?
    private(set) var accent: NSColor = .white
    private(set) var duration: TimeInterval = 0
    private(set) var isPlaying = false { didSet { if isPlaying != oldValue { playbackChanged() } } }
    /// Paused for a while, or not played yet: the closed notch stops showing it until you press play.
    private(set) var isIdle = true
    @ObservationIgnored var idleAfter = Duration.seconds(60)
    @ObservationIgnored private var idling: Task<Void, Never>?
    private(set) var appBundleID: String?
    private var elapsed: TimeInterval = 0
    private var elapsedAt = Date()

    @ObservationIgnored private var state: [String: Any] = [:]
    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var watchingSpotify = false
    @ObservationIgnored private var asking = false
    @ObservationIgnored private var spotifyChanges = 0 // so an answer that's older than a click or broadcast is dropped
    @ObservationIgnored private var artworkURL: URL?
    @ObservationIgnored private let script = Bundle.main.url(forResource: "mediaremote-adapter", withExtension: "pl")
    @ObservationIgnored private let framework = Bundle.main.privateFrameworksURL?.appendingPathComponent("MediaRemoteAdapter.framework")

    var hasTrack: Bool { !title.isEmpty }
    var trackKey: String { title + "\u{1}" + artist }

    // shortcut: assumes 1x playback speed, read payload["playbackRate"] if podcasts at 2x matter.
    func position(at date: Date) -> TimeInterval {
        isPlaying ? min(duration, elapsed + date.timeIntervalSince(elapsedAt)) : elapsed
    }

    private func playbackChanged() {
        idling?.cancel()
        if isPlaying { isIdle = false; return }
        idling = Task {
            try? await Task.sleep(for: idleAfter)
            if !Task.isCancelled { isIdle = true }
        }
    }

    func start() {
        guard !started else { return }
        started = true
        Task {
            var failures = 0
            while failures < 5 {
                if await stream() { failures = 0 } else { failures += 1 }
                try? await Task.sleep(for: .seconds(2))
            }
            print("Ledge: mediaremote-adapter keeps failing; now playing disabled")
        }
    }

    /// Switches where music comes from. Choosing Spotify is what makes macOS ask to let Ledge control it.
    func use(_ source: MusicSource) {
        guard source != self.source else { return }
        self.source = source
        announcedKey = nil
        artworkURL = nil
        if source == .spotify {
            show(nil)
            watchSpotify()
            refreshSpotify()
        } else {
            publish(artworkChanged: true)
        }
    }

    func stop() {
        process?.terminate()
    }

    func send(_ command: Command) {
        if command == .togglePlayPause, hasTrack {
            // Flip now so the button answers instantly; the adapter's next update confirms or corrects it.
            elapsed = position(at: .now)
            elapsedAt = .now
            isPlaying.toggle()
        }
        if source == .spotify {
            if spotifyDenied { return Spotify.openAutomationSettings() }
            guard Spotify.isRunning else { return }
            spotifyChanges += 1
            Task {
                let reply = await Spotify.tell(command == .next ? "next track" : command == .previous ? "previous track" : "playpause")
                if case .denied = reply { spotifyDenied = true }
                refreshSpotify()
            }
            return
        }
        _ = launch(["send", String(command.rawValue)])
    }

    /// Runs one `stream` process until it exits. Returns whether it delivered any data.
    private func stream() async -> Bool {
        let pipe = Pipe()
        guard let process = launch(["stream", "--micros", "--debounce=50"], output: pipe) else { return false }
        self.process = process
        var gotData = false
        do {
            for try await line in pipe.fileHandleForReading.bytes.lines {
                apply(line)
                gotData = true
            }
        } catch {
            print("Ledge: adapter stream failed: \(error)")
        }
        return gotData
    }

    private func launch(_ arguments: [String], output: Pipe? = nil) -> Process? {
        guard let script, let framework else {
            print("Ledge: mediaremote-adapter missing from the app bundle; build with ./build.sh")
            return nil
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = [script.path, framework.path] + arguments
        if let output { process.standardOutput = output }
        do {
            try process.run()
            return process
        } catch {
            print("Ledge: couldn't start perl: \(error)")
            return nil
        }
    }

    /// Each line is {"type":"data","diff":Bool,"payload":{...}}; a diff payload merges into the
    /// last state, where null means the key was removed.
    func apply(_ line: String) {
        guard let message = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { return }
        let payload = message["payload"] as? [String: Any] ?? [:]
        if message["diff"] as? Bool == true {
            for (key, value) in payload { state[key] = value is NSNull ? nil : value }
        } else {
            state = payload
        }

        if source == .any { publish(artworkChanged: message["diff"] as? Bool != true || payload.keys.contains("artworkData")) }
    }

    private func publish(artworkChanged: Bool) {
        title = state["title"] as? String ?? ""
        artist = state["artist"] as? String ?? ""
        album = state["album"] as? String ?? ""
        isPlaying = state["playing"] as? Bool ?? false
        // A browser plays through a helper process; its parent is the app you know.
        appBundleID = (state["parentApplicationBundleIdentifier"] ?? state["bundleIdentifier"]) as? String
        duration = (state["durationMicros"] as? Double ?? 0) / 1e6
        elapsed = (state["elapsedTimeMicros"] as? Double ?? 0) / 1e6
        elapsedAt = (state["timestampEpochMicros"] as? Double).map { Date(timeIntervalSince1970: $0 / 1e6) } ?? .now
        if artworkChanged {
            artwork = (state["artworkData"] as? String).flatMap { Data(base64Encoded: $0) }.flatMap(NSImage.init(data:))
            accent = artwork.flatMap(Self.accent(of:)) ?? .white
        }
        announce()
    }

    // MARK: Spotify

    private func watchSpotify() {
        guard !watchingSpotify else { return }
        watchingSpotify = true
        DistributedNotificationCenter.default().addObserver(forName: Spotify.changed, object: nil, queue: .main) { [weak self] note in
            let track = Spotify.Track(broadcast: note.userInfo ?? [:])
            MainActor.assumeIsolated {
                guard let self, self.source == .spotify else { return }
                self.spotifyChanges += 1
                self.show(track)
                self.refreshSpotify() // for the artwork
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.bundleIdentifier == Spotify.bundleID else { return }
            MainActor.assumeIsolated {
                guard let self, self.source == .spotify else { return }
                self.spotifyChanges += 1
                self.show(nil)
            }
        }
    }

    /// Asks Spotify where it is. The island also calls this while it's open, since Spotify doesn't announce seeking.
    func refreshSpotify() {
        guard source == .spotify, !asking, Spotify.isRunning else { return }
        asking = true
        let asked = spotifyChanges
        Task {
            let reply = await Spotify.tell(Spotify.query)
            asking = false
            guard source == .spotify else { return }
            // Something changed while Spotify was answering: ask again instead of showing the old song.
            guard asked == spotifyChanges else { return refreshSpotify() }
            switch reply {
            case .text(let text):
                spotifyDenied = false
                show(Spotify.Track(script: text))
            case .denied: spotifyDenied = true
            case .failed: break
            }
        }
    }

    func show(_ track: Spotify.Track?) {
        title = track?.title ?? ""
        artist = track?.artist ?? ""
        album = track?.album ?? ""
        duration = track?.duration ?? 0
        elapsed = track?.position ?? 0
        elapsedAt = .now
        isPlaying = track?.isPlaying ?? false
        appBundleID = track == nil ? nil : Spotify.bundleID
        if track == nil {
            (artwork, accent, artworkURL) = (nil, .white, nil)
        } else if let url = track?.artworkURL, url != artworkURL {
            artworkURL = url
            Task {
                // The last cover stays up until the new one is here, so songs crossfade.
                let image = (try? await URLSession.shared.data(from: url)).flatMap { NSImage(data: $0.0) }
                guard artworkURL == url else { return }
                artwork = image
                accent = image.flatMap(Self.accent(of:)) ?? .white
                if image == nil { artworkURL = nil } // try again on the next refresh
            }
        }
        announce()
    }

    /// Waits a moment, so skipping through songs announces only the one you land on, with its artwork.
    private func announce() {
        guard hasTrack, trackKey != announcedKey else { return }
        let first = announcedKey == nil
        announcedKey = trackKey
        announcement?.cancel()
        guard !first else { return }
        announcement = Task {
            try? await Task.sleep(for: .milliseconds(900))
            if !Task.isCancelled, isPlaying { onNewSong?() }
        }
    }

    // MARK: The playing app

    private var appURL: URL? { appBundleID.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) } }
    var appIcon: NSImage? { appURL.map { NSWorkspace.shared.icon(forFile: $0.path) } }
    var appName: String? { appURL.map { FileManager.default.displayName(atPath: $0.path) } }

    func openApp() {
        guard let appURL else { return }
        NSWorkspace.shared.openApplication(at: appURL, configuration: .init())
    }

    /// A made-up song for screenshots, so marketing images never show someone's real music.
    func showDemo(title: String, artist: String, album: String, artwork: NSImage, duration: TimeInterval, elapsed: TimeInterval) {
        (self.title, self.artist, self.album, self.artwork, self.duration, self.elapsed) = (title, artist, album, artwork, duration, elapsed)
        accent = Self.accent(of: artwork) ?? .white
        appBundleID = nil
        isPlaying = true
        elapsedAt = .now
    }

    private static let imageContext = CIContext()

    /// The artwork's average color, lifted and tamed so it stays legible on the black island.
    static func accent(of image: NSImage) -> NSColor? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let input = CIImage(cgImage: cgImage)
        let filter = CIFilter(name: "CIAreaAverage", parameters: [kCIInputImageKey: input, kCIInputExtentKey: CIVector(cgRect: input.extent)])
        guard let average = filter?.outputImage else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        imageContext.render(average, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        let color = NSColor(deviceRed: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255, blue: CGFloat(pixel[2]) / 255, alpha: 1)
        return NSColor(deviceHue: color.hueComponent, saturation: min(color.saturationComponent * 1.5, 0.65), brightness: max(color.brightnessComponent, 0.85), alpha: 1)
    }
}

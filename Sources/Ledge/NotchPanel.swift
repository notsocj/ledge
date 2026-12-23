import AppKit
import ApplicationServices
import Carbon.HIToolbox
import SwiftUI

final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    // Borderless windows still get pushed below the menu bar; the island has to sit over it.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// A short-lived message that grows the resting notch into a larger island.
enum Banner: Equatable {
    case level(symbol: String, value: Double)
    case battery(percent: Int, charging: Bool)
    case headphones(name: String, battery: Int?)
    case screenshot(NSImage)
    case message(symbol: String, text: String)
    case color(hex: String)
    case meeting(title: String, startsAt: Date)
    case mic(muted: Bool)
    case agent(name: String, waiting: Bool, project: String)
    case song(title: String, artist: String, artwork: NSImage?, accent: NSColor)
}

@Observable @MainActor
final class NotchModel {
    static let width: CGFloat = 532
    static let maxHeight: CGFloat = 330
    /// Extra room between the screen's edge and the top row, on top of centring it beside the notch.
    static let topMargin: CGFloat = 4
    /// Space above and below a tab's content inside the open island.
    static let contentInsets = (top: CGFloat(8), bottom: CGFloat(10))

    var expanded = false {
        didSet {
            if expanded { waitingAgents = [] } // opening the island counts as having seen them
            updateNotificationAvailability()
            onResize?()
        }
    }
    /// Agents still waiting on you after their banner has gone, oldest first.
    private(set) var waitingAgents: [WaitingAgent] = []
    var notchSize = CGSize(width: 180, height: 32)
    var tab: Tool = .home { didSet { onResize?() } }
    /// Each tab's measured content height, so the island fits what it shows and reopening doesn't resize again.
    var contentHeights: [Tool: CGFloat] = [:] { didSet { onResize?() } }
    /// Set while first-run setup runs inside the island; the island stays open until it's done.
    var onboarding: Onboarding? { didSet { onResize?() } }
    /// The measured height of setup while it's showing.
    var pageHeight: CGFloat = 200 { didSet { onResize?() } }
    /// A drag carrying files, anywhere on screen. `.far` hints at the notch; `.near` has opened the shelf to catch it.
    var fileDrag: FileDrag? { didSet { updateNotificationAvailability() } }
    @ObservationIgnored var onResize: (() -> Void)?

    var expandedSize: CGSize {
        let content = onboarding != nil ? pageHeight : contentHeights[tab] ?? 120
        return CGSize(width: Self.width, height: min(Self.maxHeight, Self.topMargin + notchSize.height + Self.contentInsets.top + content + Self.contentInsets.bottom))
    }
    /// Keep room for the expanded notification surface and its shadow after viewing a short tab.
    var panelHeight: CGFloat {
        guard banner != nil, !expanded else { return expandedSize.height }
        return max(expandedSize.height, notchSize.height + NotificationCapsule.height + NotificationCapsule.shadowSpace)
    }

    private(set) var banner: Banner? { didSet { onResize?() } }
    @ObservationIgnored private var bannerTask: Task<Void, Never>?
    @ObservationIgnored private var notifications = NotificationQueue()
    @ObservationIgnored var onBannerPresented: ((Banner) -> Void)?

    func tabs(in preferences: Preferences) -> [Tool] {
        let ranked = preferences.layout.tabOrder.filter(preferences.isOn)
        // Reserve a visible slot for the companion only after an explicit opt-in.
        return preferences.isOn(.f1) ? Array(ranked.prefix(Layout.maxTabs - 1)) + [.f1] : ranked
    }

    func show(_ banner: Banner, seconds: Double = 2) {
        synchronizeNotifications(delivered: notifications.submit(banner, seconds: seconds, at: .now))
    }

    /// An agent asked for you, or finished: finishing clears only that agent's own request in that project.
    func agent(_ agent: WaitingAgent, waiting: Bool) {
        waitingAgents.removeAll { $0 == agent }
        if waiting { waitingAgents.append(agent) }
    }

    func removeNotifications(for tool: Tool) {
        if tool == .agentAlerts { waitingAgents = [] }
        synchronizeNotifications(delivered: notifications.remove(where: { $0.sourceTool == tool }, at: .now))
    }

    /// Independent full-app snapshot samples must not wait behind the previous sample.
    func showSnapshot(_ banner: Banner) {
        guard Snapshots.folder != nil else { return }
        notifications = NotificationQueue()
        synchronizeNotifications(delivered: notifications.submit(banner, seconds: 60, at: .now))
    }

    func previewNotification() {
        let preview = Banner.message(symbol: "ledge-mark", text: "Notification preview")
        synchronizeNotifications(delivered: notifications.submit(preview, seconds: 6, at: .now, allowRepeat: true))
    }

    private func updateNotificationAvailability() {
        synchronizeNotifications(delivered: notifications.setSuspended(expanded || fileDrag != nil, at: .now))
    }

    private func synchronizeNotifications(delivered: Banner?) {
        // The shared island owns the transition; content stays in one surface.
        if banner != notifications.banner { banner = notifications.banner }
        if let delivered { onBannerPresented?(delivered) }
        bannerTask?.cancel()
        guard let deadline = notifications.nextDeadline else { bannerTask = nil; return }
        bannerTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow)))
            guard let self, !Task.isCancelled else { return }
            synchronizeNotifications(delivered: notifications.tick(at: .now))
        }
    }
}

struct WaitingAgent: Equatable { let name, project: String }

enum FileDrag { case far, near }

/// Owns the island window and every tool. The window is a fixed, expanded-size panel pinned to the
/// top center of the notched screen; it ignores the mouse while closed so the menu bar under its
/// clear area stays clickable.
@MainActor
final class NotchController {
    let model = NotchModel()
    let preferences = Preferences.shared
    let nowPlaying = NowPlaying()
    let usage = Usage()
    let shelf = Shelf()
    let clipboard = ClipboardHistory()
    let keepAwake = KeepAwake()
    let agenda = Agenda()
    let countdown = Countdown()
    let f1 = F1Companion()
    let colorPicker = ColorPicker()
    let worldClock = WorldClock.shared
    let microphone = Microphone()
    let audioOutputs = AudioOutputs()
    let ports = Ports()
    let inUse = InUse()
    let agents = AgentAlerts.shared
    private(set) lazy var meetingAlerts = MeetingAlerts(agenda: agenda)
    let notes = Notes()
    let stats = SystemStats()
    private let mediaKeys = MediaKeys()
    private let alerts = Alerts()
    private let snapper = WindowSnapper()
    private let panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private var mouseMonitor: Any?
    private var pendingOpen: Task<Void, Never>?
    private var pendingClose: Task<Void, Never>?
    private let dragPasteboard = NSPasteboard(name: .drag)
    private var dragChangeCount = 0
    private var checkedDragCount = -1 // the drag pasteboard generation already looked at, so it's read once per drag
    private var dragWatch: Task<Void, Never>?
    private var lastMove: (point: NSPoint, time: TimeInterval)?
    private var speed: CGFloat = 0 // pointer speed in points per second, smoothed

    /// In the order your personas rank them; the first `leftTabCount` go left of the notch.
    var tabs: [Tool] { model.tabs(in: preferences) }
    var leftTabs: [Tool] { Array(tabs.prefix(Tool.leftTabCount)) }
    var rightTabs: [Tool] { Array(tabs.dropFirst(Tool.leftTabCount)) }

    /// The closed island's F1 countdown follows the tab you chose: pick Home and the notch goes quiet.
    var showsF1Compact: Bool {
        preferences.isOn(.f1) && model.tab == .f1 && model.fileDrag == nil
            && !(preferences.isOn(.micMute) && microphone.isMuted)
            && closedActivities.isEmpty
    }

    /// Everything worth showing beside the closed notch right now, most important first.
    var closedActivities: [ClosedActivity] {
        ([.agent, .meeting] + preferences.layout.closedOrder).filter { activity in
            switch activity {
            case .agent: preferences.isOn(.agentAlerts) && !model.waitingAgents.isEmpty
            case .meeting: preferences.isOn(.meetingAlerts) && meetingAlerts.next != nil
            case .timer: preferences.isOn(.timer) && countdown.isActive
            case .media: preferences.isOn(.media) && nowPlaying.hasTrack && !nowPlaying.isIdle
            }
        }
    }

    init() {
        panel.level = .mainMenu + 3
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        model.onResize = { [weak self] in self?.fitPanel() }
        let host = NSHostingView(rootView: NotchView(app: self))
        host.sizingOptions = [] // the panel frame is ours; don't let SwiftUI resize it
        panel.contentView = host
        layout()
        if Snapshots.folder == nil { panel.orderFrontRegardless() } // snapshots render off-screen instead

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.layout() }
        }
        // Global monitors only see events aimed at other apps: exactly when the cursor is outside our
        // panel, or over it while it ignores the mouse. That covers both entering and leaving.
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }

        model.onBannerPresented = { [weak self] banner in
            guard Snapshots.folder == nil, self?.preferences.notificationSounds == true,
                  let sound = banner.notificationSound else { return }
            NSSound(named: sound)?.play()
        }
        let show: (Banner) -> Void = { [weak self] in self?.showBanner($0) }
        mediaKeys.onChange = show
        alerts.onBanner = { [weak self] in self?.showBanner($0, seconds: 3) }
        countdown.onFinish = { [weak self] finish in
            let banner: Banner = switch finish {
            case .timer: .message(symbol: "stopwatch-bold", text: "Time's up")
            case .focusDone: .message(symbol: "leaf-linear", text: "Break time")
            case .breakOver: .message(symbol: "brain-linear", text: "Back to focus")
            }
            self?.showBanner(banner, seconds: 4)
        }
        colorPicker.onPicked = { [weak self] in self?.showBanner(.color(hex: $0), seconds: 2.5) }
        microphone.onChange = { [weak self] in self?.showBanner(.mic(muted: $0)) }
        meetingAlerts.onBanner = { [weak self] in self?.showBanner($0, seconds: 8) }
        audioOutputs.onSwitch = { [weak self] in self?.showBanner(.message(symbol: "speaker-minimalistic-linear", text: $0), seconds: 2.5) }
        nowPlaying.use(Snapshots.folder == nil && preferences.isOn(.media) ? preferences.musicSource : .any)
        preferences.onMusicSource = { [weak self] source in
            guard let self, preferences.isOn(.media) else { return }
            nowPlaying.use(source)
        }
        nowPlaying.onNewSong = { [weak self] in
            // With the island open you can already see it, and it shouldn't pop up after you close it.
            guard let self, preferences.songPeek, !model.expanded, Snapshots.folder == nil else { return }
            showBanner(.song(title: nowPlaying.title, artist: nowPlaying.artist, artwork: nowPlaying.artwork, accent: nowPlaying.accent), seconds: 2.5)
        }
        preferences.onChange = { [weak self] tool, on in self?.apply(tool, on: on) }
        for tool in Tool.allCases { apply(tool, on: preferences.isOn(tool)) }
        if let folder = Snapshots.folder {
            Task { await Snapshots.run(self, into: folder) }
            return
        }
        waitForAccessibility()

        NotificationCenter.default.addObserver(forName: .startOnboarding, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.startOnboarding() }
        }
        NotificationCenter.default.addObserver(forName: .previewNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.model.previewNotification()
            }
        }
        if !preferences.onboarded {
            // First launch: let the menu bar settle, then grow the island out of the notch to say hello.
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(1))
                self?.startOnboarding()
            }
        }
    }

    // MARK: Setup

    func startOnboarding() {
        let flow = Onboarding()
        flow.personas = preferences.personas
        flow.tools = Set(Tool.allCases.filter(preferences.isOn))
        withAnimation(Motion.snappy) { model.onboarding = flow }
        if !model.expanded { setExpanded(true) }
    }

    /// Applies the picked personas and tools, so services start (and ask for permissions) before the permissions step.
    func applyOnboardingChoices() {
        guard let flow = model.onboarding else { return }
        preferences.choose(flow.personas)
        for tool in Tool.allCases where tool != .home && preferences.isOn(tool) != flow.tools.contains(tool) {
            preferences.set(tool, on: flow.tools.contains(tool))
        }
        if !model.tabs(in: preferences).contains(model.tab) { model.tab = .home }
    }

    func finishOnboarding() {
        preferences.onboarded = true
        setExpanded(false)
        model.onboarding = nil
        showBanner(.message(symbol: "ledge-mark", text: "Hover here"), seconds: 3) // where to find it from now on
    }

    func measuredPage(_ height: CGFloat) {
        guard abs(model.pageHeight - height) > 0.5 else { return }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(reduceMotion ? nil : Motion.snappy) { model.pageHeight = height }
    }

    func quit() {
        nowPlaying.stop()
        f1.stop()
        notes.save()
        keepAwake.off()
    }

    func open(_ tab: Tool) {
        model.tab = tab
        if !model.expanded { setExpanded(true) }
    }

    /// `ledge://agent/<claude|codex>/<done|waiting>?project=<folder>`, sent by the agent alert script.
    func open(_ url: URL) {
        guard url.scheme == "ledge", url.host == "agent", preferences.isOn(.agentAlerts) else { return }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard parts.count >= 2, let agent = AgentAlerts.Agent(rawValue: parts[0]) else { return }
        let waiting = parts[1] == "waiting"
        let project = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "project" }?.value ?? ""
        let name = agent == .claude ? "Claude" : "Codex"
        model.agent(WaitingAgent(name: name, project: project), waiting: waiting)
        showBanner(.agent(name: name, waiting: waiting, project: project), seconds: waiting ? 10 : 6)
    }

    func pickColor() {
        setExpanded(false) // keep the island out of the way of what you're sampling
        colorPicker.pick()
    }

    func takeScreenshot() {
        setExpanded(false) // keep the island out of the shot
        Screenshot.capture { [weak self] url in
            guard let self, let image = NSImage(contentsOf: url) else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([image])
            if preferences.isOn(.shelf) { shelf.add([url]) }
            showBanner(.screenshot(image), seconds: 3)
        }
    }

    private func showBanner(_ banner: Banner, seconds: Double = 2) {
        guard banner.sourceTool.map(preferences.isOn) ?? true else { return }
        model.show(banner, seconds: seconds)
    }

    private func apply(_ tool: Tool, on: Bool) {
        if !on { model.removeNotifications(for: tool) }
        switch tool {
        case .f1:
            if on, Snapshots.folder == nil { f1.start() } else { f1.stop() }
        case .media: if on, Snapshots.folder == nil { nowPlaying.use(preferences.musicSource); nowPlaying.start() } // keeps streaming until relaunch once on; it's cheap. Snapshots use demo music.
        case .clipboard: on ? clipboard.start() : clipboard.stop()
        case .keepAwake: if !on { keepAwake.off() }
        case .volumeHUD: on ? mediaKeys.start() : mediaKeys.stop()
        case .alerts: on ? alerts.start() : alerts.stop()
        case .windowSnapping: on ? snapper.start() : snapper.stop()
        case .screenshot:
            if on {
                HotKeys.register(10, key: kVK_ANSI_S, modifiers: controlKey | optionKey) { [weak self] in self?.takeScreenshot() }
            } else {
                HotKeys.unregister(10)
            }
        case .colorPicker:
            if on {
                HotKeys.register(11, key: kVK_ANSI_P, modifiers: controlKey | optionKey) { [weak self] in self?.pickColor() }
            } else {
                HotKeys.unregister(11)
            }
        case .micMute:
            if on {
                microphone.start()
                HotKeys.register(12, key: kVK_ANSI_M, modifiers: controlKey | optionKey) { [weak self] in self?.microphone.toggle() }
            } else {
                microphone.stop()
                HotKeys.unregister(12)
            }
        case .meetingAlerts: on && Snapshots.folder == nil ? meetingAlerts.start() : meetingAlerts.stop()
        case .inUse: on && Snapshots.folder == nil ? inUse.start() : inUse.stop()
        case .audioOutput: on ? audioOutputs.start() : audioOutputs.stop()
        case .ports, .agentAlerts: break // ports scan while their tab is open; agent links arrive by URL
        case .home, .shelf, .calendar, .timer, .notes, .stats, .menuBarHider, .worldClock: break // nothing to start or stop
        }
        if !on, model.tab == tool { model.tab = tabs.first ?? .media }
        if tool == .f1, on, !tabs.contains(model.tab) { model.tab = .f1 }
    }

    /// Accessibility tools can't start until the user allows it, which happens outside the app.
    private func waitForAccessibility() {
        let needed = Tool.allCases.filter { $0.needsAccessibility && preferences.isOn($0) }
        guard !needed.isEmpty, !AXIsProcessTrusted() else { return }
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        Task { [weak self] in
            while !AXIsProcessTrusted() { try? await Task.sleep(for: .seconds(2)) }
            guard let self else { return }
            for tool in needed where preferences.isOn(tool) { apply(tool, on: true) }
        }
    }

    private func layout() {
        guard let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main else { return }
        let frame = screen.frame
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            model.notchSize = CGSize(width: frame.width - left.width - right.width, height: screen.safeAreaInsets.top)
        } else {
            model.notchSize = CGSize(width: 180, height: NSStatusBar.system.thickness) // no notch: draw a pill instead
        }
        setPanelHeight(model.panelHeight)
    }

    private var pendingShrink: Task<Void, Never>?

    /// The window follows the island: it grows at once so nothing is clipped, and shrinks only after
    /// the island's spring has settled, so empty window never keeps the island open under the cursor.
    private func fitPanel() {
        let target = model.panelHeight
        pendingShrink?.cancel()
        if target >= panel.frame.height {
            setPanelHeight(target)
        } else {
            pendingShrink = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(450))
                guard let self, !Task.isCancelled else { return }
                setPanelHeight(model.panelHeight)
            }
        }
    }

    private func setPanelHeight(_ height: CGFloat) {
        guard let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main else { return }
        let frame = screen.frame
        panel.setFrame(NSRect(x: frame.midX - NotchModel.width / 2, y: frame.maxY - height, width: NotchModel.width, height: height), display: true)
    }

    /// Called by the view with each tab's natural content height.
    func measured(_ heights: [Tool: CGFloat]) {
        var updated = model.contentHeights
        for (tab, height) in heights where abs((updated[tab] ?? 0) - height) > 0.5 { updated[tab] = height }
        guard updated != model.contentHeights else { return }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(reduceMotion || !model.expanded ? nil : Motion.snappy) { model.contentHeights = updated }
    }

    private func handle(_ event: NSEvent) {
        guard Snapshots.folder == nil else { return } // the snapshot renderer drives the island itself
        let point = NSEvent.mouseLocation
        // Most moves happen nowhere near the notch: drop them before doing any work.
        if event.type == .mouseMoved, !model.expanded, model.fileDrag == nil, point.y < panel.frame.maxY - 200 {
            if pendingOpen != nil { pendingOpen?.cancel(); pendingOpen = nil }
            lastMove = nil
            return
        }
        track(point, at: event.timestamp)
        switch event.type {
        case .leftMouseDown:
            dragChangeCount = dragPasteboard.changeCount
            if snapping { snapper.mouseDown() }
        case .leftMouseDragged:
            if snapping { snapper.mouseDragged() }
            followFileDrag(to: point)
        case .leftMouseUp:
            if snapping { snapper.mouseUp() }
            if model.fileDrag != nil { endFileDrag() }
        default:
            break
        }
        guard model.fileDrag == nil else { return } // a file drag has its own open and close rules
        if model.expanded {
            guard model.onboarding == nil, !keepOpenZone.contains(point) else { return }
            // Leaving decisively closes at once; slipping just past the edge gets a moment's grace.
            if !panel.frame.insetBy(dx: -90, dy: -90).contains(point) { setExpanded(false) } else { scheduleClose() }
        } else if event.type == .mouseMoved {
            considerOpening(at: point)
        }
    }

    private var snapping: Bool { preferences.isOn(.windowSnapping) }

    /// The closed notch, widened a little and extended past the top edge where the cursor rests.
    private var hotZone: NSRect {
        let frame = panel.frame, notch = model.notchSize
        let wing: CGFloat = showsF1Compact && model.banner == nil ? F1CompactView.wingWidth(for: f1) : 14
        return NSRect(x: frame.midX - notch.width / 2 - wing, y: frame.maxY - notch.height, width: notch.width + wing * 2, height: notch.height + 2)
    }

    /// The open island plus a small margin, so a pointer resting on its edge doesn't flicker it shut.
    private var keepOpenZone: NSRect { panel.frame.insetBy(dx: -14, dy: -14) }

    /// Where a dragged file counts as "heading for the notch": a generous area under it.
    private var dropZone: NSRect {
        let frame = panel.frame
        return NSRect(x: frame.midX - 320, y: frame.maxY - 200, width: 640, height: 200)
    }

    // MARK: Hover

    private func track(_ point: NSPoint, at time: TimeInterval) {
        if let last = lastMove, time > last.time {
            let instant = hypot(point.x - last.point.x, point.y - last.point.y) / CGFloat(time - last.time)
            speed = speed * 0.6 + instant * 0.4
        }
        lastMove = (point, time)
    }

    /// The pointer's speed now: a pointer that has stopped sends no events, so a stale reading means it's at rest.
    private var currentSpeed: CGFloat {
        guard let last = lastMove, ProcessInfo.processInfo.systemUptime - last.time < 0.06 else { return 0 }
        return speed
    }

    /// Opens on intent: a brief rest over the notch, or a push against the top edge. A pointer sweeping
    /// along the menu bar passes over without setting it off.
    private func considerOpening(at point: NSPoint) {
        guard hotZone.contains(point) else {
            if pendingOpen != nil { pendingOpen?.cancel(); pendingOpen = nil }
            return
        }
        if point.y >= panel.frame.maxY - 1, currentSpeed < 2400 {
            pendingOpen?.cancel(); pendingOpen = nil
            setExpanded(true)
            return
        }
        guard pendingOpen == nil else { return }
        pendingOpen = Task { [weak self] in
            for _ in 0..<8 {
                try? await Task.sleep(for: .milliseconds(55))
                guard let self, !Task.isCancelled else { return }
                guard hotZone.contains(NSEvent.mouseLocation) else { pendingOpen = nil; return }
                if currentSpeed < 650 { pendingOpen = nil; setExpanded(true); return }
            }
            self?.pendingOpen = nil
        }
    }

    private func scheduleClose() {
        guard pendingClose == nil else { return }
        pendingClose = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(170))
            guard let self, !Task.isCancelled else { return }
            pendingClose = nil
            if model.expanded, model.onboarding == nil, model.fileDrag == nil, !keepOpenZone.contains(NSEvent.mouseLocation) {
                setExpanded(false)
            }
        }
    }

    // MARK: File drags

    /// Notices a drag carrying files anywhere on screen, hints at the notch, and opens the shelf as the
    /// drag comes near, so it's there to catch the drop without having to aim for the notch itself.
    private func followFileDrag(to point: NSPoint) {
        guard preferences.isOn(.shelf) else { return }
        if model.fileDrag == nil {
            let count = dragPasteboard.changeCount
            guard count != dragChangeCount, count != checkedDragCount else { return }
            checkedDragCount = count
            guard dragPasteboard.types?.contains(.fileURL) == true else { return }
            startFileDrag()
        }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if dropZone.contains(point), model.fileDrag != .near {
            withAnimation(reduceMotion ? nil : Motion.snappy) { model.fileDrag = .near }
            open(.shelf)
        } else if model.fileDrag == .near, !dropZone.insetBy(dx: -50, dy: -50).contains(point) {
            // Changed its mind: back to the hint, a little way out so the edge doesn't flicker.
            withAnimation(reduceMotion ? nil : Motion.snappy) { model.fileDrag = .far }
            setExpanded(false)
        }
    }

    private func startFileDrag() {
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(reduceMotion ? nil : Motion.open) { model.fileDrag = .far }
        // A drop on another app may not reach our monitor, so the drag also ends when the button lifts.
        dragWatch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(120))
                if NSEvent.pressedMouseButtons & 1 == 0 { self?.endFileDrag(); return }
            }
        }
    }

    private func endFileDrag() {
        dragWatch?.cancel()
        dragWatch = nil
        guard model.fileDrag != nil else { return }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(reduceMotion ? nil : Motion.close) { model.fileDrag = nil }
        // Dropped on the shelf: it stays open to show what landed. Dropped anywhere else: it closes.
        if model.expanded, !keepOpenZone.contains(NSEvent.mouseLocation) { setExpanded(false) }
    }

    private func setExpanded(_ expanded: Bool) {
        if expanded { pendingClose?.cancel(); pendingClose = nil } else { pendingOpen?.cancel(); pendingOpen = nil }
        panel.ignoresMouseEvents = !expanded
        if expanded, !preferences.isOn(model.tab) { model.tab = tabs.first ?? .media }
        // Reduce Motion: the island snaps between states instead of morphing.
        let animation = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : expanded ? Motion.open : Motion.close
        withAnimation(animation) { model.expanded = expanded }
    }
}

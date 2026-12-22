import SwiftUI

struct NotchView: View {
    let app: NotchController
    @State private var lyrics: [LyricLine]? // nil while looking them up
    @State private var tabDirection: CGFloat = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var model: NotchModel { app.model }
    private var nowPlaying: NowPlaying { app.nowPlaying }

    var body: some View {
        NotificationIsland(banner: !model.expanded && model.fileDrag == nil ? model.banner : nil,
                           notchSize: model.notchSize, restingSize: shapeSize,
                           expandedSize: model.expanded ? model.expandedSize : nil) {
            if model.expanded {
                expanded.transition(.asymmetric(insertion: .reveal, removal: .opacity.animation(Motion.easeOut(0.12))))
            } else {
                closed.transition(.opacity)
            }
        }
        .animation(reduceMotion || model.banner != nil ? nil : Motion.open, value: closedContent)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .task(id: model.expanded) {
            // Lyrics and progress follow a seek made in Spotify; nothing is asked while the island is closed.
            while model.expanded, nowPlaying.source == .spotify, !Task.isCancelled {
                nowPlaying.refreshSpotify()
                try? await Task.sleep(for: .seconds(3))
            }
        }
        .task(id: nowPlaying.trackKey) {
            lyrics = nil
            guard nowPlaying.hasTrack else { return }
            if Snapshots.folder != nil { lyrics = Snapshots.demoLyrics; return }
            let found = await LRCLIB.syncedLyrics(title: nowPlaying.title, artist: nowPlaying.artist, album: nowPlaying.album, duration: nowPlaying.duration)
            if !Task.isCancelled { lyrics = found }
        }
    }

    /// What the closed island shows beside the notch, most urgent first.
    private struct Closed: Equatable {
        enum Content: Equatable { case drop, micMuted, live([ClosedActivity]), f1, nothing }
        var content: Content
        /// Green while a camera is on, orange for the microphone: the colours macOS uses for the same thing.
        var dot: Color?
    }

    private var closedContent: Closed {
        if model.fileDrag != nil { return Closed(content: .drop) } // a file on its way: say where it can go
        // A muted mic outranks everything: it's what you need to know before you speak.
        if app.preferences.isOn(.micMute), app.microphone.isMuted { return Closed(content: .micMuted) }
        let live = ClosedActivity.sides(app.closedActivities)
        let dot: Color? = !app.preferences.isOn(.inUse) ? nil : app.inUse.camera ? .green : app.inUse.microphone ? .orange : nil
        return Closed(content: !live.isEmpty ? .live(live) : app.showsF1Compact ? .f1 : .nothing, dot: dot)
    }

    private var shapeSize: CGSize {
        let closed = closedContent
        var wing: CGFloat = switch closed.content {
        case .drop: 98
        case .micMuted: 58
        case .live([.agent]): 82
        case .live([.media]): 38
        case .live(let live): live.count == 2 && live.contains(.meeting) ? 70 : 58
        case .f1: F1CompactView.wingWidth(for: app.f1)
        case .nothing: 0
        }
        if closed.dot != nil { wing += wing == 0 ? 22 : 13 }
        return CGSize(width: model.notchSize.width + wing * 2, height: model.notchSize.height)
    }

    // MARK: Closed

    @ViewBuilder private var closed: some View {
        let closed = closedContent
        switch closed.content {
        case .drop:
            Wings(height: model.notchSize.height) {
                DropHint()
            } trailing: {
                Text("Drop here")
            }
            .accessibilityLabel("Drop files on the notch to keep them on the shelf")
        case .micMuted:
            Wings(height: model.notchSize.height) {
                MicIcon(muted: true, size: 15).foregroundStyle(.red)
            } trailing: {
                Text("Muted").foregroundStyle(.red)
            }
            .accessibilityLabel("Microphone muted")
        case .live(let live):
            // Alone, an activity spans the notch: what it is, then its value. Two take a side each.
            Wings(height: model.notchSize.height, dot: closed.dot) {
                if live.count == 1 { mark(live[0]) } else { compact(live[0]) }
            } trailing: {
                if live.count == 1 { value(live[0]) } else { compact(live[1]) }
            }
        case .f1:
            F1CompactView(companion: app.f1, height: model.notchSize.height, dot: closed.dot)
        case .nothing:
            if closed.dot != nil { Wings(height: model.notchSize.height, dot: closed.dot) {} trailing: {} }
        }
    }

    private var onBreak: Bool { app.countdown.focus?.onBreak == true }

    @ViewBuilder private func mark(_ activity: ClosedActivity) -> some View {
        switch activity {
        case .agent:
            let name = model.waitingAgents.last?.name ?? "Claude"
            Icon(name: name == "Codex" ? "codex-logo" : "claude-logo", size: 16)
                .accessibilityHidden(false)
                .accessibilityLabel("\(name) needs you")
        case .meeting:
            Icon(name: "calendar-linear", size: 15).foregroundStyle(Palette.notificationIris)
        case .timer:
            Icon(name: onBreak ? "leaf-linear" : "stopwatch-bold", size: 15).foregroundStyle(onBreak ? .green : .orange)
        case .media:
            Artwork(image: nowPlaying.artwork, size: model.notchSize.height - 12, radius: 5)
        }
    }

    @ViewBuilder private func value(_ activity: ClosedActivity) -> some View {
        switch activity {
        case .agent:
            Text("Needs you").foregroundStyle(Palette.notificationIris).accessibilityHidden(true) // the mark says it
        case .meeting:
            ticking { max(0, app.meetingAlerts.next?.timeIntervalSince($0) ?? 0) }.accessibilityHint("Until your meeting")
        case .timer:
            ticking { app.countdown.remaining(at: $0) }
        case .media:
            Icon(name: "soundwave-bold", size: 16)
                .foregroundStyle(Color(nsColor: nowPlaying.accent))
                .opacity(nowPlaying.isPlaying ? 1 : 0.5)
                .animation(Motion.ease(0.2), value: nowPlaying.isPlaying)
                .accessibilityLabel(nowPlaying.isPlaying ? "Playing" : "Paused")
        }
    }

    /// One side's worth of an activity, when another has the other side.
    @ViewBuilder private func compact(_ activity: ClosedActivity) -> some View {
        switch activity {
        case .agent:
            mark(.agent) // only ever here while it waits, so the logo says enough
        case .meeting:
            HStack(spacing: 4) {
                mark(.meeting)
                value(.meeting)
            }
        case .timer:
            value(.timer).foregroundStyle(onBreak ? .green : .orange) // the colour stands in for its icon
        case .media:
            mark(.media)
                .opacity(nowPlaying.isPlaying ? 1 : 0.5)
                .animation(Motion.ease(0.2), value: nowPlaying.isPlaying)
        }
    }

    private func ticking(_ remaining: @escaping (Date) -> TimeInterval) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let text = Countdown.format(remaining(context.date))
            Text(text).rollingDigits(text)
        }
    }

    // MARK: Open

    @ViewBuilder private var expanded: some View {
        if let flow = model.onboarding {
            VStack(spacing: 0) {
                OnboardingStrip(step: flow.step)
                    .frame(height: model.notchSize.height)
                    .padding(.horizontal, 8)
                    .padding(.top, NotchModel.topMargin)
                OnboardingView(app: app, flow: flow)
                    .fixedSize(horizontal: false, vertical: true)
                    .background { GeometryReader { Color.clear.preference(key: PageHeight.self, value: $0.size.height) } }
                    .padding(.top, NotchModel.contentInsets.top)
                    .padding(.horizontal, 10)
                    .padding(.bottom, NotchModel.contentInsets.bottom)
            }
            .frame(width: NotchModel.width, height: model.expandedSize.height, alignment: .top)
            .onPreferenceChange(PageHeight.self) { app.measuredPage($0) }
        } else {
            tabbed
        }
    }

    private var tabbed: some View {
        VStack(spacing: 0) {
            // Tabs on both sides of the notch.
            HStack(spacing: 0) {
                TabBar(tabs: app.leftTabs, selection: model.tab, select: select)
                Spacer(minLength: model.notchSize.width + 16)
                HStack(spacing: 4) {
                    TabBar(tabs: app.rightTabs, selection: model.tab, select: select)
                    if app.preferences.isOn(.keepAwake) { AwakeToggle(keepAwake: app.keepAwake) }
                }
            }
            .frame(height: model.notchSize.height)
            .padding(.horizontal, 17) // lines the outer icons up with the content below
            .padding(.top, NotchModel.topMargin)

            tabContent
                // Stats has tiles, which carry their own margins; everything else needs room around it.
                .padding(model.tab == .stats ? EdgeInsets() : EdgeInsets(top: 8, leading: 12, bottom: 10, trailing: 12))
                .fixedSize(horizontal: false, vertical: true) // natural height, which sizes the island
                .background { GeometryReader { Color.clear.preference(key: TabHeights.self, value: [model.tab: $0.size.height]) } }
                .id(model.tab)
                .transition(reduceMotion ? .opacity : .asymmetric(
                    insertion: .opacity.combined(with: .offset(x: tabDirection * 10)), // from the side it was picked on
                    removal: .opacity.animation(Motion.easeOut(0.1))))
                .padding(.top, NotchModel.contentInsets.top)
                .padding(.horizontal, 10)
                .padding(.bottom, NotchModel.contentInsets.bottom)
                .frame(maxWidth: .infinity, alignment: .top)
        }
        .frame(width: NotchModel.width, height: model.expandedSize.height, alignment: .top)
        .contentShape(Rectangle())
        .dropDestination(for: URL.self) { urls, _ in
            guard app.preferences.isOn(.shelf) else { return false }
            withAnimation(Motion.easeOut(0.2)) { app.shelf.add(urls) }
            if model.tab != .shelf { select(.shelf) }
            return true
        }
        .onPreferenceChange(TabHeights.self) { app.measured($0) }
    }

    private func select(_ tab: Tool) {
        guard tab != model.tab else { return }
        let tabs = app.tabs
        tabDirection = (tabs.firstIndex(of: tab) ?? 0) > (tabs.firstIndex(of: model.tab) ?? 0) ? 1 : -1
        withAnimation(reduceMotion ? Motion.easeOut(0.15) : Motion.snappy) { model.tab = tab }
    }

    @ViewBuilder private var tabContent: some View {
        switch model.tab {
        case .home: HomeView(app: app)
        case .media: MediaTab(nowPlaying: nowPlaying, lyrics: lyrics)
        case .shelf: ShelfView(shelf: app.shelf, dragging: model.fileDrag != nil)
        case .colorPicker: ColorsView(picker: app.colorPicker) { app.pickColor() }
        case .ports: PortsView(ports: app.ports)
        case .clipboard: ClipboardView(history: app.clipboard)
        case .timer: TimerView(countdown: app.countdown)
        case .notes: NotesView(notes: app.notes)
        case .stats: StatsView(stats: app.stats, usage: app.usage)
        case .f1: F1View(companion: app.f1)
        default: EmptyView()
        }
    }
}

private struct PageHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Each tab reports its own height under its own key, so during a tab switch the outgoing and
/// incoming tabs can't overwrite each other's measurement.
private struct TabHeights: PreferenceKey {
    static let defaultValue: [Tool: CGFloat] = [:]
    static func reduce(value: inout [Tool: CGFloat], nextValue: () -> [Tool: CGFloat]) {
        value.merge(nextValue()) { $1 }
    }
}

/// Tabs are icons only, so nothing shifts sideways when you switch; hovering names them.
private struct TabBar: View {
    let tabs: [Tool]
    let selection: Tool
    let select: (Tool) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(tabs) { tab in
                TabButton(tab: tab, selected: tab == selection) { select(tab) }
            }
        }
    }
}

private struct TabButton: View {
    let tab: Tool
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Group {
                if tab == .f1 {
                    F1Mark().frame(width: 26, height: 10) // Ledge's own mark
                } else {
                    Icon(name: tab.symbol, size: 15)
                }
            }
            .foregroundStyle(selected ? Palette.paper : hovering ? Palette.graphite : Palette.ash)
            .frame(minWidth: 25, minHeight: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
        .animation(Motion.ease(0.15), value: hovering)
        .help(tab.title)
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The one switch among the tabs: a filled white eye while your Mac is kept awake.
private struct AwakeToggle: View {
    let keepAwake: KeepAwake
    @State private var hovering = false

    var body: some View {
        let on = keepAwake.isOn
        Button { keepAwake.toggle() } label: {
            Icon(name: on ? "eye-bold" : "eye-linear", size: 15)
                .id(on)
                .transition(.blurReplace)
                .foregroundStyle(on ? Palette.paper : hovering ? Palette.graphite : Palette.ash)
                .frame(minWidth: 25, minHeight: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
        .animation(Motion.ease(0.15), value: hovering)
        .animation(Motion.easeOut(0.2), value: on)
        .help(on ? "Keeping your Mac awake. Click to let it sleep." : "Keep your Mac awake")
        .accessibilityLabel("Keep Mac awake")
        .accessibilityAddTraits(on ? [.isToggle, .isSelected] : .isToggle)
    }
}

/// The tray beside the notch while a file is dragged: it bobs gently, so the eye finds where to drop.
private struct DropHint: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            Icon(name: "inbox-linear", size: 16)
                .offset(y: reduceMotion ? 0 : sin(t * 5) * 1.5)
        }
    }
}

/// A microphone, struck through while muted (Solar has no muted-microphone icon).
struct MicIcon: View {
    let muted: Bool
    var size: CGFloat = 15

    var body: some View {
        Icon(name: "microphone-linear", size: size)
            .overlay {
                if muted {
                    Capsule().frame(width: 1.8, height: size * 1.15).rotationEffect(.degrees(-45))
                }
            }
    }
}

/// Content on both sides of the physical notch while the island is closed.
struct Wings<Leading: View, Trailing: View>: View {
    let height: CGFloat
    /// The camera or microphone is on.
    var dot: Color?
    @ViewBuilder let leading: Leading
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack {
            leading
            Spacer()
            HStack(spacing: 7) {
                trailing
                if let dot {
                    Circle().fill(dot).frame(width: 6, height: 6)
                        .accessibilityLabel(dot == .green ? "Camera in use" : "Microphone in use")
                }
            }
        }
        .font(Typeface.wing)
        .foregroundStyle(Palette.paper)
        .lineLimit(1)
        .padding(.horizontal, 8)
        .frame(height: height)
    }
}

/// A round icon button: faint circle on hover, a slight press-down, and symbol morphs on change.
/// Something switched on turns solid white with a black icon, so on and off can't be confused.
struct IconButton: View {
    let symbol: String
    let label: String
    var size: CGFloat = 15
    var box: CGFloat = 36
    var active = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Icon(name: symbol, size: size + 3)
                .id(symbol)
                .transition(.blurReplace) // play ⇄ pause and similar swaps blur into each other
                .frame(width: box, height: box)
                .background(Circle().fill(active ? Palette.paper : Palette.rail).opacity(hovering || active ? 1 : 0))
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        // Big media controls are always white; small utility buttons stay quiet until used.
        .foregroundStyle(active ? .black : hovering || box > 30 ? Palette.paper : Palette.graphite)
        .onHover { hovering = $0 }
        .animation(Motion.ease(0.15), value: hovering)
        .animation(Motion.easeOut(0.2), value: active)
        .animation(Motion.easeOut(0.2), value: symbol)
        .accessibilityLabel(label)
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(Motion.easeOut(0.16), value: configuration.isPressed)
    }
}

struct Artwork: View {
    let image: NSImage?
    let size: CGFloat
    let radius: CGFloat

    var body: some View {
        ZStack {
            Palette.rail
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .id(ObjectIdentifier(image))
                    .transition(.opacity)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: radius, style: .continuous))
        .animation(Motion.easeOut(0.25), value: image.map(ObjectIdentifier.init)) // crossfade on change
        .accessibilityHidden(true)
    }
}

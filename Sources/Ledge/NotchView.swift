import SwiftUI

struct NotchView: View {
    let app: NotchController
    @State private var lyrics: [LyricLine]? // nil while looking them up
    @State private var tabDirection: CGFloat = 1
    @Namespace private var pill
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
    private enum Closed: Equatable {
        case drop, micMuted, inUse, timer, media, f1, nothing
    }

    private var closedContent: Closed {
        if model.fileDrag != nil { return .drop } // a file on its way: say where it can go
        // A muted mic outranks everything: it's what you need to know before you speak.
        if app.preferences.isOn(.micMute), app.microphone.isMuted { return .micMuted }
        if app.preferences.isOn(.inUse), app.inUse.any { return .inUse }
        for activity in app.preferences.layout.closedOrder {
            switch activity {
            case .timer where app.preferences.isOn(.timer) && app.countdown.isActive: return .timer
            case .media where app.preferences.isOn(.media) && nowPlaying.hasTrack: return .media
            default: continue
            }
        }
        if app.showsF1Compact { return .f1 }
        return .nothing
    }

    private var shapeSize: CGSize {
        let wing: CGFloat = switch closedContent {
        case .drop: 104
        case .inUse: 64
        case .micMuted: 64
        case .timer: 64
        case .media: 44
        case .f1: F1CompactView.wingWidth(for: app.f1)
        case .nothing: 0
        }
        return CGSize(width: model.notchSize.width + wing * 2, height: model.notchSize.height)
    }

    // MARK: Closed

    @ViewBuilder private var closed: some View {
        switch closedContent {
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
        case .inUse:
            // Green for camera, orange for microphone: the colours macOS uses for the same thing.
            Wings(height: model.notchSize.height) {
                HStack(spacing: 6) {
                    if app.inUse.camera { Icon(name: "videocamera-linear", size: 15).foregroundStyle(.green) }
                    if app.inUse.microphone { MicIcon(muted: false, size: 15).foregroundStyle(.orange) }
                }
            } trailing: {
                Text(app.inUse.camera ? "Live" : "Mic on").foregroundStyle(app.inUse.camera ? .green : .orange)
            }
            .accessibilityLabel(app.inUse.camera ? "Camera in use" : "Microphone in use")
        case .timer:
            Wings(height: model.notchSize.height) {
                let onBreak = app.countdown.focus?.onBreak == true
                Icon(name: onBreak ? "leaf-linear" : "stopwatch-bold", size: 15).foregroundStyle(onBreak ? .green : .orange)
            } trailing: {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let text = Countdown.format(app.countdown.remaining(at: context.date))
                    Text(text).rollingDigits(text)
                }
            }
        case .media:
            Wings(height: model.notchSize.height) {
                Artwork(image: nowPlaying.artwork, size: model.notchSize.height - 12, radius: 5)
            } trailing: {
                Icon(name: "soundwave-bold", size: 16)
                    .foregroundStyle(Color(nsColor: nowPlaying.accent))
                    .opacity(nowPlaying.isPlaying ? 1 : 0.5)
                    .animation(Motion.ease(0.2), value: nowPlaying.isPlaying)
                    .accessibilityLabel(nowPlaying.isPlaying ? "Playing" : "Paused")
            }
        case .nothing:
            EmptyView()
        case .f1:
            F1CompactView(companion: app.f1, height: model.notchSize.height)
        }
    }

    // MARK: Open

    @ViewBuilder private var expanded: some View {
        if let flow = model.onboarding {
            VStack(spacing: 0) {
                OnboardingStrip(step: flow.step)
                    .frame(height: model.notchSize.height)
                    .padding(.horizontal, 22)
                OnboardingView(app: app, flow: flow)
                    .fixedSize(horizontal: false, vertical: true)
                    .background { GeometryReader { Color.clear.preference(key: PageHeight.self, value: $0.size.height) } }
                    .padding(.top, NotchModel.contentInsets.top)
                    .padding(.horizontal, 24)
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
            // Tab pills on both sides of the notch. One namespace, so the selection pill travels
            // between them, passing behind the notch.
            HStack(spacing: 0) {
                TabPills(tabs: app.leftTabs, selection: model.tab, namespace: pill, select: select)
                Spacer(minLength: model.notchSize.width + 16)
                TabPills(tabs: app.rightTabs, selection: model.tab, namespace: pill, select: select)
            }
            .frame(height: model.notchSize.height)
            .padding(.horizontal, 20)

            tabContent
                .fixedSize(horizontal: false, vertical: true) // natural height, which sizes the island
                .background { GeometryReader { Color.clear.preference(key: TabHeights.self, value: [model.tab: $0.size.height]) } }
                .id(model.tab)
                .transition(reduceMotion ? .opacity : .asymmetric(
                    insertion: .opacity.combined(with: .offset(x: tabDirection * 10)), // from the side it was picked on
                    removal: .opacity.animation(Motion.easeOut(0.1))))
                .padding(.top, NotchModel.contentInsets.top)
                .padding(.horizontal, 24)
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

/// Tabs as pills: the selected one shows its label, the rest shrink to icons so seven fit beside the notch.
private struct TabPills: View {
    let tabs: [Tool]
    let selection: Tool
    let namespace: Namespace.ID
    let select: (Tool) -> Void

    var body: some View {
        HStack(spacing: 1) {
            ForEach(tabs) { tab in
                TabPill(tab: tab, selected: tab == selection, namespace: namespace) { select(tab) }
            }
        }
    }
}

private struct TabPill: View {
    let tab: Tool
    let selected: Bool
    let namespace: Namespace.ID
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if tab == .f1 {
                    // Ledge's own F1 mark is the tab's icon and its name at once.
                    F1Mark().frame(width: 26, height: 10)
                } else {
                    Icon(name: tab.symbol, size: 14)
                }
                if selected && tab != .f1 {
                    Text(tab.shortTitle)
                        .font(Typeface.label)
                        .fixedSize()
                        .transition(.opacity)
                }
            }
            .foregroundStyle(selected || hovering ? Palette.paper : Palette.ash)
            .padding(.horizontal, selected ? 9 : 5)
            .frame(minWidth: 24, minHeight: 24)
            .background {
                if selected {
                    Capsule().fill(Palette.rail).matchedGeometryEffect(id: "pill", in: namespace)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
        .animation(Motion.ease(0.15), value: hovering)
        .help(tab.title)
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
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
    @ViewBuilder let leading: Leading
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack {
            leading
            Spacer()
            trailing
        }
        .font(Typeface.wing)
        .foregroundStyle(Palette.paper)
        .lineLimit(1)
        .padding(.horizontal, 14)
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

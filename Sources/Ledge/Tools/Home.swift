import AppKit
import EventKit
import SwiftUI

/// The first thing the island shows: the song at one side, what's next at the other, and nothing under the
/// notch between them. A line appears below only for something you'd want to know right now.
struct HomeView: View {
    let app: NotchController
    @State private var shown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if widgets.isEmpty && claude == nil {
                EmptyTab(symbol: "home-2-linear", title: "Nothing on Home", hint: "Turn on Now playing or Calendar week in Settings.")
            } else {
                HomeWidgets(nowPlaying: app.nowPlaying, agenda: app.agenda, widgets: widgets, claude: claude,
                            clocks: app.preferences.isOn(.worldClock) ? app.worldClock.zones : [], shown: shown, open: open)
            }
            let notices = HomeNotice.current(app)
            if !notices.isEmpty {
                NoticeRow(app: app, notices: notices, open: open).entrance(2, shown)
            }
        }
        .onAppear { shown = true }
        .task {
            await app.agenda.refreshIfAllowed()
            app.usage.refresh()
            while !Task.isCancelled {
                app.stats.sample()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    /// In the order your personas put them, skipping switched-off tools.
    private var widgets: [HomeWidget] {
        app.preferences.layout.homeWidgets.filter { app.preferences.isOn($0 == .media ? .media : .calendar) }
    }

    private var claude: Limit? {
        guard app.preferences.isOn(.stats), app.usage.showsClaude, case .limit(let limit) = app.usage.claude else { return nil }
        return limit
    }

    private func open(_ tool: Tool) {
        withAnimation(Motion.snappy) { app.open(tool) }
    }
}

/// Shared by Home and its isolated visual preview.
struct HomeWidgets: View {
    let nowPlaying: NowPlaying
    let agenda: Agenda
    let widgets: [HomeWidget]
    var claude: Limit?
    var clocks: [String] = []
    var shown = true
    /// Starting states, so previews can show them without a pointer.
    var showsControls = false
    @State var showsWeek = false
    let open: (Tool) -> Void
    @State private var selected = Calendar.current.startOfDay(for: .now)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 20) {
                ForEach(Array(widgets.enumerated()), id: \.offset) { index, widget in
                    let edge: Alignment = index == 0 ? .leading : .trailing
                    switch widget {
                    case .media:
                        MediaWidget(nowPlaying: nowPlaying, glows: index == 0, hovering: showsControls) { open(.media) }
                            .frame(maxWidth: .infinity, alignment: edge)
                            .entrance(index, shown)
                    case .week:
                        NextUp(agenda: agenda, day: selected, showsWeek: showsWeek, toggleWeek: toggleWeek)
                            .frame(maxWidth: widgets.count == 1 ? .infinity : claude == nil ? 244 : 186, alignment: edge)
                            .entrance(index, shown)
                    }
                }
                if !widgets.contains(.week), nowPlaying.hasTrack { // the calendar's side is free, so the song's progress goes there
                    TimelineView(.periodic(from: .now, by: 0.5)) { context in
                        ProgressRow(time: nowPlaying.position(at: context.date), duration: nowPlaying.duration,
                                    accent: Color(nsColor: nowPlaying.accent))
                    }
                    .frame(width: 130)
                    .entrance(1, shown)
                }
                // Always last, at the edge, so it's in the same spot whatever else Home shows.
                if let claude {
                    ClaudeReading(limit: claude) { open(.stats) }.entrance(widgets.count, shown)
                }
            }
            .frame(height: MediaWidget.artworkSize)
            if showsWeek && widgets.contains(.week) {
                WeekStrip(agenda: agenda, clocks: clocks, selected: $selected).transition(.opacity)
            }
        }
    }

    private func toggleWeek() {
        withAnimation(Motion.snappy) {
            showsWeek.toggle()
            if !showsWeek { selected = Calendar.current.startOfDay(for: .now) }
        }
    }
}

/// Home's parts settle in one after another as the island opens. The island opens dozens of times a
/// day, so the reveal is short and small enough never to feel like waiting.
private struct Entrance: ViewModifier {
    let index: Int
    let shown: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 4)
            .animation(Motion.easeOut(0.22).delay(Double(index) * 0.04), value: shown)
    }
}

private extension View {
    func entrance(_ index: Int, _ shown: Bool) -> some View { modifier(Entrance(index: index, shown: shown)) }
}

// MARK: Media

private struct MediaWidget: View {
    static let artworkSize: CGFloat = 56

    let nowPlaying: NowPlaying
    let glows: Bool
    @State var hovering: Bool
    let openPlayer: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 12) {
            ArtworkButton(nowPlaying: nowPlaying, size: Self.artworkSize, radius: Radius.inner, label: "Open the player", glows: glows, action: openPlayer)

            VStack(alignment: .leading, spacing: 3) {
                Text(nowPlaying.hasTrack ? nowPlaying.title : "Nothing playing")
                    .font(Typeface.title)
                    .foregroundStyle(Palette.paper)
                    .help(nowPlaying.hasTrack ? nowPlaying.title : "Nothing playing")
                // Pointing at the song melts the artist into the controls: the name blurs away as the buttons
                // spread out of where it started, and they fold back into it when the pointer leaves.
                let controls = hovering && nowPlaying.hasTrack
                ZStack(alignment: .leading) {
                    Text(nowPlaying.hasTrack ? nowPlaying.artist : nowPlaying.source.emptyHint)
                        .font(Typeface.row)
                        .foregroundStyle(Palette.graphite)
                        .modifier(Melt(shown: !controls, moves: !reduceMotion))
                    if nowPlaying.hasTrack {
                        HStack(spacing: 4) {
                            IconButton(symbol: "skip-previous-bold", label: "Previous track", size: 11, box: 26) { nowPlaying.send(.previous) }
                                .modifier(Melt(shown: controls, moves: !reduceMotion))
                            IconButton(symbol: playSymbol, label: playLabel, size: 14, box: 26) { nowPlaying.send(.togglePlayPause) }
                                .modifier(Melt(shown: controls, moves: !reduceMotion, order: 1))
                            IconButton(symbol: "skip-next-bold", label: "Next track", size: 11, box: 26) { nowPlaying.send(.next) }
                                .modifier(Melt(shown: controls, moves: !reduceMotion, order: 2))
                        }
                        .fixedSize()
                        .padding(.leading, -6) // the first icon lines up with the text, not its hover circle
                        .allowsHitTesting(controls)
                    }
                }
                .frame(height: 16)
            }
            .lineLimit(1)
            .contentTransition(.opacity)
            .animation(Motion.easeOut(0.25), value: nowPlaying.trackKey)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        // The controls are hidden until you point, which VoiceOver can't do.
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: playLabel) { nowPlaying.send(.togglePlayPause) }
        .accessibilityAction(named: "Next track") { nowPlaying.send(.next) }
        .accessibilityAction(named: "Previous track") { nowPlaying.send(.previous) }
    }

    private var playSymbol: String { nowPlaying.isPlaying ? "pause-bold" : "play-bold" }
    private var playLabel: String { nowPlaying.isPlaying ? "Pause" : "Play" }
}

/// One side of a morph. Hidden, it's a small blur gathered at the leading edge; shown, it's sharp and in
/// its place. The blur hides the moment both sides overlap, so they read as one thing changing shape.
/// A spring, so a pointer leaving halfway turns it around from wherever it is.
private struct Melt: ViewModifier {
    let shown: Bool
    /// Off under Reduce Motion, which leaves a plain fade.
    let moves: Bool
    /// Place in the row: later pieces travel further and start a moment later.
    var order = 0

    func body(content: Content) -> some View {
        let gathered = !shown && moves
        content
            .scaleEffect(gathered ? 0.6 : 1, anchor: .leading)
            .blur(radius: gathered ? 5 : 0)
            .offset(x: gathered ? CGFloat(order) * -30 : 0) // 30: a 26pt button and its gap
            .opacity(shown ? 1 : 0)
            .animation(moves ? .spring(duration: 0.35, bounce: 0.2).delay(shown ? Double(order) * 0.03 : 0) : Motion.easeOut(0.15), value: shown)
    }
}

// MARK: Tiles

/// The small square behind today's date, marking it as the button that opens the week.
private struct HomeTile<Content: View>: View {
    var selected = false
    let action: () -> Void
    @ViewBuilder let content: Content
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            content
                .frame(width: 46, height: 48)
                .background(RoundedRectangle(cornerRadius: Radius.inner, style: .continuous)
                    .fill(selected ? Palette.paper : hovering ? Palette.rail : Palette.well))
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
        .animation(Motion.ease(0.15), value: hovering)
    }
}

/// Just the mark and a number, quiet until you point at it or the limit is nearly spent.
private struct ClaudeReading: View {
    let limit: Limit
    let openStats: () -> Void
    @State private var hovering = false

    var body: some View {
        let percent = "\(Int(limit.percent.rounded()))%"
        let detail = "Claude limit: \(percent) used" + (limit.resetsAt.map { ", resets in \(Meter.until($0))" } ?? "")
        Button(action: openStats) {
            HStack(spacing: 5) {
                Icon(name: "claude-logo", size: 13)
                Text(percent)
                    .font(Typeface.value)
                    .foregroundStyle(limit.percent >= 90 ? Palette.warning : hovering ? Palette.paper : Palette.graphite)
            }
            .fixedSize()
            .frame(height: 28) // taller than it looks, so it's easy to click
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
        .animation(Motion.ease(0.15), value: hovering)
        .help(detail)
        .accessibilityLabel(detail)
    }
}

// MARK: Calendar

/// The day and its next event. Clicking the date opens the week.
private struct NextUp: View {
    let agenda: Agenda
    let day: Date
    let showsWeek: Bool
    let toggleWeek: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            HomeTile(selected: showsWeek, action: toggleWeek) {
                VStack(spacing: 0) {
                    Text(day.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                        .font(Typeface.micro)
                        .foregroundStyle(Color(nsColor: .systemRed))
                    Text(day.formatted(.dateTime.day()))
                        .font(.system(size: 19, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(showsWeek ? .black : Palette.paper)
                        .contentTransition(.opacity)
                }
            }
            .help(showsWeek ? "Hide the week" : "Show the week")
            .accessibilityLabel("\(day.formatted(date: .complete, time: .omitted)). \(showsWeek ? "Hide" : "Show") the week")
            detail
        }
    }

    @ViewBuilder private var detail: some View {
        switch agenda.access {
        case .granted:
            let events = agenda.events(on: day)
            if let next = events.first {
                VStack(alignment: .leading, spacing: 3) {
                    Text(next.title ?? "Untitled")
                        .font(Typeface.title)
                        .foregroundStyle(Palette.paper)
                        .help(next.title ?? "Untitled")
                    Text(Self.time(of: next) + (events.count > 1 && !showsWeek ? ", \(events.count - 1) more" : ""))
                        .font(Typeface.row.monospacedDigit())
                        .foregroundStyle(Palette.graphite)
                }
                .lineLimit(1)
                if let link = Agenda.meetingLink(for: next) {
                    Button("Join") { NSWorkspace.shared.open(link) }
                        .buttonStyle(JoinStyle())
                        .fixedSize()
                }
            } else {
                Text(Calendar.current.isDateInToday(day) ? "Nothing else today" : "Nothing planned")
                    .font(Typeface.row)
                    .foregroundStyle(Palette.graphite)
                    .lineLimit(1)
            }
        case .denied:
            Button("Allow calendar access") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
            }
            .buttonStyle(LinkStyle())
        case .unknown:
            Button("Connect calendar") { Task { await agenda.refresh() } }
                .buttonStyle(LinkStyle())
        }
    }

    private static func time(of event: EKEvent) -> String {
        event.startDate <= .now ? "Until \(event.endDate.formatted(date: .omitted, time: .shortened))" : event.startDate.formatted(date: .omitted, time: .shortened)
    }
}

/// The week, the rest of the chosen day, and other cities' times.
private struct WeekStrip: View {
    let agenda: Agenda
    let clocks: [String]
    @Binding var selected: Date
    @Namespace private var selection

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 0) {
                ForEach(agenda.weekDays, id: \.self) { day in
                    DayCell(day: day, selected: Calendar.current.isDate(day, inSameDayAs: selected),
                            hasEvents: agenda.access == .granted && !agenda.events(on: day).isEmpty, namespace: selection) {
                        withAnimation(Motion.snappy) { selected = day }
                    }
                }
            }
            .padding(.horizontal, -12) // the outer dates sit closer to the edges the row above lines up with
            let rest = agenda.access == .granted ? Array(agenda.events(on: selected).dropFirst()) : [] // the first is beside the date
            ForEach(rest.prefix(2), id: \.calendarItemIdentifier) { EventLine(event: $0) }
            if rest.count > 2 {
                Text("\(rest.count - 2) more").font(Typeface.caption).foregroundStyle(Palette.ash)
            }
            if !clocks.isEmpty {
                TimelineView(.everyMinute) { context in
                    HStack(spacing: 20) {
                        ForEach(clocks, id: \.self) { zone in
                            HStack(spacing: 4) {
                                Text(WorldClock.city(zone)).foregroundStyle(Palette.ash)
                                Text(WorldClock.time(zone, at: context.date)).foregroundStyle(Palette.graphite)
                            }
                        }
                    }
                    .font(Typeface.value)
                    .lineLimit(1)
                }
            }
        }
    }
}

private struct DayCell: View {
    let day: Date
    let selected: Bool
    let hasEvents: Bool
    let namespace: Namespace.ID
    let action: () -> Void

    var body: some View {
        let today = Calendar.current.isDateInToday(day)
        Button(action: action) {
            VStack(spacing: 2) {
                Text(day.formatted(.dateTime.weekday(.narrow)))
                    .font(Typeface.micro)
                    .foregroundStyle(Palette.ash)
                Text(day.formatted(.dateTime.day()))
                    .font(Typeface.value)
                    .foregroundStyle(selected ? .black : today ? Palette.paper : Palette.graphite)
                    .frame(width: 22, height: 22)
                    .background {
                        if today { Circle().fill(Palette.rail) } // still marked while another day is picked
                        if selected { Circle().fill(Palette.paper).matchedGeometryEffect(id: "day", in: namespace) }
                    }
                Circle()
                    .fill(Palette.ash)
                    .frame(width: 3, height: 3)
                    .opacity(hasEvents ? 1 : 0)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(day.formatted(date: .complete, time: .omitted) + (hasEvents ? ", has events" : ""))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A quiet inline action: grey until hovered, so it doesn't compete with the content around it.
private struct LinkStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        LinkLabel(configuration: configuration)
    }

    private struct LinkLabel: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(Typeface.caption.weight(.semibold))
                .foregroundStyle(hovering ? Palette.paper : Palette.graphite)
                .opacity(configuration.isPressed ? 0.6 : 1)
                .padding(.top, 2)
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
                .animation(Motion.ease(0.15), value: hovering)
        }
    }
}

// MARK: Notices

/// The few things worth a line on Home, and only while they're true. Everything else has its own tab.
enum HomeNotice: Equatable {
    case timer, awake, codex, battery

    static func current(timer: Bool, awake: Bool, codex: Double?, battery: Int?, onPower: Bool) -> [HomeNotice] {
        var notices: [HomeNotice] = []
        if timer { notices.append(.timer) }
        if awake { notices.append(.awake) }
        if let codex, codex >= 90 { notices.append(.codex) }
        if let battery, battery <= 20, !onPower { notices.append(.battery) }
        return notices
    }

    @MainActor static func current(_ app: NotchController) -> [HomeNotice] {
        var codex: Double?
        if app.preferences.isOn(.stats), app.usage.showsCodex, case .limit(let limit) = app.usage.codex { codex = limit.percent }
        return current(timer: app.preferences.isOn(.timer) && app.countdown.isActive, awake: app.keepAwake.isOn, codex: codex,
                       battery: app.stats.battery?.percent, onPower: app.stats.battery?.onPower ?? true)
    }
}

private struct NoticeRow: View {
    let app: NotchController
    let notices: [HomeNotice]
    let open: (Tool) -> Void

    var body: some View {
        HStack(spacing: 20) {
            ForEach(notices, id: \.self) { notice in
                switch notice {
                case .timer:
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Notice(symbol: "stopwatch-linear", text: Countdown.format(app.countdown.remaining(at: context.date)), tint: Palette.warning) { open(.timer) }
                    }
                case .awake:
                    Notice(symbol: "eye-bold", text: "Staying awake", tint: Palette.graphite) { app.keepAwake.off() }
                        .help("Your Mac won't sleep. Click to let it.")
                case .codex:
                    if case .limit(let limit) = app.usage.codex {
                        Notice(symbol: "codex-logo", text: "Codex \(Int(limit.percent.rounded()))%", tint: Palette.warning) { open(.stats) }
                    }
                case .battery:
                    Notice(symbol: "battery-low-bold", text: "\(app.stats.battery?.percent ?? 0)%", tint: Palette.warning) { open(.stats) }
                }
            }
        }
        .frame(height: 18)
    }
}

private struct Notice: View {
    let symbol: String
    let text: String
    let tint: Color
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Icon(name: symbol, size: 13)
                Text(text)
            }
            .font(Typeface.value)
            .foregroundStyle(hovering ? Palette.paper : tint)
            .fixedSize()
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
        .animation(Motion.ease(0.15), value: hovering)
    }
}

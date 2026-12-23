import EventKit
import Foundation
import Observation

/// A heads-up two minutes before each meeting, once per meeting, then a countdown beside the notch until it starts.
@Observable @MainActor
final class MeetingAlerts {
    static let leadTime: TimeInterval = 120

    /// When the meeting being counted down to starts.
    private(set) var next: Date?
    @ObservationIgnored var onBanner: ((Banner) -> Void)?
    @ObservationIgnored private let agenda: Agenda
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var announced: Set<String> = []
    @ObservationIgnored private var starting: Task<Void, Never>?

    init(agenda: Agenda) {
        self.agenda = agenda
    }

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        check()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        count(downTo: nil)
    }

    /// Clears itself the moment the meeting starts, rather than at the next check.
    func count(downTo date: Date?) {
        guard date != next else { return }
        next = date
        starting?.cancel()
        guard let date else { return }
        starting = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, date.timeIntervalSinceNow)))
            if !Task.isCancelled { self?.next = nil }
        }
    }

    private func check() {
        Task {
            await agenda.refreshIfAllowed() // never prompts; without calendar access there's nothing to announce
            guard timer != nil else { return } // switched off while the calendar loaded
            let soon = Self.startingSoon(agenda.week, at: .now)
            count(downTo: soon.first?.startDate) // also follows a meeting that moved or was cancelled
            for event in soon {
                let id = "\(event.calendarItemIdentifier)@\(event.startDate.timeIntervalSince1970)"
                guard !announced.contains(id) else { continue }
                announced.insert(id)
                onBanner?(.meeting(title: event.title ?? "Meeting", startsAt: event.startDate))
            }
        }
    }

    /// Timed events that start within the lead time.
    static func startingSoon(_ events: [EKEvent], at now: Date) -> [EKEvent] {
        events.filter { $0.startDate > now && $0.startDate.timeIntervalSince(now) <= leadTime }
    }
}

import Foundation
import Testing
@testable import Ledge

@Test func closedNotchShowsTwoWithArtworkOnTheLeft() {
    #expect(ClosedActivity.sides([.timer, .media]) == [.media, .timer])
    #expect(ClosedActivity.sides([.agent, .meeting, .timer, .media]) == [.agent, .meeting]) // only two fit
    #expect(ClosedActivity.sides([.timer]) == [.timer])
}

@Test @MainActor func aWaitingAgentStaysUntilItFinishesOrYouLook() {
    let model = NotchModel()
    let ledge = WaitingAgent(name: "Claude", project: "ledge"), site = WaitingAgent(name: "Claude", project: "site")
    model.agent(ledge, waiting: true)
    model.agent(ledge, waiting: true) // asking twice is still one request
    model.agent(site, waiting: true)
    model.agent(site, waiting: false)
    #expect(model.waitingAgents == [ledge]) // another project finishing leaves this one alone
    model.expanded = true
    #expect(model.waitingAgents.isEmpty)
}

@Test @MainActor func pausedMusicLeavesTheNotchAndPlayingBringsItBack() async throws {
    let player = NowPlaying()
    player.idleAfter = .milliseconds(80)
    func play(_ playing: Bool) {
        player.apply(#"{"type":"data","diff":false,"payload":{"bundleIdentifier":"x","title":"One","playing":\#(playing)}}"#)
    }
    play(false)
    #expect(player.isIdle) // already paused when Ledge opened
    play(true)
    #expect(!player.isIdle)
    play(false)
    #expect(!player.isIdle) // a short pause keeps it
    play(true)
    try await Task.sleep(for: .milliseconds(200))
    #expect(!player.isIdle) // playing again cancels the wait
    play(false)
    try await eventually { player.isIdle }
}

@Test @MainActor func theMeetingCountdownEndsWhenItStarts() async throws {
    let alerts = MeetingAlerts(agenda: Agenda())
    alerts.count(downTo: .now.addingTimeInterval(0.1))
    #expect(alerts.next != nil)
    try await eventually { alerts.next == nil }
}

/// Waits for something on a timer to happen, so a busy machine makes a test slower rather than wrong.
@MainActor func eventually(_ happened: () -> Bool) async throws {
    for _ in 0..<500 where !happened() { try await Task.sleep(for: .milliseconds(10)) }
    #expect(happened())
}

import CoreAudio
import Foundation
import Testing
@testable import Ledge

/// Adds and removes a private, silent audio device to make the system report a change.
private func changeDevices() -> Bool {
    let description = [kAudioAggregateDeviceNameKey: "Ledge test", kAudioAggregateDeviceUIDKey: "ledge-test-\(UUID().uuidString)",
                       kAudioAggregateDeviceIsPrivateKey: 1] as [String: Any]
    var device = AudioObjectID(0)
    guard AudioHardwareCreateAggregateDevice(description as CFDictionary, &device) == noErr else { return false }
    return AudioHardwareDestroyAggregateDevice(device) == noErr
}

@Test @MainActor func hardwareWatchReportsChangesUntilStopped() async throws {
    let watch = HardwareWatch()
    var calls = 0
    watch.start { calls += 1 }
    #expect(calls == 1) // reads the current state straight away
    watch.follow([.audio(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal)])
    guard changeDevices() else { return watch.stop() } // a machine with no audio system
    for _ in 0..<20 where calls == 1 { try await Task.sleep(for: .milliseconds(100)) }
    #expect(calls > 1)
    watch.stop()
    let settled = calls
    _ = changeDevices()
    try await Task.sleep(for: .milliseconds(400))
    #expect(calls == settled)
}

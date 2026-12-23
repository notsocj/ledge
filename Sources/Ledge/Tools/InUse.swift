import CoreAudio
import CoreMediaIO
import Observation

/// Whether any app is using the microphone or a camera right now, the same signals behind macOS's
/// orange and green dots. Which app it is isn't available to other apps, so only that it's on.
@Observable @MainActor
final class InUse {
    private(set) var microphone = false
    private(set) var camera = false
    @ObservationIgnored private let watch = HardwareWatch()
    @ObservationIgnored private var started = false

    /// For snapshots.
    func showDemo(microphone: Bool, camera: Bool) { (self.microphone, self.camera) = (microphone, camera) }

    func start() {
        guard !started else { return }
        started = true
        watch.start { [weak self] in self?.refresh() }
    }

    func stop() {
        started = false
        watch.stop()
        (microphone, camera) = (false, false)
    }

    private func refresh() {
        let input = Microphone.inputDevice, cameras = Self.cameras()
        // Follow first, then read, so a change in between isn't missed. Devices come and go, so this repeats each time.
        watch.follow(Set([.audio(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice, kAudioObjectPropertyScopeGlobal),
                          .camera(CMIOObjectID(kCMIOObjectSystemObject), CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices))]
            + (input.map { [.audio($0, kAudioDevicePropertyDeviceIsRunningSomewhere, kAudioObjectPropertyScopeGlobal)] } ?? [])
            + cameras.map { .camera($0, CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere)) }))
        let mic = input.map { Self.isRunning(microphone: $0) } ?? false, cam = cameras.contains { Self.isRunning(camera: $0) }
        if mic != microphone { microphone = mic }
        if cam != camera { camera = cam }
    }

    private static func isRunning(microphone: AudioObjectID) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var running = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(microphone, &address, 0, nil, &size, &running) == noErr && running != 0
    }

    private static func cameras() -> [CMIOObjectID] {
        var address = address(kCMIOHardwarePropertyDevices)
        var size = UInt32(0)
        guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &address, 0, nil, &size) == noErr else { return [] }
        var devices = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used = UInt32(0)
        guard CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &address, 0, nil, size, &used, &devices) == noErr else { return [] }
        return devices
    }

    private static func isRunning(camera: CMIOObjectID) -> Bool {
        var address = address(kCMIODevicePropertyDeviceIsRunningSomewhere)
        var running = UInt32(0), used = UInt32(0)
        return CMIOObjectGetPropertyData(camera, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &used, &running) == noErr && running != 0
    }

    private static func address(_ selector: Int) -> CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(selector), mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                  mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
    }
}

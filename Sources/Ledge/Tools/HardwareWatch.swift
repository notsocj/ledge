import CoreAudio
import CoreMediaIO
import Foundation

/// Tells its owner when something about the microphones or cameras changes, so nothing has to keep asking.
/// The system calls back with a pointer to this object, so whatever owns one keeps it for the app's lifetime.
@MainActor
final class HardwareWatch {
    /// One property of one device that's worth hearing about.
    enum Point: Hashable {
        case audio(AudioObjectID, AudioObjectPropertySelector, AudioObjectPropertyScope)
        case camera(CMIOObjectID, CMIOObjectPropertySelector)
    }

    private var points: Set<Point> = []
    private var backstop: Timer?
    private var onChange: (() -> Void)?

    /// Calls `refresh` on every change. It also runs twice a minute in case the audio system restarts and
    /// forgets who was listening.
    func start(_ refresh: @escaping () -> Void) {
        onChange = refresh
        let timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.onChange?() }
        }
        timer.tolerance = 10 // lets macOS batch it with other work
        backstop = timer
        refresh()
    }

    func stop() {
        backstop?.invalidate()
        backstop = nil
        onChange = nil
        follow([])
    }

    /// Moves to exactly these points; the ones already followed are left alone.
    func follow(_ wanted: Set<Point>) {
        for point in points.subtracting(wanted) { set(point, on: false) }
        points = points.intersection(wanted).union(wanted.subtracting(points).filter { set($0, on: true) })
    }

    @discardableResult private func set(_ point: Point, on: Bool) -> Bool {
        let context = Unmanaged.passUnretained(self).toOpaque()
        switch point {
        case .audio(let object, let selector, let scope):
            var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
            return (on ? AudioObjectAddPropertyListener(object, &address, audioChanged, context)
                       : AudioObjectRemovePropertyListener(object, &address, audioChanged, context)) == noErr
        case .camera(let object, let selector):
            var address = CMIOObjectPropertyAddress(mSelector: selector, mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                                    mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
            return (on ? CMIOObjectAddPropertyListener(object, &address, cameraChanged, context)
                       : CMIOObjectRemovePropertyListener(object, &address, cameraChanged, context)) == noErr
        }
    }

    /// Both systems call back on their own threads.
    nonisolated fileprivate static func changed(_ context: UnsafeMutableRawPointer?) {
        guard let context else { return }
        let watch = Unmanaged<HardwareWatch>.fromOpaque(context).takeUnretainedValue()
        DispatchQueue.main.async { MainActor.assumeIsolated { watch.onChange?() } }
    }
}

// Plain functions rather than closures: a listener can only be removed with the very same pointer it was added with.
private func audioChanged(_: AudioObjectID, _: UInt32, _: UnsafePointer<AudioObjectPropertyAddress>, _ context: UnsafeMutableRawPointer?) -> OSStatus {
    HardwareWatch.changed(context)
    return noErr
}

private func cameraChanged(_: CMIOObjectID, _: UInt32, _: UnsafePointer<CMIOObjectPropertyAddress>?, _ context: UnsafeMutableRawPointer?) -> OSStatus {
    HardwareWatch.changed(context)
    return noErr
}

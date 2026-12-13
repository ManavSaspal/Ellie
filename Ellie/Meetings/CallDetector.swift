import CoreAudio
import Foundation
import Observation

/// Notices when a call app starts or stops using the microphone, so Ellie
/// can offer to take notes (like Granola does).
///
/// How: Core Audio keeps a list of every app using audio, and can say which
/// ones are recording from the mic right now. Ellie checks that list every
/// few seconds. It only reads app names, never any audio, and needs no
/// extra permission.
@Observable
final class CallDetector {
    /// The friendly name of the call app using the mic, like "Zoom", or nil.
    private(set) var callApp: String?

    @ObservationIgnored private var loop: Task<Void, Never>?

    /// Apps that host calls, by the start of their bundle identifier.
    /// Browsers are included because Google Meet runs in one.
    private static let callApps: [(prefix: String, name: String)] = [
        ("us.zoom", "Zoom"),
        ("com.microsoft.teams", "Teams"),
        ("com.apple.FaceTime", "FaceTime"),
        ("com.tinyspeck.slackmacgap", "Slack"),
        ("com.hnc.Discord", "Discord"),
        ("Cisco-Systems.Spark", "Webex"),
        ("net.whatsapp.WhatsApp", "WhatsApp"),
        ("com.google.Chrome", "Chrome"),
        ("company.thebrowser", "Arc"),
        ("com.brave.Browser", "Brave"),
        ("com.microsoft.edgemac", "Edge"),
        ("org.mozilla.firefox", "Firefox"),
        ("com.apple.Safari", "Safari"),
        ("com.apple.WebKit", "Safari"),   // Safari records through a shared WebKit helper
    ]

    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                self?.callApp = Self.appUsingMic()
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    /// The first known call app currently recording from the mic.
    private static func appUsingMic() -> String? {
        let me = getpid()
        for process in processObjects() {
            guard uint32(process, kAudioProcessPropertyIsRunningInput) == 1,
                  pid(process) != me,
                  let bundleID = string(process, kAudioProcessPropertyBundleID) else { continue }
            if let match = callApps.first(where: { bundleID.hasPrefix($0.prefix) }) {
                return match.name
            }
        }
        return nil
    }

    // MARK: Core Audio lookups

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private static func processObjects() -> [AudioObjectID] {
        var address = address(kAudioHardwarePropertyProcessObjectList)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    private static func uint32(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = address(selector)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    private static func pid(_ object: AudioObjectID) -> pid_t? {
        var value: pid_t = 0
        var size = UInt32(MemoryLayout<pid_t>.size)
        var address = address(kAudioProcessPropertyPID)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    private static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var address = address(selector)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }
}

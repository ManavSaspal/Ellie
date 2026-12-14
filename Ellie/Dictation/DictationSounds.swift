import AppKit

/// Short sounds so you know what Ellie is doing without looking: a click
/// when it starts listening, a softer one when it stops, and a "nuh-uh"
/// double knock when something goes wrong or a dictation is thrown away.
/// The files are in Resources/Sounds.
enum DictationSounds {
    enum Cue: String {
        case start = "dictation-start"
        case stop = "dictation-stop"
        case error = "dictation-error"
    }

    /// On unless turned off in Settings.
    static var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "dictationSounds") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "dictationSounds") }
    }

    /// Quiet enough not to be annoying, or to be picked up as speech.
    private static let volume: Float = 0.35
    private static var loaded: [Cue: NSSound] = [:]

    static func play(_ cue: Cue) {
        guard isEnabled, let sound = sound(for: cue) else { return }
        sound.stop()   // a quick start-stop shouldn't stack two plays of the same sound
        sound.volume = volume
        sound.play()
    }

    private static func sound(for cue: Cue) -> NSSound? {
        if let sound = loaded[cue] { return sound }
        let bundle = Bundle.main
        guard let url = bundle.url(forResource: cue.rawValue, withExtension: "wav")
                ?? bundle.url(forResource: cue.rawValue, withExtension: "wav", subdirectory: "Sounds"),
              let sound = NSSound(contentsOf: url, byReference: true) else { return nil }
        loaded[cue] = sound
        return sound
    }
}

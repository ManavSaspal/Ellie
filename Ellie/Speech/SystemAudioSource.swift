import AVFoundation
import CoreAudio
import Speech

/// Streams the sound your Mac plays (the other people on a call) into the
/// speech engine, using a Core Audio "process tap" (macOS 14.2 and later).
///
/// How it works, in Apple's recommended order:
///   1. Create a tap: a copy of the audio every app is playing, except Ellie.
///      It only copies; you still hear everything normally.
///   2. Wrap the tap in a private "aggregate device", a virtual audio device
///      only Ellie can see, so the tap can be read like a microphone.
///   3. Read chunks of sound from that device, convert them, and put them on
///      the conveyor belt to the speech engine.
/// Teardown happens in reverse.
///
/// Permission: macOS asks once for "System Audio Recording Only". That's
/// audio only. Ellie never sees your screen. Audio is never saved.
final class SystemAudioSource {
    enum Problem: LocalizedError {
        case step(String, OSStatus)
        case unsupportedFormat

        var errorDescription: String? {
            switch self {
            case .step(let step, let status): "Couldn't capture call audio (\(step), error \(status))."
            case .unsupportedFormat: "Couldn't read the call audio format."
            }
        }
    }

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var deviceID = AudioObjectID(kAudioObjectUnknown)
    private var ioProcID: AudioDeviceIOProcID?
    private var formatListener: AudioObjectPropertyListenerBlock?
    private let queue = DispatchQueue(label: "Ellie system audio", qos: .userInitiated)
    private var state: TapState?

    // Kept so the capture can be rebuilt when your speakers or headphones change.
    private var speechFormat: AVAudioFormat?
    private var output: AsyncStream<AnalyzerInput>.Continuation?
    private var outputDeviceListener: AudioObjectPropertyListenerBlock?
    private var pendingRestart: Task<Void, Never>?

    func start(format speechFormat: AVAudioFormat, into output: AsyncStream<AnalyzerInput>.Continuation) throws {
        self.speechFormat = speechFormat
        self.output = output
        do {
            try setUp(speechFormat: speechFormat, output: output)
        } catch {
            stop()
            throw error
        }
        watchOutputDevice()
    }

    func stop() {
        pendingRestart?.cancel()
        pendingRestart = nil
        if let outputDeviceListener {
            var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, outputDeviceListener)
        }
        outputDeviceListener = nil
        speechFormat = nil
        output = nil
        tearDown()
    }

    // MARK: Device changes

    /// The private device is built around the speakers or headphones in use
    /// when the meeting starts. If you switch (AirPods connect, headphones
    /// plugged in), that device goes quiet, so rebuild it around the new one.
    private func watchOutputDevice() {
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.scheduleRestart() }
            }
        }
        var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
        if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, listener) == noErr {
            outputDeviceListener = listener
        }
    }

    /// macOS can announce a switch several times in a row, so wait for it to
    /// settle, then rebuild once.
    private func scheduleRestart() {
        pendingRestart?.cancel()
        pendingRestart = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled, let self, let speechFormat = self.speechFormat, let output = self.output else { return }
            self.tearDown()
            for attempt in 1...5 {
                do {
                    try self.setUp(speechFormat: speechFormat, output: output)
                    return
                } catch {
                    self.tearDown()
                    try? await Task.sleep(for: .milliseconds(400 * attempt))
                }
            }
        }
    }

    /// Takes the tap and private device apart, in reverse order of setup.
    private func tearDown() {
        if let formatListener {
            var address = Self.address(kAudioTapPropertyFormat)
            AudioObjectRemovePropertyListenerBlock(tapID, &address, queue, formatListener)
        }
        formatListener = nil
        if deviceID != kAudioObjectUnknown {
            if let ioProcID {
                AudioDeviceStop(deviceID, ioProcID)
                AudioDeviceDestroyIOProcID(deviceID, ioProcID)
            }
            AudioHardwareDestroyAggregateDevice(deviceID)
        }
        ioProcID = nil
        deviceID = AudioObjectID(kAudioObjectUnknown)
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
        }
        tapID = AudioObjectID(kAudioObjectUnknown)
        state = nil
    }

    // MARK: Setup

    private func setUp(speechFormat: AVAudioFormat, output: AsyncStream<AnalyzerInput>.Continuation) throws {
        // 1. A tap on every app's audio except Ellie's own.
        let ellie = Self.audioProcessObject(for: getpid()).map { [$0] } ?? []
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: ellie)
        description.uuid = UUID()
        description.name = "Ellie meeting audio"
        description.isPrivate = true
        description.muteBehavior = .unmuted     // you keep hearing the call
        try check(AudioHardwareCreateProcessTap(description, &tapID), "create tap")

        guard let tapFormat = Self.tapFormat(tapID) else { throw Problem.unsupportedFormat }
        let state = TapState(speechFormat: speechFormat, output: output)
        state.update(sourceFormat: tapFormat)
        self.state = state

        // 2. A private virtual device holding the tap. The speakers or
        //    headphones you're using set its timing.
        guard let speakers = Self.defaultOutputDeviceUID() else { throw Problem.step("find speakers", 0) }
        let device: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Ellie meeting audio",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: speakers,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: speakers]],
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapDriftCompensationKey: true,
                kAudioSubTapUIDKey: description.uuid.uuidString,
            ]],
        ]
        try check(AudioHardwareCreateAggregateDevice(device as CFDictionary, &deviceID), "create device")

        // When the audio format changes mid-meeting (for example, AirPods
        // switch to a lower quality once their mic turns on), update the converter.
        let tap = tapID
        let listener: AudioObjectPropertyListenerBlock = { _, _ in
            if let format = SystemAudioSource.tapFormat(tap) { state.update(sourceFormat: format) }
        }
        var address = Self.address(kAudioTapPropertyFormat)
        if AudioObjectAddPropertyListenerBlock(tapID, &address, queue, listener) == noErr {
            formatListener = listener
        }

        // 3. Read audio chunks as they arrive.
        try check(AudioDeviceCreateIOProcIDWithBlock(&ioProcID, deviceID, queue, Self.makeReader(state)), "read audio")

        // Go. The first time, macOS shows the permission prompt.
        try check(AudioDeviceStart(deviceID, ioProcID), "start")
    }

    /// Runs on the audio queue for every chunk, outside the main thread.
    nonisolated private static func makeReader(_ state: TapState) -> AudioDeviceIOBlock {
        return { _, inputData, _, _, _ in
            state.receive(inputData)
        }
    }

    private func check(_ status: OSStatus, _ step: String) throws {
        guard status == noErr else { throw Problem.step(step, status) }
    }

    // MARK: Core Audio lookups

    nonisolated private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector,
                                   mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    /// The tap's current audio format.
    nonisolated private static func tapFormat(_ tap: AudioObjectID) -> AVAudioFormat? {
        var description = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var address = address(kAudioTapPropertyFormat)
        guard AudioObjectGetPropertyData(tap, &address, 0, nil, &size, &description) == noErr else { return nil }
        return AVAudioFormat(streamDescription: &description)
    }

    /// Core Audio's ID for a running app, so the tap can leave Ellie out.
    private static func audioProcessObject(for pid: pid_t) -> AudioObjectID? {
        var pid = pid
        var object = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = address(kAudioHardwarePropertyTranslatePIDToProcessObject)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
                                                UInt32(MemoryLayout<pid_t>.size), &pid, &size, &object)
        return status == noErr && object != kAudioObjectUnknown ? object : nil
    }

    /// The ID of the speakers or headphones sound is playing through.
    private static func defaultOutputDeviceUID() -> String? {
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = address(kAudioHardwarePropertyDefaultOutputDevice)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr,
              device != kAudioObjectUnknown else { return nil }

        var uid: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        address = Self.address(kAudioDevicePropertyDeviceUID)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &uid) == noErr, let uid else { return nil }
        return uid.takeRetainedValue() as String
    }
}

/// What the audio queue needs: the current format, a converter, and the
/// conveyor belt. Guarded by a lock because the format can change from a
/// different callback than the one reading audio.
nonisolated private final class TapState: @unchecked Sendable {
    private let lock = NSLock()
    private let speechFormat: AVAudioFormat
    private let output: AsyncStream<AnalyzerInput>.Continuation
    private var sourceFormat: AVAudioFormat?
    private var converter: AudioChunkConverter?

    init(speechFormat: AVAudioFormat, output: AsyncStream<AnalyzerInput>.Continuation) {
        self.speechFormat = speechFormat
        self.output = output
    }

    func update(sourceFormat format: AVAudioFormat) {
        lock.lock(); defer { lock.unlock() }
        guard format != sourceFormat else { return }
        sourceFormat = format
        converter = AudioChunkConverter(from: format, to: speechFormat)
    }

    func receive(_ data: UnsafePointer<AudioBufferList>) {
        lock.lock(); defer { lock.unlock() }
        guard let sourceFormat, let converter,
              let chunk = AVAudioPCMBuffer(pcmFormat: sourceFormat, bufferListNoCopy: data, deallocator: nil),
              chunk.frameLength > 0,
              let converted = converter.convert(chunk) else { return }
        output.yield(AnalyzerInput(buffer: converted))
    }
}

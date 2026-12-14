import Foundation

/// The Hinglish models Ellie offers. Measured on an M2 with 16 GB, warm,
/// greedy decoding, 5–7 s clips:
/// - Best (large-v3 q5_0): ~1.5 GB while loaded, ~3 s per clip, gets real
///   Hinglish right word for word.
/// - Lighter (medium q5_0): ~0.9 GB while loaded, ~1.5 s per clip, gets the
///   gist but misses a word or two per sentence.
struct WhisperModelTier: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let summary: String
    let fileName: String
    let downloadBytes: Int64
    /// Memory while it's loaded and working.
    let memoryBytes: Int64

    static let best = WhisperModelTier(
        id: "best", name: "Best", summary: "Most accurate with Hindi.",
        fileName: "ggml-large-v3-q5_0.bin", downloadBytes: 1_081_140_203, memoryBytes: 1_500_000_000)
    static let lighter = WhisperModelTier(
        id: "lighter", name: "Lighter", summary: "Smaller and quicker, but misses more Hindi words.",
        fileName: "ggml-medium-q5_0.bin", downloadBytes: 539_212_467, memoryBytes: 900_000_000)

    /// Best first.
    static let all = [best, lighter]

    static func named(_ id: String?) -> WhisperModelTier? { all.first { $0.id == id } }

    var remoteURL: URL { URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/\(fileName)")! }

    /// The download plus room to spare, so the disk isn't left full.
    var minimumFreeBytes: Int64 { downloadBytes + 1_000_000_000 }

    var downloadSize: String { Self.gigabytes(downloadBytes) }
    var memorySize: String { Self.gigabytes(memoryBytes) }

    /// "1.1 GB", "540 MB".
    static func gigabytes(_ bytes: Int64) -> String {
        bytes >= 1_000_000_000
            ? String(format: "%.1f GB", Double(bytes) / 1_000_000_000)
            : "\(Int((Double(bytes) / 1_000_000 / 10).rounded()) * 10) MB"
    }
}

/// What matters about this Mac for picking a model: memory and free disk.
struct MacProfile: Equatable, Sendable {
    var memoryBytes: UInt64
    /// Free space on the volume the model goes to. Nil if macOS wouldn't say.
    var freeDiskBytes: Int64?
    /// For the log only, like "Apple M2 (4 performance cores)".
    var chip: String = ""

    static let gb: UInt64 = 1 << 30

    static func current() -> MacProfile {
        let free = try? URL.applicationSupportDirectory
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage
        var chip = sysctlString("machdep.cpu.brand_string") ?? "Unknown chip"
        if let cores = sysctlInt("hw.perflevel0.physicalcpu") { chip += " (\(cores) performance cores)" }
        return MacProfile(memoryBytes: ProcessInfo.processInfo.physicalMemory, freeDiskBytes: free, chip: chip)
    }

    /// "16 GB".
    var memoryDescription: String { "\(Int((Double(memoryBytes) / Double(Self.gb)).rounded())) GB" }

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }

    private static func sysctlInt(_ name: String) -> Int? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return Int(value)
    }
}

/// Which model suits a Mac, by memory and free disk.
enum WhisperDeviceCheck {
    /// Best needs about 1.5 GB while you dictate. Fine with 16 GB; on 8 GB it
    /// squeezes everything else, so Lighter is the pick there.
    static let memoryForBest: UInt64 = 16 * MacProfile.gb

    /// Best on 16 GB or more, Lighter below. If that one doesn't fit the free
    /// disk (and isn't downloaded already) but Lighter does, Lighter.
    static func recommended(for mac: MacProfile, downloaded: WhisperModelTier? = nil) -> WhisperModelTier {
        let byMemory: WhisperModelTier = mac.memoryBytes >= memoryForBest - MacProfile.gb / 2 ? .best : .lighter
        if byMemory != downloaded, diskProblem(byMemory, on: mac) != nil, diskProblem(.lighter, on: mac) == nil { return .lighter }
        return byMemory
    }

    /// Why this model can't be downloaded here, or nil if it can.
    static func diskProblem(_ tier: WhisperModelTier, on mac: MacProfile) -> String? {
        guard let free = mac.freeDiskBytes, free < tier.minimumFreeBytes else { return nil }
        return "Needs \(WhisperModelTier.gigabytes(tier.minimumFreeBytes)) free, you have \(WhisperModelTier.gigabytes(max(0, free)))."
    }

    /// A plain heads-up about this model on this Mac, or nil if there's nothing to say.
    static func warning(_ tier: WhisperModelTier, on mac: MacProfile) -> String? {
        if let disk = diskProblem(tier, on: mac) { return disk }
        if tier == .best, mac.memoryBytes < memoryForBest - MacProfile.gb / 2 {
            return "Needs more memory than this Mac (\(mac.memoryDescription)) has to spare, so other apps may slow down while you dictate."
        }
        if tier == .lighter { return "Less accurate: misses more Hindi words." }
        return nil
    }
}

import Foundation
import Observation

/// Whisper's speech model for Hinglish: about 1 GB, downloaded once into
/// ~/Library/Application Support/Ellie/Models.
enum WhisperModel {
    static let remoteURL = URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-q5_0.bin")!
    static let sizeDescription = "1 GB"

    /// Free space needed to download it: the model plus some headroom.
    static let neededFreeSpace: Int64 = 2_100_000_000

    /// Best on Macs with 16 GB of memory or more: the model takes about
    /// 1–1.5 GB while you dictate (and is let go of a minute later).
    static var hasPlentyOfMemory: Bool {
        ProcessInfo.processInfo.physicalMemory >= 15_500_000_000   // "16 GB" Macs report a little under 16 GiB
    }

    /// This Mac's memory, for the note in Languages, like "8 GB".
    static var memoryDescription: String {
        "\(Int((Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824).rounded())) GB"
    }

    /// Why the download can't fit right now, if it can't.
    static func notEnoughSpace() -> String? {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        guard let free = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
                .volumeAvailableCapacityForImportantUsage, free < neededFreeSpace else { return nil }
        let gb = { (bytes: Int64) in String(format: "%.1f GB", Double(bytes) / 1_000_000_000) }
        return "Needs \(gb(neededFreeSpace)) free, this Mac has \(gb(free)). Free up some space and try again."
    }

    static var folder: URL {
        URL.applicationSupportDirectory.appendingPathComponent("Ellie/Models", isDirectory: true)
    }
    static var file: URL { folder.appendingPathComponent("ggml-large-v3-q5_0.bin") }

    static var isDownloaded: Bool { FileManager.default.fileExists(atPath: file.path) }

    static func remove() throws {
        if isDownloaded { try FileManager.default.removeItem(at: file) }
    }

    enum Problem: LocalizedError {
        case server(Int), incomplete, notAModel

        var errorDescription: String? {
            switch self {
            case .server(let status): "The download server said no (error \(status)). Try again later."
            case .incomplete: "The download stopped partway. Try again."
            case .notAModel: "What downloaded wasn't a speech model. Try again."
            }
        }
    }

    /// Downloads `url` to a temporary file and, only once it's complete and
    /// checks out, moves it to `destination`. A half-finished download never
    /// ends up where Ellie looks for the model. `progress` gets 0...1.
    static func download(from url: URL = remoteURL, to destination: URL = file,
                         progress: @escaping (Double) -> Void) async throws {
        let watcher = DownloadWatcher()
        let reporter = Task {
            while !Task.isCancelled {
                progress(watcher.fraction)
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
        defer { reporter.cancel() }

        // URLSession saves it to a temporary file while it downloads.
        let (temporary, response) = try await URLSession.shared.download(from: url, delegate: watcher)
        defer { try? FileManager.default.removeItem(at: temporary) }

        if let http = response as? HTTPURLResponse, http.statusCode != 200 { throw Problem.server(http.statusCode) }
        let size = (try? FileManager.default.attributesOfItem(atPath: temporary.path)[.size] as? Int64) ?? 0
        if response.expectedContentLength > 0, size != response.expectedContentLength { throw Problem.incomplete }
        // Every whisper.cpp model starts with the bytes "lmgg" (ggml, backwards).
        let handle = try FileHandle(forReadingFrom: temporary)
        let magic = try handle.read(upToCount: 4)
        try? handle.close()
        guard magic == Data("lmgg".utf8) else { throw Problem.notAModel }

        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: temporary, to: destination)
        progress(1)
    }
}

/// Keeps hold of the download task so its progress can be read.
nonisolated private final class DownloadWatcher: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var task: URLSessionTask?

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        lock.withLock { self.task = task }
    }

    var fraction: Double {
        lock.withLock {
            guard let task, task.countOfBytesExpectedToReceive > 0 else { return 0 }
            return min(1, Double(task.countOfBytesReceived) / Double(task.countOfBytesExpectedToReceive))
        }
    }
}

/// The Languages choice and the Hinglish model download, shared by setup and
/// Settings so the download keeps going (with the same progress) wherever you are.
@Observable
final class HinglishSetup {
    static let shared = HinglishSetup()

    enum Download: Equatable {
        case notDownloaded
        case downloading(Double)
        case ready
        case failed(String)
    }

    /// Hinglish chosen in Languages. English is always on.
    private(set) var isOn = Hinglish.isOn {
        didSet { Hinglish.isOn = isOn }
    }
    private(set) var download: Download = WhisperModel.isDownloaded ? .ready : .notDownloaded
    @ObservationIgnored private var task: Task<Void, Never>?

    var isDownloading: Bool {
        if case .downloading = download { return true }
        return false
    }

    /// Hinglish on: downloads the model if it isn't here yet. Until it is,
    /// dictation carries on in English.
    func turnOn() {
        isOn = true
        startDownload()
        WhisperServer.shared.warmUp()
    }

    /// Back to English only. The model stays, so switching back is instant;
    /// Remove frees the space.
    func turnOff() {
        isOn = false
        if isDownloading { cancelDownload() }
        WhisperServer.shared.stop()
    }

    func startDownload() {
        guard !isDownloading, !WhisperModel.isDownloaded else {
            if WhisperModel.isDownloaded { download = .ready }
            return
        }
        // Stop before starting, rather than failing halfway through.
        if let problem = WhisperModel.notEnoughSpace() {
            download = .failed(problem)
            return
        }
        download = .downloading(0)
        dictationLog.info("hinglish: model download started")
        task = Task {
            do {
                try await WhisperModel.download { [weak self] fraction in
                    if case .downloading = self?.download { self?.download = .downloading(fraction) }
                }
                download = .ready
                dictationLog.info("hinglish: model downloaded")
                WhisperServer.shared.warmUp()
            } catch {
                if Task.isCancelled || (error as? URLError)?.code == .cancelled {
                    download = .notDownloaded
                } else {
                    dictationLog.error("hinglish: model download failed: \(error.localizedDescription, privacy: .public)")
                    download = .failed(error.localizedDescription)
                }
            }
        }
    }

    func cancelDownload() {
        task?.cancel()
        task = nil
        download = .notDownloaded
    }

    /// Deletes the model to free up the space, and goes back to English only.
    func remove() {
        turnOff()
        try? WhisperModel.remove()
        download = WhisperModel.isDownloaded ? .ready : .notDownloaded
    }
}

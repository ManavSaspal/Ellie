import Foundation
import Observation

/// Whisper's speech model for Hinglish, one of `WhisperModelTier.all`,
/// downloaded once into ~/Library/Application Support/Ellie/Models.
enum WhisperModel {
    static var folder: URL {
        URL.applicationSupportDirectory.appendingPathComponent("Ellie/Models", isDirectory: true)
    }

    static func file(for tier: WhisperModelTier) -> URL { folder.appendingPathComponent(tier.fileName) }
    static func isDownloaded(_ tier: WhisperModelTier) -> Bool { FileManager.default.fileExists(atPath: file(for: tier).path) }

    /// The model Hinglish uses: the one you picked, else whichever is already
    /// here (Best first, so anyone who has large-v3 keeps it), else the one
    /// recommended for this Mac.
    static var selected: WhisperModelTier {
        get {
            if let saved = WhisperModelTier.named(UserDefaults.standard.string(forKey: selectedKey)) { return saved }
            return WhisperModelTier.all.first(where: isDownloaded) ?? WhisperDeviceCheck.recommended(for: .current())
        }
        set { UserDefaults.standard.set(newValue.id, forKey: selectedKey) }
    }
    private static let selectedKey = "hinglishModel"

    static var file: URL { file(for: selected) }
    static var isDownloaded: Bool { isDownloaded(selected) }

    /// Deletes every Hinglish model, except `keeping`.
    static func remove(keeping: WhisperModelTier? = nil) throws {
        for tier in WhisperModelTier.all where tier != keeping && isDownloaded(tier) {
            try FileManager.default.removeItem(at: file(for: tier))
        }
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
    static func download(from url: URL, to destination: URL,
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
    /// The model Hinglish uses (or will, once it's downloaded).
    private(set) var model = WhisperModel.selected
    /// The model being downloaded: `model`, or the one you're switching to.
    /// While switching, the old one keeps working until the new one is here.
    private(set) var downloading: WhisperModelTier?
    /// The last model a download was tried for, so Try again retries that one.
    @ObservationIgnored private var lastAttempt: WhisperModelTier?
    /// This Mac's memory and free disk, for the recommendation.
    private(set) var mac = MacProfile.current()
    private(set) var download: Download = WhisperModel.isDownloaded ? .ready : .notDownloaded
    @ObservationIgnored private var task: Task<Void, Never>?

    private init() {
        dictationLog.info("hinglish: \(self.mac.chip, privacy: .public), \(self.mac.memoryDescription, privacy: .public) memory, model \(self.model.id, privacy: .public)")
    }

    var recommended: WhisperModelTier {
        WhisperDeviceCheck.recommended(for: mac, downloaded: WhisperModel.isDownloaded(model) ? model : nil)
    }

    var isDownloading: Bool {
        if case .downloading = download { return true }
        return false
    }

    /// Reads free disk again (it changes while Ellie is open).
    func refreshMac() {
        mac = MacProfile.current()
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

    /// Downloads `tier` (the current model unless you're switching). When a
    /// switch finishes, the old model is deleted.
    func startDownload(_ tier: WhisperModelTier? = nil) {
        let tier = tier ?? model
        guard !isDownloading else { return }
        lastAttempt = tier
        if WhisperModel.isDownloaded(tier) {
            use(tier)
            return
        }
        refreshMac()
        if let problem = WhisperDeviceCheck.diskProblem(tier, on: mac) {
            download = .failed(problem)
            return
        }
        downloading = tier
        download = .downloading(0)
        dictationLog.info("hinglish: \(tier.id, privacy: .public) model download started")
        task = Task {
            do {
                try await WhisperModel.download(from: tier.remoteURL, to: WhisperModel.file(for: tier)) { [weak self] fraction in
                    if case .downloading = self?.download { self?.download = .downloading(fraction) }
                }
                // Cancelled (or you picked another) right as it finished: leave it.
                guard !Task.isCancelled else { return }
                dictationLog.info("hinglish: \(tier.id, privacy: .public) model downloaded")
                downloading = nil
                use(tier)
            } catch {
                // cancelDownload() already tidied up.
                guard !Task.isCancelled, (error as? URLError)?.code != .cancelled else { return }
                downloading = nil
                dictationLog.error("hinglish: model download failed: \(error.localizedDescription, privacy: .public)")
                download = .failed(error.localizedDescription)
            }
        }
    }

    /// After a failed download: tries the same model again.
    func retry() {
        isOn = true
        startDownload(lastAttempt)
    }

    /// From "Choose another": switches to `tier`, downloading it first if needed.
    func choose(_ tier: WhisperModelTier) {
        guard tier != downloading else { return }
        if isDownloading { cancelDownload() }
        if WhisperModel.isDownloaded(model) {
            startDownload(tier)   // the current one keeps working meanwhile
        } else {
            model = tier
            WhisperModel.selected = tier
            startDownload()
        }
    }

    /// `tier` is downloaded: Hinglish uses it from now on, and any other model goes.
    private func use(_ tier: WhisperModelTier) {
        let switched = tier != model
        model = tier
        WhisperModel.selected = tier
        try? WhisperModel.remove(keeping: tier)
        download = .ready
        if switched { WhisperServer.shared.stop() }
        WhisperServer.shared.warmUp()
    }

    func cancelDownload() {
        task?.cancel()
        task = nil
        downloading = nil
        download = WhisperModel.isDownloaded(model) ? .ready : .notDownloaded
    }

    /// Deletes the model to free up the space, and goes back to English only.
    func remove() {
        turnOff()
        try? WhisperModel.remove()
        download = WhisperModel.isDownloaded ? .ready : .notDownloaded
    }
}

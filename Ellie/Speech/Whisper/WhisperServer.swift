import AppKit
import Darwin
import Foundation

/// Keeps Whisper's model loaded between Hinglish dictations, so each one only
/// waits for the transcription, not for the model to load first.
///
/// It's whisper.cpp's own `whisper-server`, run as a helper process like
/// whisper-cli. It listens on 127.0.0.1 only (this Mac, never the network), on
/// a free port and a random path. The audio goes in the request itself and
/// stays in memory: nothing is written to disk, nothing leaves the Mac.
///
/// It starts when Hinglish is ready (at launch, or when the model finishes
/// downloading) and stops when Hinglish is turned off, when Ellie quits, or
/// after a minute without a dictation, to give the memory back. The next
/// Hinglish dictation starts it again. If it isn't there when needed,
/// `WhisperCLI` runs whisper-cli once instead, so no dictation is lost.
final class WhisperServer {
    static let shared = WhisperServer()

    /// The model file: the one given, else Hinglish's current model.
    var model: URL { fixedModel ?? WhisperModel.file }
    private let fixedModel: URL?
    let executable: URL?
    let idleTimeout: Duration

    private var process: Process?
    private var baseURL: URL?
    /// True once the model is loaded and it answers; false if it couldn't start.
    private var starting: Task<Bool, Never>?
    private var unloadTimer: Task<Void, Never>?
    private var inFlight = 0

    init(model: URL? = nil, executable: URL? = WhisperServer.findExecutable(),
         idleTimeout: Duration = .seconds(60)) {
        self.fixedModel = model
        self.executable = executable
        self.idleTimeout = idleTimeout
    }

    /// Only Ellie's own copy (scripts/build-whisper.sh). Without it, whisper-cli does the work.
    static func findExecutable() -> URL? {
        [Bundle.main.url(forResource: "whisper-server", withExtension: nil, subdirectory: "Whisper"),
         Bundle.main.url(forResource: "whisper-server", withExtension: nil)]
            .compactMap { $0 }
            .first(where: { FileManager.default.isExecutableFile(atPath: $0.path) })
    }

    var isRunning: Bool { process?.isRunning == true }

    /// At launch: loads the model if Hinglish is ready, and stops the server when Ellie quits.
    static func appDidLaunch() {
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
                                               object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { shared.stop() }
        }
        shared.warmUp()
    }

    /// Starts it if Hinglish is ready and it isn't running yet.
    func warmUp() {
        guard Hinglish.isReady else { return }
        start()
    }

    /// Starts the server, or returns the start already under way.
    @discardableResult
    func start() -> Task<Bool, Never> {
        if let starting, isRunning { return starting }
        stop()
        Self.stopLeftover()
        guard let executable, FileManager.default.fileExists(atPath: model.path),
              let port = Self.freePort() else { return Task { false } }

        // A random path, so other programs on this Mac can't stumble onto it.
        let base = URL(string: "http://127.0.0.1:\(port)/\(UUID().uuidString)")!
        let process = Process()
        process.executableURL = executable
        process.arguments = ["-m", model.path, "--host", "127.0.0.1", "--port", String(port),
                             "--request-path", base.path,
                             "--public", "/nonexistent",   // serve no files
                             "-l", "hi", "-t", String(WhisperCLI.threads), "-bs", "1", "-bo", "1",
                             "--prompt", WhisperCLI.prompt]
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        // It prints what it transcribes, so its output goes nowhere.
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            dictationLog.error("whisper server: couldn't start: \(error.localizedDescription, privacy: .public)")
            return Task { false }
        }
        UserDefaults.standard.set(Int(process.processIdentifier), forKey: Self.pidKey)
        self.process = process
        baseURL = base
        let clock = ContinuousClock()
        let started = clock.now
        dictationLog.info("whisper server: loading the model")
        let task = Task {
            let ready = await Self.waitUntilReady(base, process: process, timeout: .seconds(30))
            if ready {
                dictationLog.info("whisper server: ready in \(clock.now - started, privacy: .public)")
            } else {
                dictationLog.error("whisper server: didn't start")
            }
            return ready
        }
        starting = task
        scheduleUnload()
        return task
    }

    /// Stops it and frees the memory. A dictation it was working on falls back to whisper-cli.
    func stop() {
        unloadTimer?.cancel()
        unloadTimer = nil
        starting = nil
        baseURL = nil
        guard let process else { return }
        self.process = nil
        if process.isRunning { process.terminate() }
        UserDefaults.standard.removeObject(forKey: Self.pidKey)
        dictationLog.info("whisper server: stopped")
    }

    /// Transcribes a WAV file's bytes with the language and prompt it was
    /// started with. Starts the server first if needed. Nil if it couldn't,
    /// so the caller can use whisper-cli instead.
    func transcribe(wav: Data) async -> String? {
        inFlight += 1
        unloadTimer?.cancel()
        defer {
            inFlight -= 1
            scheduleUnload()
        }
        guard await start().value, let baseURL else { return nil }

        var request = URLRequest(url: baseURL.appendingPathComponent("inference"), timeoutInterval: 180)
        request.httpMethod = "POST"
        let boundary = "ellie-\(UUID().uuidString)"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.form(boundary: boundary, wav: wav, fields: [
            "language": "hi", "prompt": WhisperCLI.prompt, "no_timestamps": "true",
            "beam_size": "1", "best_of": "1", "response_format": "json",
        ])
        do {
            let (data, response) = try await Self.session.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw URLError(.badServerResponse)
            }
            return try JSONDecoder().decode(Reply.self, from: data).text
        } catch {
            // Something's wrong with it; start fresh next time.
            dictationLog.error("whisper server: request failed: \(error.localizedDescription, privacy: .public)")
            stop()
            return nil
        }
    }

    private struct Reply: Decodable { let text: String }

    /// No proxies, no cache, no cookies: straight to 127.0.0.1.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.connectionProxyDictionary = [:]
        configuration.timeoutIntervalForResource = 180
        return URLSession(configuration: configuration)
    }()

    private func scheduleUnload() {
        unloadTimer?.cancel()
        guard inFlight == 0, process != nil else { return }
        let timeout = idleTimeout
        unloadTimer = Task { [weak self] in
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled, let self, self.inFlight == 0 else { return }
            dictationLog.info("whisper server: unloading after no dictation for a while")
            self.stop()
        }
    }

    private static func waitUntilReady(_ base: URL, process: Process, timeout: Duration) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        var request = URLRequest(url: base.appendingPathComponent("health"), timeoutInterval: 2)
        request.httpMethod = "GET"
        while ContinuousClock.now < deadline, process.isRunning, !Task.isCancelled {
            // It only starts listening once the model is loaded.
            if let (_, response) = try? await session.data(for: request),
               (response as? HTTPURLResponse)?.statusCode == 200 {
                return true
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }

    private static func form(boundary: String, wav: Data, fields: [String: String]) -> Data {
        var body = Data()
        func add(_ string: String) { body.append(Data(string.utf8)) }
        for (name, value) in fields.sorted(by: { $0.key < $1.key }) {
            add("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n")
        }
        add("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"dictation.wav\"\r\n")
        add("Content-Type: audio/wav\r\n\r\n")
        body.append(wav)
        add("\r\n--\(boundary)--\r\n")
        return body
    }

    /// A port nothing else is using on 127.0.0.1, from the system.
    private static func freePort() -> UInt16? {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let ok = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, length) == 0 && getsockname(fd, $0, &length) == 0
            }
        }
        return ok ? UInt16(bigEndian: address.sin_port) : nil
    }

    private static let pidKey = "whisperServerPID"
    private static var checkedForLeftover = false

    /// If Ellie crashed last time, its server may still be holding the model.
    /// Stops it, but only if that process really is a whisper-server.
    private static func stopLeftover() {
        guard !checkedForLeftover else { return }
        checkedForLeftover = true
        let pid = pid_t(UserDefaults.standard.integer(forKey: pidKey))
        UserDefaults.standard.removeObject(forKey: pidKey)
        guard pid > 0 else { return }
        var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &path, UInt32(path.count)) > 0,
              URL(fileURLWithPath: String(cString: path)).lastPathComponent == "whisper-server" else { return }
        kill(pid, SIGTERM)
        dictationLog.info("whisper server: stopped one left over from last time")
    }
}

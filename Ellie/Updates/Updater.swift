import AppKit
import Foundation
import Security

/// Checks GitHub for a newer Ellie and installs it, doing in-app what
/// scripts/get-ellie.sh does: download, check the signature, swap the app, reopen.
///
/// How Ellie knows its own age: scripts/package.sh stamps the build number
/// (CFBundleVersion) with the build time, like 20261214.2229, and
/// scripts/release.sh tags the release with the same time, v0.1-20261214-2229.
@Observable
final class Updater {
    static let shared = Updater()

    struct Release: Equatable {
        let tag: String
        let stamp: Int?
        let download: URL
    }

    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case available(Release)
        case installing
        case failed(String)
    }

    private(set) var state: State = .idle

    /// Set by the app: a reason not to quit right now (a meeting is recording), or nil.
    @ObservationIgnored var reasonToWait: () -> String? = { nil }

    var availableRelease: Release? {
        if case .available(let release) = state { release } else { nil }
    }

    private static let repo = "SaathvikaJali/Ellie"
    private static let lastCheckKey = "lastUpdateCheck"

    // MARK: - Checking

    /// Asks GitHub for the latest release. With `showAlert`, the answer pops up
    /// in a small window (used from the menu bar, where nothing else would show it).
    func check(showAlert: Bool = false) async {
        guard state != .checking, state != .installing else { return }
        state = .checking
        do {
            let release = try await Self.latestRelease()
            UserDefaults.standard.set(Date(), forKey: Self.lastCheckKey)
            state = Self.isNewer(release) ? .available(release) : .upToDate
        } catch {
            state = .failed("Couldn't check for updates: \(error.localizedDescription)")
        }
        if showAlert { presentAlert() }
    }

    /// Checks quietly about once a day while Ellie runs. A found update shows
    /// in the menu bar menu and in Settings, nothing pops up.
    func startDailyChecks() {
        #if DEBUG
        return   // builds from Xcode have no stamp, so they'd always look out of date
        #else
        Task {
            while true {
                let last = UserDefaults.standard.object(forKey: Self.lastCheckKey) as? Date ?? .distantPast
                if Date().timeIntervalSince(last) > 24 * 60 * 60, state == .idle || state == .upToDate {
                    await check()
                    if case .failed = state { state = .idle }   // try again later, no fuss
                }
                try? await Task.sleep(for: .seconds(6 * 60 * 60))
            }
        }
        #endif
    }

    /// The build time of the running Ellie as a number like 202612142229,
    /// or nil for builds that weren't made by package.sh.
    static var installedStamp: Int? {
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        let parts = build.split(separator: ".")
        guard parts.count == 2, parts[0].count == 8, parts[1].count == 4 else { return nil }
        return Int(parts.joined())
    }

    /// The installed build in words, like "Dec 14, 2026", for Settings.
    static var installedDescription: String? {
        guard let stamp = installedStamp else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMddHHmm"
        guard let date = formatter.date(from: String(stamp)) else { return nil }
        return date.formatted(date: .abbreviated, time: .omitted)
    }

    private static func isNewer(_ release: Release) -> Bool {
        guard let theirs = release.stamp else { return false }
        guard let ours = installedStamp else { return true }   // an older or hand-made build
        return theirs > ours
    }

    private static func latestRelease() async throws -> Release {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Ellie", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.noRelease }

        struct Payload: Decodable {
            struct Asset: Decodable {
                let name: String
                let browser_download_url: URL
            }
            let tag_name: String
            let assets: [Asset]
        }
        let payload = try JSONDecoder().decode(Payload.self, from: data)
        guard let zip = payload.assets.first(where: { $0.name == "Ellie.zip" }) else { throw UpdateError.noDownload }
        return Release(tag: payload.tag_name, stamp: stamp(fromTag: payload.tag_name), download: zip.browser_download_url)
    }

    /// v0.1-20261214-2229 → 202612142229
    static func stamp(fromTag tag: String) -> Int? {
        let parts = tag.split(separator: "-")
        guard parts.count >= 2 else { return nil }
        let day = parts[parts.count - 2], time = parts[parts.count - 1]
        guard day.count == 8, time.count == 4 else { return nil }
        return Int(day + time)
    }

    // MARK: - Installing

    /// Downloads the release, checks it's signed by the same developer as this
    /// copy of Ellie, then quits and lets a tiny helper swap the app and reopen it.
    func install(_ release: Release, showAlert: Bool = false) async {
        guard state != .installing else { return }
        if let reason = reasonToWait() {
            state = .failed(reason)
            if showAlert { presentAlert() }
            return
        }
        state = .installing
        do {
            let current = Bundle.main.bundleURL
            let folder = current.deletingLastPathComponent()
            guard FileManager.default.isWritableFile(atPath: folder.path) else {
                throw UpdateError.cantWrite(folder.path)
            }

            let work = FileManager.default.temporaryDirectory.appending(path: "Ellie-update-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)

            let (downloaded, response) = try await URLSession.shared.download(from: release.download)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.downloadFailed }
            let zip = work.appending(path: "Ellie.zip")
            try FileManager.default.moveItem(at: downloaded, to: zip)

            let unzipped = work.appending(path: "unzipped")
            try await Self.run("/usr/bin/ditto", ["-x", "-k", zip.path, unzipped.path])
            guard let newApp = Self.findApp(in: unzipped) else { throw UpdateError.noApp }
            try Self.checkSignature(of: newApp)

            // Put the new copy next to the old one now, so the swap after quitting is two quick renames.
            let staged = folder.appending(path: ".Ellie-update.app")
            try? FileManager.default.removeItem(at: staged)
            try await Self.run("/usr/bin/ditto", [newApp.path, staged.path])
            try? await Self.run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", staged.path])

            try Self.swapAfterQuit(staged: staged, into: current, cleanup: work)
            NSApplication.shared.terminate(nil)
        } catch {
            state = .failed("Couldn't update: \(error.localizedDescription)")
            if showAlert { presentAlert() }
        }
    }

    private static func findApp(in folder: URL) -> URL? {
        let found = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }
            .first { $0.lastPathComponent == "Ellie.app" }
        return found
    }

    /// Same as `codesign --verify --deep --strict`, plus: if this Ellie is
    /// signed by a developer team, the new one must be signed by that team too.
    private static func checkSignature(of app: URL) throws {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else {
            throw UpdateError.badSignature
        }
        var requirement: SecRequirement?
        if let team = runningTeamID {
            let text = "anchor apple generic and certificate leaf[subject.OU] = \"\(team)\""
            guard SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess else {
                throw UpdateError.badSignature
            }
        }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        guard SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess else {
            throw UpdateError.badSignature
        }
    }

    private static var runningTeamID: String? {
        var me: SecCode?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me else { return nil }
        var staticMe: SecStaticCode?
        guard SecCodeCopyStaticCode(me, [], &staticMe) == errSecSuccess, let staticMe else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(staticMe, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let info = info as? [String: Any] else { return nil }
        return info[kSecCodeInfoTeamIdentifier as String] as? String
    }

    /// Starts a small shell helper that waits for Ellie to quit, moves the new
    /// app into place (putting the old one back if anything goes wrong), and opens it.
    private static func swapAfterQuit(staged: URL, into current: URL, cleanup: URL) throws {
        let old = current.deletingLastPathComponent().appending(path: ".Ellie-old.app")
        let script = """
        while kill -0 "$1" 2>/dev/null; do sleep 0.2; done
        rm -rf "$4"
        if mv "$3" "$4" && mv "$2" "$3"; then rm -rf "$4"; else [ -e "$3" ] || mv "$4" "$3"; fi
        rm -rf "$2" "$5"
        open "$3"
        """
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        helper.arguments = ["-c", script, "ellie-update",
                            String(ProcessInfo.processInfo.processIdentifier),
                            staged.path, current.path, old.path, cleanup.path]
        try helper.run()
    }

    private nonisolated static func run(_ tool: String, _ arguments: [String]) async throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let status: Int32 = try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do { try process.run() } catch { continuation.resume(throwing: error) }
        }
        guard status == 0 else { throw UpdateError.toolFailed((tool as NSString).lastPathComponent) }
    }

    // MARK: - Alerts

    private func presentAlert() {
        let alert = NSAlert()
        switch state {
        case .available(let release):
            alert.messageText = "A new Ellie is ready"
            alert.informativeText = "Ellie will quit, update and open again. It takes a few seconds.\n(\(release.tag))"
            alert.addButton(withTitle: "Update Now")
            alert.addButton(withTitle: "Later")
        case .upToDate:
            alert.messageText = "You're up to date"
            alert.informativeText = "This is the latest Ellie."
        case .failed(let message):
            alert.messageText = "Ellie couldn't update"
            alert.informativeText = message
        default:
            return
        }
        NSApp.activate()
        let answer = alert.runModal()
        if answer == .alertFirstButtonReturn, case .available(let release) = state {
            Task { await install(release, showAlert: true) }
        }
    }
}

enum UpdateError: LocalizedError {
    case noRelease, noDownload, downloadFailed, noApp, badSignature
    case cantWrite(String)
    case toolFailed(String)

    var errorDescription: String? {
        switch self {
        case .noRelease: "GitHub didn't return a release."
        case .noDownload: "The latest release has no Ellie.zip."
        case .downloadFailed: "The download didn't finish."
        case .noApp: "The download didn't contain Ellie.app."
        case .badSignature: "The new Ellie's signature didn't check out, so it wasn't installed."
        case .cantWrite(let path): "Ellie can't write to \(path). Update with the Terminal line instead."
        case .toolFailed(let tool): "\(tool) failed."
        }
    }
}

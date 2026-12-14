import Foundation

/// Runs prompts through the user's own Claude Code install (`claude -p`), so
/// it uses the Claude plan they already pay for. No API keys, no servers.
///
/// What gets sent: only the instructions and the text passed in. Claude Code
/// runs in an empty temporary folder with every tool and plugin switched off,
/// so it can't read your files or do anything except reply with text.
struct ClaudeCodeProvider: AIProvider {
    let name = "Claude Code"

    /// A small, fast model. Cleanup is an easy job, and speed matters most here.
    var model = "haiku"

    func complete(instructions: String, text: String, timeout: Duration) async throws -> String {
        // With no connection Claude Code retries for a long time. Don't wait for it.
        guard Connectivity.isOnline else { throw AIProviderError.offline }
        guard let claude = Self.findExecutable() else { throw AIProviderError.notInstalled(name) }

        let arguments = [
            "-p",                               // print mode: answer once, then exit
            "--model", model,
            "--system-prompt", instructions,
            "--output-format", "text",
            "--tools", "",                      // no tools: it can't read files or run commands
            "--strict-mcp-config",              // skip any MCP servers the user has set up
            "--disable-slash-commands",         // skip skills and commands
            "--no-session-persistence",         // don't save this as a session
        ]
        let result = try await ProcessRunner.run(
            claude,
            arguments: arguments,
            input: text,
            workingDirectory: FileManager.default.temporaryDirectory,
            timeout: timeout
        )
        guard result.exitCode == 0 else {
            let detail = result.error.isEmpty ? result.output : result.error
            if detail.localizedCaseInsensitiveContains("not logged in") {
                throw AIProviderError.failed("Claude Code isn't logged in. Open Terminal, run claude, then type /login.")
            }
            throw AIProviderError.failed(detail.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return result.output.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Apps opened from Finder don't get the same PATH as Terminal, so a plain
    /// `claude` wouldn't be found. Check the usual install locations first,
    /// then ask a login shell as a last resort.
    static func findExecutable() -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [
            "\(home)/.local/bin/claude",        // the official installer
            "\(home)/.claude/local/claude",     // older local installs
            "/opt/homebrew/bin/claude",         // Homebrew on Apple Silicon
            "/usr/local/bin/claude",            // npm global or Homebrew on Intel
        ]
        if let path = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            return URL(fileURLWithPath: path)
        }
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/zsh")
        shell.arguments = ["-lc", "command -v claude"]
        let pipe = Pipe()
        shell.standardOutput = pipe
        shell.standardError = FileHandle.nullDevice
        guard (try? shell.run()) != nil else { return nil }
        shell.waitUntilExit()
        let path = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return FileManager.default.isExecutableFile(atPath: path) ? URL(fileURLWithPath: path) : nil
    }
}

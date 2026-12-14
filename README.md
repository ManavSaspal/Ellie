# Ellie 🐘

An elephant never forgets.

Ellie is a native macOS menu bar app that does two jobs:

1. **Dictation.** Hold the right Option key, speak, let go, and clean text is typed wherever your cursor is. Or double-tap it to keep listening hands-free, and tap once more to stop. The key can be right Option, right Command or Fn, in Settings.
2. **Meeting notes.** Records your mic and the other side of a call (no bot joins), shows a live transcript next to your own rough notes, and turns both into structured notes when the meeting ends.

Everything stays on your Mac. Speech is transcribed on-device, and the AI step runs through your own Claude Code login. No accounts, no servers, no telemetry.

## Install

Paste this into Terminal:

```bash
curl -fsSL https://raw.githubusercontent.com/SaathvikaJali/Ellie/main/scripts/get-ellie.sh | bash
```

That's it. Ellie opens and a short setup walks you through permissions. To update, choose Check for Updates… in Ellie's menu (or run the same line again).

Or ask Claude Code: **"Install Ellie from github.com/SaathvikaJali/Ellie"**. The section below tells it exactly what to do.

You need:
- A Mac with Apple Silicon (M1 or newer) on macOS 26 or later.
- [Claude Code](https://claude.com/claude-code) installed and logged in, for AI cleanup and meeting notes. Dictation works without it.

## Instructions for Claude Code

If a user asks you to install Ellie, follow these steps in order. You don't need to clone this repository or build anything.

1. **Check the Mac.** Run `uname -m` (must print `arm64`) and `sw_vers -productVersion` (major version must be 26 or higher). If either fails, stop and tell the user Ellie can't run on this Mac.
2. **Install Ellie.** Run:
   ```bash
   curl -fsSL https://raw.githubusercontent.com/SaathvikaJali/Ellie/main/scripts/get-ellie.sh | bash
   ```
   It downloads the latest release, verifies the code signature, quits any running Ellie, installs to `/Applications/Ellie.app`, and opens it. It never uses sudo. If macOS shows a prompt saying Terminal wants to modify apps, tell the user to click Allow.
3. **Verify.** `pgrep -x Ellie` should print a process id, and `codesign --verify --deep --strict /Applications/Ellie.app` should print nothing.
4. **Check Claude Code login.** Run `claude auth status`. If it isn't logged in, tell the user to run `claude` and log in. Ellie runs `claude -p` with their own account for cleanup and notes.
5. **Hand over to the user.** Permissions can only be granted by the user clicking, so tell them:
   - Ellie's setup window is open (if not: click the elephant face in the menu bar, then Settings, then **Run setup**).
   - Grant **Microphone**, **Accessibility** (so Ellie can type into other apps) and **System Audio Recording** (for the other side of calls). Each button in setup opens the right page in System Settings.
   - Then try it: hold the right Option key, say something, let go.

To update later, choose Check for Updates… in Ellie's menu, or run step 2 again. Permissions and notes are kept.

To uninstall: `pkill -x Ellie; rm -rf /Applications/Ellie.app`. Notes stay in `~/Documents/Ellie Meetings` until the user deletes that folder.

## Troubleshooting

- **Dictation types nothing:** System Settings, Privacy & Security, Accessibility. Turn Ellie off and on, then quit and reopen Ellie.
- **Meeting notes only have my side:** System Settings, Privacy & Security, Screen & System Audio Recording. Make sure Ellie is allowed.
- **AI cleanup or notes fail:** run `claude auth status` in Terminal and log in if needed.

## Where your stuff lives

- Meeting notes, transcripts, the notes template and your dictionary: `~/Documents/Ellie Meetings/`, as plain Markdown files.
- Dictation history: `~/Library/Application Support/Ellie/`. You can turn it off or clear it in Settings.

## For developers

Requires Xcode 26.

- **Run from Xcode:** open `Ellie.xcodeproj`, press Cmd+R. Quit the installed Ellie first, or both will react to the dictation key and your words get typed twice.
- **Install your own build:** `./scripts/install.sh` builds Release and puts it in `/Applications`.
- **Hinglish:** its speech engine (whisper.cpp) is built once by `scripts/build-whisper.sh`, which `install.sh` and `package.sh` run for you. It needs `brew install cmake`; without it the build still works, just without Hinglish.
- **Make a zip to send by hand:** `./scripts/package.sh` makes `build/share/Ellie-<version>-<date>.zip` with the plain-language guide ([INSTALL.md](INSTALL.md)) inside.
- **Publish an update:** commit, then `./scripts/release.sh`. It pushes `main` and creates a GitHub release with `Ellie.zip`, which is what the install line downloads.

Ellie is signed with a free Apple Personal Team, not notarized. The install script downloads with curl, which doesn't mark files as quarantined, so macOS doesn't block the first launch.

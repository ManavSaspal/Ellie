How to install Ellie
====================

Ellie does two things on your Mac:
- Dictation: hold the right Option key, speak, let go, and clean text is typed wherever your cursor is.
- Meeting notes: records your mic and the other side of a call (no bot joins), then writes tidy notes when the meeting ends.

Everything stays on your Mac. There are no accounts, no servers and no tracking.


What you need
-------------

- A Mac with Apple Silicon (M1 or newer) on macOS 26 or later.
- Claude Code, logged in with your own Claude account. Ellie uses it to clean up
  dictation and write meeting notes. Dictation still works without it, just without the AI polish.

To install Claude Code, open Terminal and paste:

    curl -fsSL https://claude.ai/install.sh | bash

Then type `claude` in Terminal, press Return, and follow the steps to log in. You can close Terminal after.


Install Ellie
-------------

1. Unzip the file you were sent (double-click it).
2. Drag Ellie.app into your Applications folder.
3. Double-click Ellie in Applications.

macOS will say it can't check Ellie for malicious software. That's expected:
Ellie is a small app made for friends, so it isn't registered with Apple.
To open it anyway:

4. Click Done (not Move to Trash).
5. Open System Settings, then Privacy & Security.
6. Scroll down to the message about Ellie and click Open Anyway.
7. Enter your Mac password, then click Open Anyway again.

You only do this once.


First run
---------

Ellie lives in the menu bar (the little elephant face at the top right of your screen).
A short setup walks you through:

- Microphone: so Ellie can hear you.
- Accessibility: so Ellie can type the text into other apps.
- System audio: so Ellie can hear the other side of calls for meeting notes.
- Claude Code: checks it's installed and logged in.
- Your writing style, cleanup level and personal dictionary.

If you skip something, you can run the setup again from Settings, then Run setup.


Updating
--------

Click Ellie's menu bar icon and choose Check for Updates…. If there's a new
version, Update Now downloads it, quits Ellie and opens the new one. It's also in
Settings, under General. Your permissions and notes stay.


Where your stuff lives
----------------------

- Meeting notes, transcripts and your dictionary: Documents, in the "Ellie Meetings" folder.
- Dictation history: kept privately by the app. You can turn it off or clear it in Settings.


If something's off
------------------

- Dictation doesn't type anything: open System Settings, Privacy & Security,
  Accessibility, turn Ellie off and on again, then quit and reopen Ellie.
- Meeting notes only have your side: check System Settings, Privacy & Security,
  Screen & System Audio Recording, and make sure Ellie is allowed.
- AI cleanup or notes don't work: open Terminal, type `claude`, and make sure you're logged in.


Uninstall
---------

Quit Ellie, then drag it from Applications to the Trash. Your notes stay in
Documents, Ellie Meetings, until you delete that folder.

<div align="center">

<a href="https://github.com/HectorGao/Votely/releases/latest"><img src="docs/screenshots/votely.png" width="112" alt="Votely"></a>

# Votely

### Voice and text notes for your desktop.

Dictate a list in Mandarin. Votely makes a note for each task and keeps the reminders separate.<br>
You can also type in any language.

[![Release](https://img.shields.io/github/v/release/HectorGao/Votely?label=Release&color=B04424)](https://github.com/HectorGao/Votely/releases/latest)
![macOS 26 and later](https://img.shields.io/badge/macOS-26%2B-232624?logo=apple&logoColor=white)
![Apple silicon](https://img.shields.io/badge/Apple%20Silicon-arm64-486476)
![Windows x64 preview](https://img.shields.io/badge/Windows-x64%20preview-62665F)

**[Mac · DMG](https://github.com/HectorGao/Votely/releases/download/v0.8.0/Votely-0.8.0-macOS-arm64.dmg)** · **[Windows preview · EXE](https://github.com/HectorGao/Votely/releases/download/v0.8.0/Votely-0.8.0-Windows-x64.exe)** · [Gestures](#on-the-desktop) · [Issues](https://github.com/HectorGao/Votely/issues) · [Simplified Chinese](README.zh-CN.md)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/en/guide-split-dark.png">
  <img src="docs/screenshots/en/guide-split.png" width="758" alt="The English tour creates three notes. Only the first has a reminder.">
</picture>

<sub>Pick up a parcel in ten minutes, buy milk and write a weekly report. Only the parcel needs a reminder.</sub>

</div>

## Get started

**Mac** · Apple silicon, macOS 26 or later

1. Open the [disk image](https://github.com/HectorGao/Votely/releases/download/v0.8.0/Votely-0.8.0-macOS-arm64.dmg), drag Votely to Applications and open it there. The ZIP on the [release page](https://github.com/HectorGao/Votely/releases/latest) is also used for automatic updates.
2. Choose **English** in the [welcome tour](docs/screenshots/en/guide.png) or open **[Settings](docs/screenshots/en/settings.png) → Language** in the lower-left corner. Votely follows your system language by default. Switching languages keeps your notes, drafts and reminders intact.
3. Click **Use Example** to try a one-minute [reminder](docs/screenshots/en/reminder.png) without a microphone. The second example creates three notes in a stack. Both examples save real notes. Click **Undo** on the same step to remove them. Replay the tour from **Settings → General → Take a Tour**.

**Voice input and automatic time detection use Mandarin.** Hold **⌃⌥V** to speak and release to save. Votely asks for microphone access when you start dictating. macOS may need to download speech data first. For English notes, press **⌃⌥N** and set the time with the clock.

> The current build is ad hoc signed and hasn’t been notarized by Apple. If macOS blocks it, check the download source and read [Apple’s guidance](https://support.apple.com/en-us/102445).

**[Windows preview](docs/screenshots/en/windows.png)** · Windows 11 x64 with .NET Framework 4.8 or later

Run the [portable EXE](https://github.com/HectorGao/Votely/releases/download/v0.8.0/Votely-0.8.0-Windows-x64.exe). Press **Ctrl+Alt+N** to type or hold **Ctrl+Alt+V** to dictate with an installed Mandarin speech recognizer. If it’s missing, click in the text box and use [Windows voice typing](https://support.microsoft.com/en-us/accessibility/windows/use-voice-typing-to-talk-instead-of-type-on-your-pc) with **Win+H**. That optional service requires internet access.

Alt-click the tray icon to hide or show notes. Right-click for settings and pinning. Keep Votely running in the tray for reminders. This preview is unsigned, stores notes locally in `%LOCALAPPDATA%\Votely\board.json` and uses manual updates.

## Deadlines at a glance

Set **Due** for a silent deadline. The bar at the top of the note shrinks and changes color as the deadline approaches. On the [time scale](docs/screenshots/en/settings-time.png), a calendar changes to a clock with 24 hours left, then to a timer in the final hour. An exclamation mark means time’s up.

For an alert, turn on **Remind**. If a report is due at 17:00, click **15 min early** to get a reminder at 16:45. You can also [repeat a reminder](docs/screenshots/en/menu-weekdays.png) daily, on weekdays or weekly.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/en/desktop-dark.png">
    <img src="docs/screenshots/en/desktop-light.png" width="348" alt="A week, a day and ten minutes on the same countdown scale">
  </picture>
</p>

Click the clock on a [note](docs/screenshots/en/paper-clock.png) or in the [editor](docs/screenshots/en/time.png). Select the year, month, day, hour or minute, then scroll to adjust it. On Mac, double-click the date to open a calendar. Save with **⌘↩** on Mac or **Ctrl+Enter** on Windows.

## On the desktop

- **Browse a stack.** Scroll to [flip through notes](docs/screenshots/en/stack-turn.gif) or click an exposed title. Click a circle to finish a task. Right-click a note in [Completed](docs/screenshots/en/completed.png) to restore or delete it. After deleting, you have five seconds to undo.
- **Spread and collect.** Shake the dotted grip to spread a stack. Shake again to restore its order. To collect notes, hold the grip for half a second, then drag it over each note and [pause briefly](docs/screenshots/en/pickup-two.png).
- **Edit in place.** Double-click the text to edit it. Drag a lower-right corner to resize all notes. Double-click the corner to reset. Hover over an icon for 1.5 seconds to see a hint.
- **Clear the desktop on Mac.** Hold **Option (⌥)** as you click the menu bar waveform to hide or restore all notes. A regular click opens [All Notes](docs/screenshots/en/library.png), where you can toggle **Keep on Top**. You can also [focus on one note](docs/screenshots/en/focus.png).

<p align="center"><img src="docs/screenshots/en/shake.gif" width="730" alt="Shake to spread the notes and return them to their original order"></p>

## Privacy and updates

On Mac, speech is transcribed on-device. Votely requires no account and stores no audio. Notes and drafts live in `~/Library/Application Support/Votely/board.json` as plain JSON.

On Mac, reminders appear even with notes hidden. After quitting, delivery relies on macOS notification permission. By default, Votely checks GitHub at launch and hourly, verifies the update feed and package signatures, then restarts to install when idle. Change this in **Settings → Updates**. Versions 0.3 and earlier need one manual upgrade.

<details>
<summary>Build and test from source</summary>

For macOS, use Swift 6.2 or newer and the macOS 26 SDK or later. SwiftPM fetches [Sparkle](https://github.com/sparkle-project/Sparkle).

```sh
git clone https://github.com/HectorGao/Votely.git
cd Votely
./script/build_and_run.sh
./script/test.sh
python3 script/check_localization.py
./script/build_and_run.sh --smoke
./script/build_and_run.sh --check-guide
./script/build_and_run.sh --check-english
./script/build_and_run.sh --check-minute
./script/build_and_run.sh --check-wheel
./script/build_and_run.sh --check-controls
./script/build_and_run.sh --check-interactions
./script/build_and_run.sh --check-stack
./script/build_and_run.sh --check-paper
python3 script/check_update.py
```

Window tests run in a separate app with temporary data. The English tour test waits for a real one-minute reminder. Mandarin guide and reminder checks use synthesized speech when local assets are available. Update tests use a local server.

To reproduce the Mac disk image, install `ds-store==1.3.3` and `mac-alias==2.2.2` in a Python environment. Run `./script/make_dmg.sh` after building the release app.

For Windows, install the .NET 10 SDK. Cross-build on a Mac or run the same commands on Windows.

```sh
dotnet run --project Windows/Checks/Checks.csproj -c Release
dotnet restore Windows/Votely/Votely.csproj --locked-mode
dotnet build Windows/Votely/Votely.csproj -c Release --no-restore
```

The [Windows desktop check](.github/workflows/windows.yml) runs the standalone EXE on Windows and captures only its test windows.

</details>

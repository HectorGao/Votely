<div align="center">

<a href="https://github.com/HectorGao/Votely/releases/latest"><img src="docs/screenshots/votely.png" width="112" alt="Votely"></a>

# Votely

### Voice and text notes for your desktop.

Say a list in Mandarin to pin a stack of tasks, each with its own reminder.<br>
In a meeting? Type a date and a task to see the reminder and due date before you save.

[![Release](https://img.shields.io/github/v/release/HectorGao/Votely?label=Release&color=B04424)](https://github.com/HectorGao/Votely/releases/latest)
![macOS 26 and later](https://img.shields.io/badge/macOS-26%2B-232624?logo=apple&logoColor=white)
![Apple silicon](https://img.shields.io/badge/Apple%20Silicon-arm64-486476)
![Windows x64 preview](https://img.shields.io/badge/Windows-x64%20preview-62665F)

**[Mac · DMG](https://github.com/HectorGao/Votely/releases/download/v0.9.1/Votely-0.9.1-macOS-arm64.dmg)** · **[Windows preview · EXE](https://github.com/HectorGao/Votely/releases/download/v0.9.1/Votely-0.9.1-Windows-x64.exe)** · [Gestures](#on-the-desktop) · [Issues](https://github.com/HectorGao/Votely/issues) · [Simplified Chinese](README.zh-CN.md)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/en/guide-split-dark.png">
  <img src="docs/screenshots/en/guide-split.png" width="758" alt="The English tour creates three notes. Only the first has a reminder.">
</picture>

<sub>Pick up a parcel in ten minutes, buy milk and write a weekly report. Only the parcel needs a reminder.</sub>

</div>

## Get started

**Mac** · Apple silicon, macOS 26 or later

1. Open the [disk image](https://github.com/HectorGao/Votely/releases/download/v0.9.1/Votely-0.9.1-macOS-arm64.dmg), drag Votely to Applications and open it there. The ZIP on the [release page](https://github.com/HectorGao/Votely/releases/latest) is also used for automatic updates.
2. Choose **English** in the [welcome tour](docs/screenshots/en/guide.png) or open **[Settings](docs/screenshots/en/settings.png) → Language** in the lower-left corner. Votely follows your system language by default. Switching languages keeps your notes, drafts and reminders intact.
3. Click **Use Example** to try a one-minute [reminder](docs/screenshots/en/reminder.png) without a microphone. The second example creates three notes in a stack. Both examples save real notes. Click **Undo** on the same step to remove them. Replay the tour from **Settings → General → Take a Tour**.

**Voice input uses Mandarin.** Hold **⌃⌥V** to speak and release to save. Votely asks for microphone access when you start dictating. macOS may need to download speech data first. Press **⌃⌥N** to type.

> The current build is ad hoc signed and hasn’t been notarized by Apple. If macOS blocks it, check the download source and read [Apple’s guidance](https://support.apple.com/en-us/102445).

**[Windows preview](docs/screenshots/en/windows.png)** · Windows 11 x64 with .NET Framework 4.8 or later

Save the [portable EXE](https://github.com/HectorGao/Votely/releases/download/v0.9.1/Votely-0.9.1-Windows-x64.exe) in a folder you can write to and open it. Press **Ctrl+Alt+N** to type, or hold **Ctrl+Alt+V** to speak. The built-in [Mandarin recognizer](Windows/SpeechNotices.txt) runs offline, even on a PC without a Chinese speech pack. The first recording takes a moment to prepare.

**Alt-click** the tray icon to hide or show all notes. Right-click for [Settings](docs/screenshots/en/windows-settings.png), pinning and the [tour](docs/screenshots/en/windows-tour.png). This preview has no Windows publisher signature. If you use 0.8, quit it and replace the EXE once. From 0.9 onward, updates are built in.

## Type a date, get a reminder

Type **2027-01-08 Present the slides**. Votely pins **Present the slides**, reminds you at **09:00** on January 8 and keeps the task due that day. Add **15:00** after the date for a **14:45** reminder and a **15:00** deadline. Review the suggested times before pinning. Click the clock to adjust them or dismiss the suggestion to keep just the text.

<p align="center"><img src="docs/screenshots/en/typed-preview.png" width="442" alt="A typed presentation with a January 8 morning reminder and all-day deadline"></p>

Time recognition works with Mandarin tasks and common English tasks written with a year-month-day date. Editing an already scheduled note leaves its times intact. If you enter a task for today without a time and it’s already past 09:00, Votely suggests a reminder in ten minutes if it still falls today.

## Deadlines at a glance

Set **Due** for a silent deadline. The bar at the top of the note shrinks and changes color as the deadline approaches. On the [time scale](docs/screenshots/en/settings-time.png), a calendar changes to a clock with 24 hours left, then to a timer in the final hour. An exclamation mark means time’s up.

For an alert, turn on **Remind**. If a report is due at 17:00, click **15 min early** to get a reminder at 16:45. You can also [repeat a reminder](docs/screenshots/en/menu-weekdays.png) daily, on weekdays or weekly.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/en/desktop-dark.png">
    <img src="docs/screenshots/en/desktop-light.png" width="348" alt="A week, a day and ten minutes on the same countdown scale">
  </picture>
</p>

Click the clock on a [note](docs/screenshots/en/paper-clock.png) or in the [editor](docs/screenshots/en/time.png). Select the year, month, day, hour or minute, then scroll to adjust it. Double-click the date to open a calendar. Save with **⌘↩** on Mac or **Ctrl+Enter** on Windows.

## On the desktop

- **Browse a stack.** Scroll to [flip through notes](docs/screenshots/en/stack-turn.gif) or click an exposed title. Click a circle to finish a task. Right-click a note in [Completed](docs/screenshots/en/completed.png) to restore or delete it. After deleting, you have five seconds to undo.
- **Spread and collect.** Shake the dotted grip to spread a stack. Shake again to restore its order. To collect notes, hold the grip for half a second, then drag it over each note and [pause briefly](docs/screenshots/en/pickup-two.png).
- **Edit in place.** Double-click the text to edit it. Drag a lower-right corner to resize all notes. Double-click the corner to reset. Hover over an icon for 1.5 seconds to see a hint.
- **Keep notes on top.** A filled pin means the note stays above other windows. Click it on a card or in [All Notes](docs/screenshots/en/pins-mixed.png) to unpin just that note. **3/4** means three of four are pinned. Click **Keep on Top** to restore all four. A note taken out of a stack returns to its place when you pin it again.
- **Clear the desktop.** Option-click the Mac menu bar waveform or Alt-click the Windows tray icon to hide or restore all notes. Click normally to open the [list](docs/screenshots/en/library.png), or click the moon on a card to [focus on one note](docs/screenshots/en/focus.png).

<p align="center"><img src="docs/screenshots/en/shake.gif" width="730" alt="Shake to spread the notes and return them to their original order"></p>

## Privacy and updates

Both versions transcribe Mandarin on your device. No account is required. Votely does not keep recordings. Notes and drafts are plain JSON in `~/Library/Application Support/Votely/board.json` on Mac and `%LOCALAPPDATA%\Votely\board.json` on Windows.

Reminder cards work while Votely is running, even with notes hidden. After quitting, Mac reminders require notification permission. On Windows, enable **Settings → Reminders → Notify after quitting** to schedule up to 64 alerts. If Windows notifications are unavailable, keep Votely in the tray.

By default, Votely checks GitHub at launch and hourly. It verifies signed update information and the downloaded package before installing when idle. Change this in **Settings → Updates**. Mac versions 0.3 and earlier require one manual upgrade.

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

For Windows, install Python 3.10+ and the .NET 10 SDK. The first command downloads and verifies the speech model and runtime for bundling. You can also cross-build on a Mac.

```sh
python3 Windows/prepare_speech.py
dotnet run --project Windows/Checks/Checks.csproj -c Release
dotnet restore Windows/Votely/Votely.csproj --locked-mode
dotnet build Windows/Votely/Votely.csproj -c Release --no-restore
```

The [Windows desktop check](.github/workflows/windows.yml) runs the standalone EXE on Windows and captures only its test windows.

</details>

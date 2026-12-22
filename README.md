<div align="center">

<a href="https://github.com/HectorGao/Votely/releases/latest"><img src="docs/screenshots/votely.png" width="112" alt="Votely"></a>

# Votely

### Sticky notes you can speak or type.

Hold **⌃⌥V** to dictate in Mandarin, or press **⌃⌥N** to type in any language.<br>
Votely can turn a spoken list into a stack of desktop notes, each with its own reminder.

[![Release](https://img.shields.io/github/v/release/HectorGao/Votely?label=Release&color=B04424)](https://github.com/HectorGao/Votely/releases/latest)
![macOS 26 and later](https://img.shields.io/badge/macOS-26%2B-232624?logo=apple&logoColor=white)
![Apple silicon](https://img.shields.io/badge/Apple%20Silicon-arm64-486476)

**[Download for Mac](https://github.com/HectorGao/Votely/releases/latest)** · [Gestures](#on-the-desktop) · [Issues](https://github.com/HectorGao/Votely/issues) · [Simplified Chinese](README.zh-CN.md)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/en/guide-split-dark.png">
  <img src="docs/screenshots/en/guide-split.png" width="758" alt="The English tour creates three notes. Only the first has a reminder.">
</picture>

<sub>Pick up a parcel in ten minutes, buy milk and write a weekly report. Only the parcel needs a reminder.</sub>

</div>

## Get started

1. Download the ZIP ending in `macOS-arm64.zip` from the [latest release](https://github.com/HectorGao/Votely/releases/latest). Unzip it, move `Votely.app` to Applications and open it. Requires an Apple silicon Mac running macOS 26 or later.
2. Choose **English** in the [welcome tour](docs/screenshots/en/guide.png) or open **[Settings](docs/screenshots/en/settings.png) → Language** in the lower-left corner. Votely follows your system language by default. Switching languages keeps your notes, drafts and reminders intact.
3. Click **Use Example** to try a one-minute [reminder](docs/screenshots/en/reminder.png) without a microphone. The second example creates three notes in a stack. Both examples save real notes. Click **Undo** on the same step to remove them. Replay the tour from **Settings → General → Take a Tour**.

**Voice input and automatic time detection use Mandarin.** Hold **⌃⌥V** to speak and release to save. Votely asks for microphone access when you start dictating. macOS may need to download speech data first. For English notes, press **⌃⌥N** and set the time with the clock.

> The current build is ad hoc signed and hasn’t been notarized by Apple. If macOS blocks it, check the download source and read [Apple’s guidance](https://support.apple.com/en-us/102445).

## Deadlines at a glance

Set **Due** for a silent deadline. The bar at the top of the note shrinks and changes color as the deadline approaches. Even in a stack, you can see which task needs attention first.

For an alert, turn on **Remind**. If a report is due at 17:00, click **15 min early** to get a reminder at 16:45. You can also [repeat a reminder](docs/screenshots/en/menu-weekdays.png) daily, on weekdays or weekly.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/en/desktop-dark.png">
    <img src="docs/screenshots/en/desktop-light.png" width="348" alt="A week, a day and ten minutes on the same countdown scale">
  </picture>
</p>

Click the clock on a [desktop note](docs/screenshots/en/paper-clock.png) or in the [menu bar editor](docs/screenshots/en/time.png). Select the year, month, day, hour or minute. Scroll up over the highlighted number to increase it or down to decrease it. Double-click the date to open the calendar. Press **Command-Return** to save.

## On the desktop

- **Browse a stack.** Scroll to [flip through notes](docs/screenshots/en/stack-turn.gif) or click an exposed title. Click a circle to finish a task. Restore it anytime from [Completed](docs/screenshots/en/completed.png).
- **Spread and collect.** Shake a stack to spread it out. Shake again to restore its order. To make a new stack, hold a note for half a second, drag it over other notes and [pause on each one](docs/screenshots/en/pickup-two.png) to collect it.
- **Edit in place.** Double-click the text to edit it. Drag a lower-right corner to resize all notes. Double-click the corner to reset.
- **Clear the desktop.** Option-click the waveform in the menu bar to hide or restore your notes. Click it normally to open [All Notes](docs/screenshots/en/library.png) and toggle **Keep on Top**. You can also [focus on one note](docs/screenshots/en/focus.png).

<p align="center"><img src="docs/screenshots/en/shake.gif" width="730" alt="Shake to spread the notes and return them to their original order"></p>

## Privacy and updates

Speech is transcribed on your Mac. Votely requires no account and stores no audio. Notes and drafts live in `~/Library/Application Support/Votely/board.json` as plain JSON.

Reminder cards appear even with notes hidden while Votely is running. After quitting, delivery relies on macOS notification permission. By default, Votely checks GitHub at launch and hourly, verifies the update feed and package signatures, then restarts to install when idle. Change this in **Settings → Updates**. Versions 0.3 and earlier need one manual upgrade.

<details>
<summary>Build and test from source</summary>

Use Swift 6.2 or newer and the macOS 26 SDK or later. SwiftPM fetches [Sparkle](https://github.com/sparkle-project/Sparkle).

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
./script/build_and_run.sh --check-stack
./script/build_and_run.sh --check-paper
python3 script/check_update.py
```

Window tests run in a separate app with temporary data. The English tour test waits for a real one-minute reminder. Mandarin guide and reminder checks use synthesized speech when local assets are available. Update tests use a local server.

</details>

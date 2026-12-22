<div align="center">

<a href="https://github.com/HectorGao/Votely/releases/latest"><img src="docs/screenshots/votely.png" width="112" alt="Votely"></a>

# Votely

### Speak a thought. Pin it to your Mac.

Hold **⌃⌥V** and speak in Mandarin. Release to pin a sticky note with a reminder.<br>
Say several tasks in one breath and get a stack in spoken order, each with its own time.

[![Release](https://img.shields.io/github/v/release/HectorGao/Votely?label=Release&color=B04424)](https://github.com/HectorGao/Votely/releases/latest)
![macOS 26 and later](https://img.shields.io/badge/macOS-26%2B-232624?logo=apple&logoColor=white)
![Apple silicon](https://img.shields.io/badge/Apple%20Silicon-arm64-486476)

**[Download for Mac](https://github.com/HectorGao/Votely/releases/latest)** · [Gestures](#on-the-desktop) · [Issues](https://github.com/HectorGao/Votely/issues) · [简体中文](README.zh-CN.md)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/guide-split-dark.png">
  <img src="docs/screenshots/guide-split.png" width="758" alt="Three notes from one sentence. Only the first, picking up a package, has a ten-minute reminder.">
</picture>

<sub>“十分钟后提醒我取快递，然后买牛奶，最后写周报。”<br>“Remind me to pick up my package in ten minutes, then buy milk and write my weekly report.”</sub>

</div>

## Get started

1. Download the ZIP ending in `macOS-arm64.zip` from the [latest release](https://github.com/HectorGao/Votely/releases/latest). Unzip it, move `Votely.app` to Applications and open it. Requires an Apple silicon Mac running macOS 26 or later.
2. In the [first-run guide](docs/screenshots/guide.png), try “一分钟后提醒我喝水” (remind me to drink water in one minute) or click *用示例生成* (Use example). The first two steps create real notes and reminders. You can undo each batch on its own step.
3. Hold **⌃⌥V** to dictate or press **⌃⌥N** to type. If a time is unclear or you’re adding to a draft, you can review the result. Replay the guide from Settings → General (设置 → 通用).

The interface is in **Simplified Chinese**. Dictation and time recognition support **Mandarin**. Microphone access is requested when you start dictating. macOS may need to download speech data the first time.

> The current build is ad hoc signed and hasn’t been notarized by Apple. If macOS blocks it, check the download source and read [Apple’s guidance](https://support.apple.com/en-us/102445).

## Deadlines at a glance

Say “明天下午五点前交稿” to set a silent deadline for 5 PM tomorrow. Each note’s time bar shrinks and changes color as its deadline approaches. Add “提醒我” as in “明天下午五点前提醒我交稿” and a [reminder card](docs/screenshots/reminder.png) appears at 4:45 PM, 15 minutes early. [Recurring reminders](docs/screenshots/repeat.png) can run daily, on weekdays or weekly.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/desktop-dark.png">
    <img src="docs/screenshots/desktop-light.png" width="348" alt="A week, a day and ten minutes on the same countdown scale">
  </picture>
</p>

Click the clock on a [desktop note](docs/screenshots/paper-clock.png) or in the [menu bar editor](docs/screenshots/time.png). Select the year, month, day, hour or minute. Scroll up over the highlighted number to increase it or down to decrease it. Double-click the date to open the calendar. Press **⌘↩** to save.

## On the desktop

- **Browse a stack.** Scroll to [flip through notes](docs/screenshots/stack-turn.gif) or click an exposed title. Click a circle to finish a task. Restore it anytime from Completed.
- **Spread and collect.** Shake a stack to spread it out. Shake again to restore its order. To make a new stack, hold for half a second, drag over other notes and [pause on each one](docs/screenshots/collect.gif).
- **Edit in place.** Double-click the text to edit it. Drag a lower-right corner to resize all notes. Double-click the corner to reset.
- **Clear the desktop.** **⌥-click** the waveform in the menu bar to hide or restore your notes. Keep them above other windows or [focus on one](docs/screenshots/focus.png).

<p align="center"><img src="docs/screenshots/shake.gif" width="730" alt="Shake to spread the notes and return them to their original order"></p>

## Privacy and updates

Speech is transcribed on your Mac. Votely requires no account and stores no audio. Notes and drafts live in `~/Library/Application Support/Votely/board.json` as plain JSON.

Reminder cards appear even with notes hidden while Votely is running. After quitting, delivery relies on macOS notification permission. By default, Votely checks GitHub at launch and hourly, verifies the update feed and package signatures, then restarts to install when idle. Change this in [Settings](docs/screenshots/settings.png). Versions 0.3 and earlier need one manual upgrade.

<details>
<summary>Build and test from source</summary>

Use Swift 6.2 or newer and the macOS 26 SDK or later. SwiftPM fetches [Sparkle](https://github.com/sparkle-project/Sparkle).

```sh
git clone https://github.com/HectorGao/Votely.git
cd Votely
./script/build_and_run.sh
./script/test.sh
./script/build_and_run.sh --smoke
./script/build_and_run.sh --check-guide
./script/build_and_run.sh --check-minute
./script/build_and_run.sh --check-wheel
./script/build_and_run.sh --check-controls
./script/build_and_run.sh --check-stack
./script/build_and_run.sh --check-paper
python3 script/check_update.py
```

Window tests run in a separate app with temporary data. Guide and reminder checks wait a real minute and use synthesized speech when local assets are available. Update tests use a local server.

</details>

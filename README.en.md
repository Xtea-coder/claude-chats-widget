<p align="center"><img src="docs/icon.png" width="112" alt=""></p>
<h1 align="center">Claude Chats</h1>
<p align="center">A macOS Notification Center widget: the status and current step of your open Claude Code chats, over any window.</p>
<p align="center"><a href="README.md">Русский</a> · English</p>

Swipe left with two fingers from the right edge of the trackpad to see which chat is working and on which step, which one is done, and which one waits for your answer. You don't have to open the Claude app.

## What it looks like

**Large**

![The large widget in dark and light](docs/tree-en.gif)

**Medium**

![The medium widget in dark and light](docs/medium-en.gif)

These pictures are drawn by the widget's own code. The chats in them are made up.

| Color | Status |
| --- | --- |
| Lilac, pulsing dot | Waiting for you: Claude asked a question or needs permission |
| Terracotta | Working: the spark at the top turns, the seconds run, and the squares show the step of the plan, the current one blinks |
| Green | Done |
| Gray | Idle |

Chats that wait for you always come first. A row with an arrow `›` can be clicked: it opens that chat in the Claude app. Chats that run in a terminal have no arrow, because there is nothing to open. The widget follows the system's appearance and language (English or Russian).

## Install

You need macOS 15 or later and the [Claude app](https://claude.com/download) with Claude Code.

1. Download `ClaudeChats-…-macos-universal.zip` from the [latest release](https://github.com/Xtea-coder/claude-chats-widget/releases/latest) and unzip it.
2. Move `ClaudeChats.app` to Applications.
3. Open the app. The build is not notarized by Apple, so macOS blocks the first launch. Go to System Settings → Privacy & Security and allow ClaudeChats at the bottom. If you'd rather not, build the app from source.
4. In the app's window turn on “Open at login”, so the widget keeps getting data after a restart.
5. Open Notification Center, click “Edit Widgets” at the bottom, find “Claude Chats” and drag in the size you want.

You can close the app's window: it keeps running in the background. Open the app again to bring the window back.

### Build from source

You need Xcode. A developer account is not required.

```bash
git clone https://github.com/Xtea-coder/claude-chats-widget.git
cd claude-chats-widget
./build.sh
ditto build/ClaudeChats.app /Applications/ClaudeChats.app
open /Applications/ClaudeChats.app
```

### Uninstall

In the app's window turn off “Open at login” and click “Quit”. Then delete `ClaudeChats.app` and the folder `~/Library/Application Support/ClaudeChats`.

## How it works

Every 3 seconds a background app reads files that Claude Code and the Claude app keep on this Mac:

- `~/.claude/sessions`: open chats and their status;
- `~/.claude/projects`: chat transcripts, for the plan and the questions to you. Only the end of a file is read;
- `~/Library/Application Support/Claude/claude-code-sessions`: titles and the time of the last reply.

It writes a short summary to `~/Library/Application Support/ClaudeChats/snapshot.json`, and the widget shows it.

**Privacy.** The app sends nothing over the network and does not change Claude's files. The widget is sandboxed and can see only the folder with the summary.

**Motion.** macOS does not run continuous animations in widgets, but it redraws timers every second. The frames of the spark, the dot and the square are drawn as digits of small fonts (`Tools/make-fonts.py`), and a timer plays them at one frame a second. With Reduce Motion on, they stay still. A widget cannot react to the mouse hovering over it: a system process draws it, and the widget's code does not run there.

## Limitations

- **Updates.** macOS decides when widgets are redrawn, so a status may lag.
- **Steps.** They show only when Claude keeps a task plan in the chat. Otherwise you see “Working…” and the time.
- **File format.** These are Claude Code's internal files and their format is not documented. An update of Claude Code may break the widget. Checked with version 2.1.358.
- **Cloud chats** are not shown, only chats on this Mac.
- **macOS versions.** Developed on macOS 27.3; not checked on earlier ones.

An unofficial project, not affiliated with Anthropic. Claude and Claude Code are trademarks of Anthropic.

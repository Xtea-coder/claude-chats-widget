<p align="center"><img src="docs/icon.png" width="112" alt=""></p>
<h1 align="center">Claude Chats</h1>
<p align="center">A macOS Notification Center widget and a quick panel: the status and current step of your open Claude Code chats, over any window.</p>
<p align="center">English · <a href="README.ru.md">Русский</a></p>

<p align="center"><img src="docs/demo-en.gif" width="830" alt="The quick panel slides out over the editor, a chat turns lilac and moves to the top, a click opens it"></p>
<p align="center"><sub>An animation drawn after the app's code, not a screen recording. The chat window in it is simplified.</sub></p>

Swipe left with two fingers from the right edge of the trackpad to see which chat is working and on which step, which one is done, and which one waits for your answer. You don't have to open the Claude app. The quick panel shows the same list: press `⌃⌥C`. The panel also exists [for Windows](#windows).

## What it looks like

**Large widget**

![The large widget in dark and light](docs/tree-en.gif)

**Medium widget**

![The medium widget in dark and light](docs/medium-en.gif)

**Quick panel**

![The quick panel in dark and light, the row under the mouse is highlighted](docs/panel-en.gif)

These pictures are drawn by the widget's and the panel's own code. The chats in them are made up.

| Color | Status |
| --- | --- |
| Lilac, pulsing dot | Waiting for you: Claude asked a question or needs permission |
| Terracotta | Working: the spark at the top turns, the seconds run, and the squares show the step of the plan, the current one blinks |
| Green | Done |
| Gray | Idle |

Chats that wait for you always come first. A row with an arrow `›` can be clicked: it opens that chat in the Claude app. Chats that run in a terminal have no arrow, because there is nothing to open. The app follows the system's appearance and language (English or Russian).

## Quick panel

Press `⌃⌥C` (Control + Option + C) or click the spark in the menu bar, and a list of all open chats slides out on the right, over your windows. The row under the mouse is highlighted, and a click opens the chat. From the keyboard, choose a chat with `↑` `↓` and open it with `Return`. To close the panel, press Esc, click outside it or press `⌃⌥C` again.

You can change the shortcut in the settings: click it and press a new one. `⌫` removes the shortcut, `Esc` cancels. Use two or more of `⌃ ⌥ ⇧ ⌘` with any other key, or one of `F1`–`F20`.

Right-click the spark for settings and quitting. The panel works without the widget: the app only has to be running.

## Cloud chats

By default only the chats on this Mac are shown. To see those that run in the cloud too, turn on “Show cloud chats” in the settings. They are marked with a cloud, and a click opens them in the Claude app.

Once a minute the app starts Claude Code for about a second and asks it for the list. Claude Code has to be signed in: if it is not, run `claude auth login` in Terminal. Archived chats are not shown. Finished, failed and idle ones disappear after a day without events, while those that wait for you stay.

## Install

You need macOS 15 or later and the [Claude app](https://claude.com/download) with Claude Code.

1. Download the zip for your processor from the [latest release](https://github.com/Xtea-coder/claude-chats-widget/releases/latest) and unzip it: `ClaudeChats-…-macos-arm64.zip` for Apple Silicon (M1 or later), `ClaudeChats-…-macos-intel.zip` for Intel.
2. Move `ClaudeChats.app` to Applications.
3. Open the app. The build is not notarized by Apple, so macOS blocks the first launch. Go to System Settings → Privacy & Security and allow ClaudeChats at the bottom. If you'd rather not, build the app from source.
4. In the app's window turn on “Open at login”, so the widget keeps getting data after a restart.
5. Open Notification Center, click “Edit Widgets” at the bottom, find “Claude Chats” and drag in the size you want.

You can close the app's window: it keeps running in the background. To bring the window back, open the app again or right-click the spark in the menu bar and choose “Settings…”.

### Build from source

You need Xcode. A developer account is not required.

```bash
git clone https://github.com/Xtea-coder/claude-chats-widget.git
cd claude-chats-widget
./build.sh
ditto build/ClaudeChats.app /Applications/ClaudeChats.app
open /Applications/ClaudeChats.app
```

`Tools/test.sh` runs the checks of the code that reads Claude Code's files. The chats in them are made up.

### Uninstall

In the app's window turn off “Open at login” and click “Quit”. Then delete `ClaudeChats.app` and the folder `~/Library/Application Support/ClaudeChats`. If you built from source, delete the `build` folder too: it holds another copy. The chosen shortcut is erased by `defaults delete io.github.xtea-coder.claudechats`.

## How it works

Every 3 seconds a background app reads files that Claude Code and the Claude app keep on this Mac:

- `~/.claude/sessions`: open chats and their status;
- `~/.claude/projects`: chat transcripts, for the plan and the questions to you. Only the end of a file is read;
- `~/Library/Application Support/Claude/claude-code-sessions`: titles and the time of the last reply.

It writes a short summary to `~/Library/Application Support/ClaudeChats/snapshot.json`, and the widget shows it. The app draws the panel itself, so the panel gets the data directly.

**Privacy.** The app itself sends nothing over the network and does not change Claude's files. If you turn on cloud chats, Claude Code asks claude.ai for their list once a minute, using your login. The app does not see the login. Only your user account can read the summary. The widget is sandboxed and can see only the folder with the summary. A `claudechats://` link, wherever it comes from, can only open one of your chats in the Claude app.

**Motion.** In the panel it is smooth. macOS does not run continuous animations in widgets, but it redraws timers every second. The frames of the spark, the dot and the square are drawn as digits of small fonts (`Tools/make-fonts.py`), and a timer plays them at one frame a second. With Reduce Motion on, they stay still. A widget cannot react to the mouse hovering over it: a system process draws it, and the widget's code does not run there. The quick panel does highlight the row under the mouse.

## Windows

There is no widget on Windows, only the quick panel: the same list, colors and motion. It is a separate app in the [`windows`](windows) folder, written in C#.

> **Checked only on GitHub's machines; nobody has tried it on an ordinary computer yet.** On Windows 11 (ARM) and Windows Server 2025 (x64) the app starts, sees sample chats, opens the panel by the shortcut and by the spark, and hands Windows the link to a chat. Not checked: the real Claude app, cloud chats, opening at login, Windows 10, several monitors and scaled screens.

You need Windows 10 or 11 and the [Claude app](https://claude.com/download) with Claude Code. Download the zip for your processor from the [latest release](https://github.com/Xtea-coder/claude-chats-widget/releases/latest), unzip it anywhere and open `ClaudeChats.exe`. Most computers need `windows-x64`; `windows-arm64` is for those with a Snapdragon or another ARM processor. It is one file that needs nothing installed. It is not signed, so SmartScreen may warn you at the first launch.

To build it yourself, take the [.NET 10 SDK](https://dotnet.microsoft.com/download), on Windows or on a Mac:

```bash
dotnet publish windows/App -c Release -r win-x64 -o build/windows
```

For an ARM processor use `win-arm64`. `windows/build.sh` builds and zips both on a Mac, and `dotnet run --project windows/Tests` runs the checks.

- **Opening.** Press `Ctrl+Alt+C` or click the spark in the notification area. If you don't see the spark, click the `^` arrow there and drag it out. The shortcut can be changed in the settings: two or more of `Ctrl`, `Alt`, `Shift` and `Win` with any other key, or one of `F1`–`F24`. On keyboards where `AltGr` types letters, such as Polish, `Ctrl+Alt+C` takes `AltGr+C` away, so choose another.
- **Files.** Chats are read from `.claude` in your user folder, titles from the Claude app's data. Where that is depends on the app's version: `%APPDATA%\Claude`, `%LOCALAPPDATA%\Claude-Data` or the folder of its MSIX package. All of them are searched.
- **WSL.** Chats that run inside WSL are not shown.
- **Uninstall.** Turn off “Open at login” in the settings and click “Quit”. Then delete `ClaudeChats.exe` and the folder `%LOCALAPPDATA%\ClaudeChats`.

## Limitations

- **Updates.** macOS decides when widgets are redrawn, so a status in the widget may lag. The panel updates every 3 seconds.
- **Shortcut.** The app refuses shortcuts that macOS itself uses, but macOS does not tell which ones other apps use. If something else opens together with the panel, choose another shortcut.
- **Steps.** They show only when Claude keeps a task plan in the chat. Otherwise you see “Working…” and the time. The plans of the Claude app and `TodoWrite` are read, other task lists are not yet.
- **File format.** These are Claude Code's internal files and their format is not documented. An update of Claude Code may break the widget. Checked with version 2.1.358.
- **Cloud chats.** The Claude Code command that lists them is not documented either. Their status lags by up to a minute and the steps of the plan are not visible. The latest 200 chats are read. Remote Control chats from other computers are not shown.
- **macOS versions.** Developed on macOS 27.3; not checked on earlier ones.

## License

[MIT](LICENSE).

An unofficial project, not affiliated with Anthropic. Claude and Claude Code are trademarks of Anthropic.

<div align="center">
  <img src="docs/images/icon.png" width="72" height="72" alt="Panelet" />
  <h1>Panelet</h1>
  <p>A macOS menu bar app for arranging windows with the keyboard.</p>
  <p><strong>English</strong> · <a href="README.zh-CN.md">简体中文</a></p>
  <p>
    <img src="https://img.shields.io/badge/macOS-15%2B-221F1C?style=flat-square" alt="macOS 15+" />
    <img src="https://img.shields.io/badge/Swift-5A54DA?style=flat-square" alt="Swift" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-686259?style=flat-square" alt="MIT License" /></a>
  </p>
</div>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/panel-en-dark.png" />
    <img src="docs/images/panel-en.png" width="682" alt="Panelet highlights the top-left layout after pressing Left Arrow and Up Arrow" />
  </picture>
</p>

## Quick start

1. [Install Panelet](#install), then focus a resizable window. Press **⌃⇧M** (Control–Shift–M) once and release the keys.
2. Press **←** for the left half, then **↑** for the top-left quarter. The panel stays open so you can keep adjusting the same window.
3. Use **Z** to undo the last adjustment if needed. Press **Esc** to close the panel and keep the layout.

Try **1 / 2 / 3** for the left, middle, or right third, or **Tab** for the centered **Reading** preset.

## Install

```sh
brew install --cask fancive/tap/panelet
```

Or download the [universal app](https://github.com/fancive/panelet/releases/latest) for Apple silicon and Intel. Starting with 1.1.1, release builds are signed with Developer ID and notarized by Apple.

Open Panelet and allow it to move and resize windows in **System Settings → Privacy & Security → Accessibility**. If Panelet still asks for access, click **Check Again** in its settings. A local rebuild may require granting access again.

## Shortcuts and presets

From Panelet’s menu bar icon, choose **Shortcuts & Presets…**. In 1.2, click a shortcut to start recording. Press **Esc** to cancel.

- **Global shortcut** — Next to **Open Window Controls**, record a combination with at least one of **⌃**, **⌥**, or **⌘**.
- **Panel keys** — For an action or preset, press one key without modifiers or right-click its key to pick from a list. If the key is taken, choose **Swap Keys** to exchange assignments or **Cancel** to keep both unchanged.
- **Reading** — Drag a preview edge or corner (hold **⌥** for 1% steps), or enter **Width** and **Height** as percentages (20–100%). Try 60% wide and 80% tall. Switch back to your window, open the panel and press the Reading key (**Tab** by default).

### Save a layout

Arrange one window, then choose **Save Window Preset…** from the menu bar. Give it a unique name and click **Save**. Find the assigned key under **Window presets** in the settings window that opens.

Focus another window, open the panel and press that key. Panelet scales the saved size and position to the usable area of the current display.

## Troubleshooting

- **Shortcut unavailable** — Record a different global shortcut or free it in the other app and try again. You can also choose **Open Window Controls** from the menu bar.
- **Window won’t resize** — Exit full screen, restore a minimized window, or switch from a dialog to a regular window. For a movable, fixed-size window, try **C** to center it.

## Build from source

Requires macOS 15 or later and Xcode Command Line Tools.

```sh
git clone https://github.com/fancive/panelet.git
cd panelet
./scripts/build.sh
open dist/Panelet.app
```

Panelet follows your macOS language preference and supports English and Simplified Chinese.

See the [contributing guide](CONTRIBUTING.md) for local checks, panel snapshots and an optional test with a disposable window.

## License

[MIT](LICENSE) · Inspired by [Moom](https://manytricks.com/moom/).

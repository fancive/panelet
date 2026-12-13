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
  <img src="docs/images/panel-en.png" width="682" alt="Panelet window controls with layouts and their shortcut keys" />
</p>

## Quick start

Press **⌃⇧M** once, then release the keys. Press **←** for the left half, then **↑** for the top-left quarter. Keep adjusting until it feels right.

- **Z** undoes the last adjustment. **Esc** closes the panel and keeps the layout.
- **1 / 2 / 3** move the window to a third of the screen. **Tab** centers it for reading.
- Choose **Save Window Preset…** in the menu bar to reuse a window’s relative size and position on another display.

## Install

```sh
brew install --cask fancive/tap/panelet
```

Or download the [universal app](https://github.com/fancive/panelet/releases/latest) for Apple silicon and Intel. The app is ad hoc signed and hasn’t been notarized by Apple. macOS may block the first launch.

Allow Panelet in **System Settings → Privacy & Security → Accessibility** so it can move and resize windows. A local rebuild may require granting access again.

### Build from source

Requires macOS 15 or later and Xcode Command Line Tools.

```sh
git clone https://github.com/fancive/panelet.git
cd panelet
./scripts/build.sh
open dist/Panelet.app
```

Panelet follows your macOS language preference and supports English and Simplified Chinese.

## License

[MIT](LICENSE) · Inspired by [Moom](https://manytricks.com/moom/).

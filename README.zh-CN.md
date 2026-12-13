<div align="center">
  <img src="docs/images/icon.png" width="72" height="72" alt="Panelet" />
  <h1>Panelet</h1>
  <p>用键盘连续调整窗口的 macOS 菜单栏工具。</p>
  <p><a href="README.md">English</a> · <strong>简体中文</strong></p>
  <p>
    <img src="https://img.shields.io/badge/macOS-15%2B-221F1C?style=flat-square" alt="macOS 15+" />
    <img src="https://img.shields.io/badge/Swift-5A54DA?style=flat-square" alt="Swift" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-686259?style=flat-square" alt="MIT 许可证" /></a>
  </p>
</div>

<p align="center">
  <img src="docs/images/panel-zh.png" width="682" alt="Panelet 中文控制面板，显示窗口布局和对应按键" />
</p>

## 快速上手

按一次 **⌃⇧M**，松开后按 **←** 到左半屏，再按 **↑** 到左上角四分之一屏。面板会保持打开，可以继续调整。

- **Z** 还原上一步，**Esc** 退出并保留当前布局。
- **1 / 2 / 3** 分别放到左、中、右三分之一区域，**Tab** 切换到居中阅读布局。
- 从菜单栏选择「存为窗口预设…」，就能在其他显示器上复用窗口的相对大小和位置。

## 安装

```sh
brew install --cask fancive/tap/panelet
```

也可以下载 [通用版](https://github.com/fancive/panelet/releases/latest)，支持 Apple 芯片和 Intel。从 1.1.1 起，发布包均使用 Developer ID 签名并通过 Apple 公证。

在「系统设置 → 隐私与安全性 → 辅助功能」中允许 Panelet 移动窗口和调整大小。本地重新构建后，可能需要再次授权。

### 从源码构建

需要 macOS 15 或更高版本，并安装 Xcode 命令行工具。

```sh
git clone https://github.com/fancive/panelet.git
cd panelet
./scripts/build.sh
open dist/Panelet.app
```

界面支持简体中文和英文，默认跟随 macOS 的语言设置。

## 许可证

[MIT](LICENSE) · 灵感来自 [Moom](https://manytricks.com/moom/)。

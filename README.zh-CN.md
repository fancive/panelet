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
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/panel-zh-dark.png" />
    <img src="docs/images/panel-zh.png" width="682" alt="依次按下左方向键和上方向键后，Panelet 面板高亮显示左上角布局" />
  </picture>
</p>

## 快速上手

1. [安装 Panelet](#安装) 后，选中一个可调整大小的窗口。按一次 **⌃⇧M**（Control–Shift–M），然后松开。
2. 按 **←** 将窗口移到左半屏，再按 **↑** 放到左上角四分之一屏。面板会保持打开，可以继续调整同一个窗口。
3. 需要还原上一步时按 **Z**。调整好后按 **Esc** 关闭面板并保留当前布局。

还可以按 **1 / 2 / 3** 将窗口放到左、中、右三分之一区域，或按 **Tab** 套用居中的「阅读」预设。

## 安装

```sh
brew install --cask fancive/tap/panelet
```

也可以下载 [通用版](https://github.com/fancive/panelet/releases/latest)，支持 Apple 芯片和 Intel。从 1.1.1 起，发布包均使用 Developer ID 签名并通过 Apple 公证。

打开 Panelet，在「系统设置 → 隐私与安全性 → 辅助功能」中允许 Panelet 移动窗口和调整大小。如果仍提示需要授权，请回到 Panelet 设置，点击「重新检查」。本地重新构建后，可能需要再次授权。

## 快捷键与预设

点击菜单栏的 Panelet 图标，选择「快捷键与预设…」。在 1.2 版中，点击快捷键即可开始录入，按 **Esc** 取消。

- **全局快捷键** — 在「唤起键盘控制器」旁录入新组合键，至少搭配 **⌃**、**⌥** 或 **⌘** 中的一个。
- **面板按键** — 为动作或预设录入单键时，不要按修饰键。也可以右键点击按键，从列表中选择。若按键已被占用，点「交换按键」即可互换，点「取消」则保持原样。
- **阅读** — 拖动预览框的边或角，按住 **⌥** 可按 1% 微调。也可以直接输入「宽」和「高」的百分比（20% 至 100%）。试试宽 60%、高 80%。切回目标窗口，打开面板，按「阅读」对应的键（默认为 **Tab**）。

### 保存布局

调整好一个窗口后，从菜单栏选择「存为窗口预设…」。输入不重复的名称，点击「保存」。在随后打开的设置中，可在「单窗预设」下查看自动分配的按键。

选中另一个窗口，打开面板，按下该键即可复用预设。Panelet 会根据窗口所在显示器的可用区域，按比例还原窗口的大小和位置。

## 常见问题

- **快捷键不可用** — 更换全局快捷键，或在其他应用中解除占用后重试。也可以从菜单栏选择「打开窗口控制器」。
- **窗口无法调整大小** — 先退出全屏、恢复最小化的窗口，或从对话框切换到普通窗口。如果窗口可移动但大小固定，试试按 **C** 居中。

## 从源码构建

需要 macOS 15 或更高版本，并安装 Xcode 命令行工具。

```sh
git clone https://github.com/fancive/panelet.git
cd panelet
./scripts/build.sh
open dist/Panelet.app
```

界面支持简体中文和英文，默认跟随 macOS 的语言设置。

在[贡献指南](CONTRIBUTING.md)中可以查看本地检查、面板截图和使用临时窗口测试辅助功能的方法。

## 许可证

[MIT](LICENSE) · 灵感来自 [Moom](https://manytricks.com/moom/)。

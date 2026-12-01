<div align="center">

<img src="docs/images/tilepad-icon.png" width="112" alt="TilePad 图标">

# TilePad

**用磁贴整理和启动 Mac 上的应用**

[下载 Apple Silicon 版](https://github.com/onceSS/TilePad/raw/refs/heads/main/dist/TilePad-macOS-arm64.zip) · macOS 14 或更高版本

<img src="docs/images/tilepad-macos.png" width="820" alt="TilePad 主界面，左侧为按字母排列的应用列表，右侧为可拖动的磁贴">

</div>

在左侧输入应用名或拼音，或点击字母跳到对应列表。把常用应用拖到右侧即可固定为磁贴，拖动可排列位置，右键可调整大小。

本app用于在macOS使用类win10风格的磁贴开始界面而制作, 完全出于个人喜好

本人并不了解swift开发, 本项目完全由ai按描述完成, 如发现bug或有诉求, 请自行修改代码, 提交issue或pr

## 安装

解压下载的文件，将 `TilePad.app` 拖入“应用程序”。打开后按 `⌘ ,` 可调整外观、磁贴圆角和列宽。

<details>
<summary>从源码构建</summary>

安装 Xcode Command Line Tools，然后在项目目录运行以下命令。

```sh
swift build -c release
mkdir -p TilePad.app/Contents/{MacOS,Resources}
cp .build/release/TilePad TilePad.app/Contents/MacOS/
cp Packaging/Info.plist TilePad.app/Contents/
cp AppIcon.icns TilePad.app/Contents/Resources/
codesign --force --sign - TilePad.app
open TilePad.app
```

</details>

## 开源协议

本项目采用 [MIT 许可证](LICENSE)。
